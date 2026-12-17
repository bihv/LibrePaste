//
//  ClipCardView.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import SwiftUI
import AppKit

public enum ClipAction {
    case select
    case paste
    case pastePlain
    case togglePin
    case toggleReveal
    case delete
    case edit
    case rename
    case preview
    case addToPinboard(Int64?)
    case enqueue
    case removeFromQueue
}

public struct ClipCardView: View {
    public let clip: ClipRecord
    public let index: Int
    public let isSelected: Bool
    public let isRevealed: Bool
    public let pinboards: [Pinboard]
    public let onAction: (ClipAction) -> Void
    
    @State private var isHovered: Bool = false
    
    public init(
        clip: ClipRecord,
        index: Int,
        isSelected: Bool,
        isRevealed: Bool = false,
        pinboards: [Pinboard],
        onAction: @escaping (ClipAction) -> Void
    ) {
        self.clip = clip
        self.index = index
        self.isSelected = isSelected
        self.isRevealed = isRevealed
        self.pinboards = pinboards
        self.onAction = onAction
    }
    
    // Backwards-compatible convenience initializer
    public init(
        clip: ClipRecord,
        index: Int,
        isSelected: Bool,
        isRevealed: Bool = false,
        pinboards: [Pinboard],
        onSelect: @escaping () -> Void,
        onPaste: @escaping () -> Void,
        onPastePlain: @escaping () -> Void,
        onTogglePin: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onRename: (() -> Void)? = nil,
        onPreview: @escaping () -> Void,
        onAddToPinboard: @escaping (Int64?) -> Void,
        onEnqueue: (() -> Void)? = nil,
        onRemoveFromQueue: (() -> Void)? = nil
    ) {
        self.clip = clip
        self.index = index
        self.isSelected = isSelected
        self.isRevealed = isRevealed
        self.pinboards = pinboards
        self.onAction = { action in
            switch action {
            case .select: onSelect()
            case .paste: onPaste()
            case .pastePlain: onPastePlain()
            case .togglePin: onTogglePin()
            case .toggleReveal: break
            case .delete: onDelete()
            case .edit: onEdit()
            case .rename: onRename?()
            case .preview: onPreview()
            case .addToPinboard(let pId): onAddToPinboard(pId)
            case .enqueue: onEnqueue?()
            case .removeFromQueue: onRemoveFromQueue?()
            }
        }
    }
    
