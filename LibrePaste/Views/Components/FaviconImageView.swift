//
//  FaviconImageView.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import SwiftUI
import AppKit

public struct FaviconImageView: View {
    public let urlString: String
    public let isSensitive: Bool
    public let size: CGFloat
    public let fallbackSystemImage: String
    public let cornerRadius: CGFloat?
    
    @AppStorage(FaviconService.preferenceKey) private var loadWebsiteIcons = false
    @State private var loadedOrigin: URL?
    @State private var loadedImage: NSImage?
    
    public init(
        urlString: String,
        isSensitive: Bool,
        size: CGFloat = 14,
        fallbackSystemImage: String = "globe",
        cornerRadius: CGFloat? = nil
    ) {
        self.urlString = urlString
        self.isSensitive = isSensitive
        self.size = size
        self.fallbackSystemImage = fallbackSystemImage
        self.cornerRadius = cornerRadius
        
    }

    public var body: some View {
        Group {
            if let img = displayImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: computedCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: computedCornerRadius, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: max(8, size * 0.85)))
                    .frame(width: size, height: size)
            }
        }
        .task(id: origin) {
            guard let origin, let image = await FaviconService.shared.loadFavicon(for: origin),
                  !Task.isCancelled else { return }
            loadedOrigin = origin
            loadedImage = image
        }
    }

    private var origin: URL? {
        guard loadWebsiteIcons, !isSensitive else { return nil }
        return FaviconService.origin(for: urlString)
    }

    private var computedCornerRadius: CGFloat {
        cornerRadius ?? max(2.5, size * 0.22)
    }
    
    private var displayImage: NSImage? {
        guard let origin else { return nil }
        return FaviconService.shared.cachedFavicon(for: origin) ?? (loadedOrigin == origin ? loadedImage : nil)
    }
}
