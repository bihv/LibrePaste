//
//  ReleaseUpdateService.swift
//  LibrePaste
//

import Foundation

nonisolated enum ReleaseUpdateService {
    enum Result: Equatable {
        case available(version: String, url: URL)
        case current
    }

    enum UpdateError: Error {
        case invalidResponse
        case invalidVersion
    }

    private struct Release: Decodable {
        let tag_name: String
    }

    private static let endpoint = URL(string: "https://api.github.com/repos/bihv/LibrePaste/releases/latest")!
    private static let releasePage = URL(string: "https://github.com/bihv/LibrePaste/releases/tag")!

    static func check(currentVersion: String, session: URLSession = .shared) async throws -> Result {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw UpdateError.invalidResponse
        }

        let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
        guard let available = versionComponents(tag), let installed = versionComponents(currentVersion) else {
            throw UpdateError.invalidVersion
        }
        guard installed.lexicographicallyPrecedes(available) else { return .current }

        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return .available(version: version, url: releasePage.appendingPathComponent(tag))
    }

    private static func versionComponents(_ version: String) -> [Int]? {
        let number = version.hasPrefix("v") ? version.dropFirst() : version[...]
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            return nil
        }
        let components = parts.compactMap { Int($0) }
        guard components.count == parts.count else { return nil }
        return components + Array(repeating: 0, count: 3 - components.count)
    }
}