    private var headerTheme: CardHeaderTheme {
        AppColorHelper.shared.theme(appName: clip.sourceName, bundleId: clip.sourceIcon)
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // Header Banner with App Color Theme (Paste App Style)
            ClipCardHeaderView(
                clip: clip,
                index: index,
                isHovered: isHovered,
                isRevealed: isRevealed,
                isColor: detectedColor != nil,
                theme: headerTheme,
                onTogglePin: { onAction(.togglePin) },
                onToggleReveal: { onAction(.toggleReveal) }
            )
            
            // Content Preview Area & Footer
            VStack(alignment: .leading, spacing: 8) {
                // Content Preview Area
                VStack(alignment: .leading) {
                    if let colorInfo = detectedColor {
                        colorContentView(colorInfo)
                    } else {
                        switch clip.type {
                        case .image:
                            ClipThumbnailView(
                                imagePath: clip.imagePath,
                                previewText: clip.preview,
                                showDimensions: true
                            )
                        case .link:
                            linkContentView
                        case .text, .richtext:
                            textContentView
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                
                // Footer Info
                footerView
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 220, height: 250)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackgroundColor)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.18) : Color.primary.opacity(0.08)),
                    lineWidth: isSelected ? 2 : 1
                )
        )
        .shadow(
            color: isSelected ? Color.accentColor.opacity(0.22) : Color.black.opacity(isHovered ? 0.12 : 0.04),
            radius: isSelected ? 8 : (isHovered ? 6 : 2),
            y: isSelected ? 3 : 1
        )
        .scaleEffect(isHovered ? 1.015 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            onAction(.select)
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onAction(.paste)
            }
        )
        .clipCardDraggable(clip: clip)
        .contextMenu {
            contextMenuItems
        }
        .help(clip.isSensitive ? (isRevealed ? L10n.tr("Hide Sensitive Content") : L10n.tr("Reveal Sensitive Content")) : L10n.tr("Double-click or press ↵ to paste"))
    }
    
    // MARK: - Subviews
    
    private var cardBackgroundColor: Color {
        Color(nsColor: .windowBackgroundColor).opacity(0.85)
    }
    
    private var displayPreviewText: String {
        clip.renderedPlainText(isRevealed: isRevealed)
    }
    
    private var detectedColor: DetectedColorInfo? {
        guard !clip.isSensitive || isRevealed else { return nil }
        guard clip.type == .text || clip.type == .richtext else { return nil }
        return ColorCodeHelper.shared.detectColor(in: displayPreviewText)
    }
    
    private func colorContentView(_ colorInfo: DetectedColorInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Visual Color Swatch Box
            ZStack(alignment: .topTrailing) {
                // Checkerboard pattern for transparency
                CheckerboardPatternView(size: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                
                // Color Fill Swatch
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colorInfo.color)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(colorInfo.subtleBorderColor, lineWidth: 1)
                    )
                
                // Format & Opacity Badges
                HStack(spacing: 4) {
                    if colorInfo.alpha < 0.999 {
                        Text("\(colorInfo.aPercent)%")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(colorInfo.contrastTextColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(colorInfo.isDark ? 0.35 : 0.15))
                            .clipShape(Capsule())
                    }
                    
                    Text(colorInfo.format.rawValue)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(colorInfo.contrastTextColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(colorInfo.isDark ? 0.35 : 0.15))
                        .clipShape(Capsule())
                }
                .padding(6)
            }
            .frame(height: 84)
            .shadow(color: colorInfo.color.opacity(0.18), radius: 6, y: 2)
            
            // Color Values Information
            VStack(alignment: .leading, spacing: 4) {
                Text(colorInfo.hexString)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                
                // RGB Component Channel Pills
                HStack(spacing: 4) {
                    rgbChannelBadge(label: "R", value: "\(colorInfo.r255)", color: .red)
                    rgbChannelBadge(label: "G", value: "\(colorInfo.g255)", color: .green)
                    rgbChannelBadge(label: "B", value: "\(colorInfo.b255)", color: .blue)
                }
                
                Text(colorInfo.rgbString)
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
    
    private func rgbChannelBadge(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 2) {
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
    
    private var textContentView: some View {
        Text(displayPreviewText)
            .font(clip.isSensitive && !isRevealed ? .system(size: 12, weight: .medium, design: .monospaced) : .system(size: 13, weight: .regular, design: .default))
            .foregroundStyle(clip.isSensitive && !isRevealed ? .secondary : .primary)
            .lineSpacing(2.5)
            .multilineTextAlignment(.leading)
            .lineLimit(8)
            .truncationMode(.tail)
    }
    
    private var linkContentView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let url = clip.parsedLinkURL, let host = url.host {
                HStack(spacing: 5) {
                    FaviconImageView(urlString: clip.content, isSensitive: clip.isSensitive, size: 13)
                    Text(host)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.green.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            
            Text(displayPreviewText)
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(5)
                .truncationMode(.middle)
        }
    }
    
    private var footerView: some View {
        HStack(alignment: .center, spacing: 6) {
            if clip.isSensitive {
                HStack(spacing: 3) {
                    Image(systemName: clip.sensitiveType?.iconName ?? "lock.shield.fill")
                        .font(.system(size: 9))
                    Text(clip.customRuleName ?? clip.sensitiveType?.displayName ?? L10n.tr("Custom Rule"))
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(clip.sensitiveType?.themeColor ?? .orange)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background((clip.sensitiveType?.themeColor ?? .orange).opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            } else if let colorInfo = detectedColor {
                HStack(spacing: 4) {
                    Circle()
                        .fill(colorInfo.color)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 0.5))
                    Text(L10n.tr("Color"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            } else if clip.type == .text || clip.type == .richtext {
                Text("\(displayPreviewText.count) \(L10n.tr("chars"))")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.tertiary)
            }
            
            if let customTitle = clip.title, !customTitle.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: clip.type.systemImage)
                        .font(.system(size: 8))
                    Text(clip.type.displayName)
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
            }
            
            Spacer()
            
            if let currentPinboard = pinboards.first(where: { $0.id == clip.pinboardId }) {
                HStack(spacing: 3) {
                    Circle()
                        .fill(currentPinboard.swiftUIColor)
                        .frame(width: 6, height: 6)
                    Text(currentPinboard.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
    
    @ViewBuilder
    private var contextMenuItems: some View {
        Button(action: { onAction(.paste) }) {
            Label(L10n.tr("Paste"), systemImage: "doc.on.clipboard")
        }
        
        if clip.type == .link || clip.type == .richtext {
            Button(action: { onAction(.pastePlain) }) {
                Label(L10n.tr("Paste as Plain Text"), systemImage: "text.alignleft")
            }
        }
        
        if clip.isSensitive {
            Button(action: { onAction(.toggleReveal) }) {
                Label(isRevealed ? L10n.tr("Hide Sensitive Content") : L10n.tr("Reveal Sensitive Content"), systemImage: isRevealed ? "eye.slash" : "eye")
            }
        }
        
        Button(action: { onAction(.preview) }) {
            Label(L10n.tr("Quick Look Preview"), systemImage: "eye")
        }
        
        Button(action: { onAction(.rename) }) {
            Label(L10n.tr("Rename..."), systemImage: "pencil.line")
        }
        
        if clip.type != .image {
            Button(action: { onAction(.edit) }) {
                Label(L10n.tr("Edit..."), systemImage: "pencil")
            }
        }
        
        Divider()
        
        Menu(L10n.tr("Pinboard")) {
            if clip.pinboardId != nil {
                Button(action: { onAction(.addToPinboard(nil)) }) {
                    Label(L10n.tr("Remove from Pinboard"), systemImage: "xmark")
                }
                Divider()
            }
            
            if pinboards.isEmpty {
                Text(L10n.tr("No Pinboards Available"))
            } else {
                ForEach(pinboards) { pb in
                    Button(action: { onAction(.addToPinboard(pb.id)) }) {
                        HStack {
                            Text(pb.name)
                            if clip.pinboardId == pb.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        }
        
        Button(action: { onAction(.togglePin) }) {
            Label(clip.pinned ? L10n.tr("Unpin") : L10n.tr("Pin to Top"), systemImage: clip.pinned ? "pin.slash" : "pin")
        }
        
        Divider()
        
        let isInQueue = PasteQueueManager.shared.contains(clipId: clip.id)
        if isInQueue {
            Button(action: { onAction(.removeFromQueue) }) {
                Label(L10n.tr("Remove from Paste Queue"), systemImage: "minus.rectangle")
            }
        } else {
            Button(action: { onAction(.enqueue) }) {
                Label(L10n.tr("Add to Paste Queue"), systemImage: "list.bullet.clipboard")
            }
        }
        
        Divider()
        
        Button(role: .destructive, action: { onAction(.delete) }) {
            Label(L10n.tr("Delete"), systemImage: "trash")
        }
    }
}

// MARK: - Dedicated Header Subview (Paste App Layout & Aesthetics)

private struct ClipCardHeaderView: View {
    let clip: ClipRecord
    let index: Int
    let isHovered: Bool
    let isRevealed: Bool
    let isColor: Bool
    let theme: CardHeaderTheme
    let onTogglePin: () -> Void
    let onToggleReveal: () -> Void
    
    init(
        clip: ClipRecord,
        index: Int,
        isHovered: Bool,
        isRevealed: Bool,
        isColor: Bool = false,
        theme: CardHeaderTheme,
        onTogglePin: @escaping () -> Void,
        onToggleReveal: @escaping () -> Void
    ) {
        self.clip = clip
        self.index = index
        self.isHovered = isHovered
        self.isRevealed = isRevealed
        self.isColor = isColor
        self.theme = theme
        self.onTogglePin = onTogglePin
        self.onToggleReveal = onToggleReveal
    }
    
    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Background Header Theme
            theme.gradient
            
            // Header Content Layout
            HStack(alignment: .center, spacing: 0) {
                // Left side: Type Name & Relative Time (Paste app 2-line layout)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        // Shortcut badge (1-9)
                        if index < 9 {
                            Text("\(index + 1)")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.textColor)
                                .frame(width: 16, height: 16)
                                .background(theme.shortcutBg)
                                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .strokeBorder(theme.shortcutBorder, lineWidth: 0.7)
                                )
                        }
                        
                        Text(clipDisplayTypeTitle)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(theme.textColor)
                            .shadow(color: Color.black.opacity(0.2), radius: 1, y: 0.5)
                            .lineLimit(1)
                    }
                    
                    Text(clip.relativeTimeFormatted)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.textSubColor)
                        .lineLimit(1)
                }
                .padding(.leading, 11)
                .padding(.vertical, 4)
                
                Spacer(minLength: 6)
                
                // Hover Actions (Pin / Sensitive Eye Toggle)
                HStack(spacing: 4) {
                    if clip.isSensitive {
                        Button(action: onToggleReveal) {
                            Image(systemName: isRevealed ? "eye.slash.fill" : "eye.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isRevealed ? Color(red: 1.0, green: 0.85, blue: 0.2) : theme.textColor.opacity(isHovered ? 0.95 : 0.65))
                                .frame(width: 20, height: 20)
                                .background(isRevealed ? Color.black.opacity(0.38) : Color.black.opacity(0.18))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isRevealed ? L10n.tr("Hide sensitive data") : L10n.tr("Reveal sensitive data"))
                        .accessibilityLabel(isRevealed ? L10n.tr("Hide sensitive data") : L10n.tr("Reveal sensitive data"))
                    }
                    
                    if clip.pinned || isHovered {
                        Button(action: onTogglePin) {
                            if clip.pinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.85, blue: 0.2))
                                    .shadow(color: Color.orange.opacity(0.6), radius: 2)
                            } else {
                                Image(systemName: "pin")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(theme.textColor.opacity(0.85))
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(width: 19, height: 19)
                        .help(clip.pinned ? L10n.tr("Unpin") : L10n.tr("Pin to Top"))
                        .accessibilityLabel(clip.pinned ? L10n.tr("Unpin clip") : L10n.tr("Pin clip to top"))
                    }
                }
                .padding(.trailing, 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.trailing, 52) // Avoid text overlapping the corner icon
            
            // Large Corner App Icon (Occupies the entire top-right corner)
            appIconCornerView
        }
        .frame(height: 50)
        .frame(maxWidth: .infinity)
        .overlay(
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.2))
                    .frame(height: 0.75)
                Spacer()
                Rectangle()
                    .fill(Color.black.opacity(0.1))
                    .frame(height: 0.75)
            }
        )
    }
    
    private var clipDisplayTypeTitle: String {
        if let customTitle = clip.title, !customTitle.isEmpty {
            return customTitle
        }
        if isColor {
            return L10n.tr("Color")
        }
        switch clip.type {
        case .image:
            return L10n.tr("Image")
        case .link:
            return L10n.tr("Link")
        case .text, .richtext:
            if isLikelyFile {
                return L10n.tr("File")
            }
            return L10n.tr("Text")
        }
    }
    
    private var isLikelyFile: Bool {
        if let source = clip.sourceName?.lowercased(), source.contains("finder") {
            return true
        }
        let content = clip.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.hasPrefix("file://") {
            return true
        }
        if content.hasPrefix("/") && !content.contains("\n") && content.count < 1024 {
            return FileManager.default.fileExists(atPath: content)
        }
        return false
    }
    
    @ViewBuilder
    private var appIconCornerView: some View {
        let cornerWidth: CGFloat = 52
        let cornerHeight: CGFloat = 50
        
        if let icon = AppColorHelper.shared.getAppIcon(bundleId: clip.sourceIcon, appName: clip.sourceName) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 64, height: 64)
                .offset(x: 6.5, y: -6.5) // Offsets the macOS .icns canvas margin so the visible squircle touches top-right
                .frame(width: cornerWidth, height: cornerHeight, alignment: .topTrailing)
                .clipped()
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 9,
                        bottomLeadingRadius: 13,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 16,
                        style: .continuous
                    )
                )
                .shadow(color: Color.black.opacity(0.18), radius: 3, x: -1, y: 1.5)
        } else {
            let initial = (clip.sourceName?.first.map { String($0) } ?? "?").uppercased()
            ZStack {
                UnevenRoundedRectangle(
                    topLeadingRadius: 9,
                    bottomLeadingRadius: 13,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 16,
                    style: .continuous
                )
                .fill(Color.white.opacity(0.24))
                
                Text(initial)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textColor)
            }
            .frame(width: cornerWidth, height: cornerHeight, alignment: .topTrailing)
            .shadow(color: Color.black.opacity(0.18), radius: 3, x: -1, y: 1.5)
        }
    }
}

