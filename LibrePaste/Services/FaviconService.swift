//
//  FaviconService.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import AppKit
import Foundation
import ImageIO

public final class FaviconService: @unchecked Sendable {
    public static let shared = FaviconService()
    public static let preferenceKey = "loadWebsiteIcons"

    private let memoryCache = NSCache<NSURL, NSImage>()
    private let negativeCache = NSCache<NSURL, NSDate>()
    private let diskCacheDir: URL
    private let lock = NSLock()
    private var inFlightTasks: [URL: Task<NSImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        memoryCache.countLimit = 500
        negativeCache.countLimit = 500

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        diskCacheDir = appSupport.appendingPathComponent("LibrePaste/favicons", isDirectory: true)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 8
        session = URLSession(configuration: configuration, delegate: IconSessionDelegate(), delegateQueue: nil)
    }

    static func origin(for urlString: String) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil else {
            return nil
        }

        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host
        origin.port = components.port
        return origin.url
    }

    func cachedFavicon(for origin: URL) -> NSImage? {
        memoryCache.object(forKey: origin as NSURL)
    }

    func loadFavicon(for origin: URL) async -> NSImage? {
        guard UserDefaults.standard.bool(forKey: Self.preferenceKey), !Task.isCancelled,
              Self.origin(for: origin.absoluteString) == origin else { return nil }
        if let cached = cachedFavicon(for: origin) { return cached }
        if let failed = negativeCache.object(forKey: origin as NSURL),
           Date().timeIntervalSince(failed as Date) < 600 {
            return nil
        }

        let task = lock.withLock {
            if let existing = inFlightTasks[origin] { return existing }
            let task = Task.detached(priority: .utility) { await self.loadCachedOrFetch(for: origin) }
            inFlightTasks[origin] = task
            return task
        }
        let result = await task.value
        lock.withLock {
            if inFlightTasks[origin] == task {
                inFlightTasks.removeValue(forKey: origin)
            }
        }
        return Task.isCancelled ? nil : result
    }

    func cancelDownloads() {
        lock.withLock {
            for task in inFlightTasks.values { task.cancel() }
            inFlightTasks.removeAll()
        }
    }

    private func loadCachedOrFetch(for origin: URL) async -> NSImage? {
        // The cache is scoped by scheme, host, and port. Old host-only entries are ignored.
        let diskURL = diskCacheDir.appendingPathComponent(HashHelper.sha256(origin.absoluteString) + ".dat")
        if let data = try? Data(contentsOf: diskURL),
           let image = decodeIcon(data) {
            memoryCache.setObject(image, forKey: origin as NSURL)
            return image
        }

        for path in ["favicon.ico", "favicon.png", "apple-touch-icon.png"] {
            guard !Task.isCancelled, UserDefaults.standard.bool(forKey: Self.preferenceKey) else { return nil }
            let url = origin.appendingPathComponent(path)
            if let data = try? await downloadIcon(from: url), let image = decodeIcon(data) {
                guard !Task.isCancelled else { return nil }
                try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)
                try? data.write(to: diskURL, options: .atomic)
                memoryCache.setObject(image, forKey: origin as NSURL)
                return image
            }
        }

        if !Task.isCancelled {
            negativeCache.setObject(NSDate(), forKey: origin as NSURL)
        }
        return nil
    }

    private func downloadIcon(from url: URL) async throws -> Data? {
        let maximumBytes = 1024 * 1024
        let (bytes, response) = try await session.bytes(from: url)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.expectedContentLength <= maximumBytes else { return nil }

        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumBytes else { return nil }
            data.append(byte)
        }
        return data
    }

    private func decodeIcon(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128
              ] as CFDictionary),
              image.width >= 8, image.height >= 8 else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

private final class IconSessionDelegate: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // The opt-in only authorizes requests to the copied URL's origin.
        completionHandler(nil)
    }
}