// MARK: - Clip Card Drag Preview

private struct ClipCardDragPreview: View {
    let clip: ClipRecord
    
    private var previewText: String {
        clip.renderedPlainText(isRevealed: false)
    }
    
    var body: some View {
        HStack(spacing: 8) {
            if clip.type == .image,
               let path = clip.imagePath,
               let img = ThumbnailManager.shared.cachedThumbnail(for: path) ?? ThumbnailManager.shared.loadFullImage(from: path) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else if !clip.isSensitive, let colorInfo = ColorCodeHelper.shared.detectColor(in: previewText) {
                ZStack {
                    CheckerboardPatternView(size: 3)
                        .frame(width: 26, height: 26)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(colorInfo.color)
                        .frame(width: 26, height: 26)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(colorInfo.subtleBorderColor, lineWidth: 0.8)
                        )
                }
            } else {
                Image(systemName: clip.isSensitive ? (clip.sensitiveType?.iconName ?? "lock.shield.fill") : clip.type.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(clip.isSensitive ? (clip.sensitiveType?.themeColor ?? .orange) : clip.type.themeColor)
                    .frame(width: 26, height: 26)
                    .background((clip.isSensitive ? (clip.sensitiveType?.themeColor ?? .orange) : clip.type.themeColor).opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                if let source = clip.sourceName, !source.isEmpty {
                    Text(source)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                }
                
                Text(previewText)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThickMaterial)
                .shadow(color: Color.black.opacity(0.18), radius: 8, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }
}

// MARK: - Draggable Modifier

extension View {
    @ViewBuilder
    func clipCardDraggable(clip: ClipRecord) -> some View {
        if clip.type == .image, let path = clip.imagePath, !path.isEmpty {
            self.draggable(ClipImageDragPayload(id: clip.id, imagePath: path)) {
                ClipCardDragPreview(clip: clip)
            }
        } else {
            self.draggable(ClipTextDragPayload(id: clip.id, content: clip.content)) {
                ClipCardDragPreview(clip: clip)
            }
        }
    }
}
