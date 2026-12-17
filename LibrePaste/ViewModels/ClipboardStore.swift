//
//  ClipboardStore.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import SwiftUI
import Observation
import AppKit

@Observable
public final class ClipboardStore {
    public var clips: [ClipRecord] = []
    public var pinboards: [Pinboard] = []
    public var pinboardCounts: [Int64: Int] = [:]
    public var selectedPinboardId: Int64? = nil
    public var isQueueSelected: Bool = false
    
    public var queueManager: PasteQueueManager {
        PasteQueueManager.shared
    }
    
    private var searchTask: Task<Void, Never>?
    
    public var query: String = "" {
        didSet {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            if !trimmed.isEmpty {
                clips = []
                activeIndex = 0
            }
            reloadClips(searchDelay: .milliseconds(120))
        }
    }
    
    public var filter: FilterType = .all
    public var activeIndex: Int = 0
    public var isPaused: Bool = false
    public var isSearchFocused: Bool = false
    public var storageStats: StorageStats? = nil
    public var settings: [String: String] = [:]
    
    // MARK: - Display & Layout Modes
    public var appLanguage: AppLanguage = .system
    public var appAppearance: AppAppearance = .system
    public var windowPresentationMode: WindowPresentationMode = .bottomShelf
    public var clipLayoutStyle: ClipLayoutStyle = .cards
    public var compactShowAppIcons: Bool = true
    public var compactShowShortcuts: Bool = true
    public var compactPreviewLines: Int = 2
    
    public var lastActiveAppBundleId: String? = nil
    
    public init() {
        self.isPaused = ClipboardWatcher.shared.paused
        reloadSettings()
        reloadPinboards()
        reloadClips()
        
        ClipboardWatcher.shared.onClipAdded = { [weak self] _, _ in
            self?.reloadClips()
            self?.reloadPinboards()
        }
        
        ClipboardWatcher.shared.onPausedChanged = { [weak self] paused in
            self?.isPaused = paused
        }
        
        NotificationCenter.default.addObserver(forName: .pasteQueueChanged, object: nil, queue: .main) { [weak self] _ in
            if self?.isQueueSelected == true {
                self?.reloadClips()
            }
        }
    }
    
    public var filteredClips: [ClipRecord] {
        var result = clips
        
        switch filter {
        case .all:
            break
        case .text:
            result = result.filter { $0.type == .text || $0.type == .richtext }
        case .link:
            result = result.filter { $0.type == .link }
        case .image:
            result = result.filter { $0.type == .image }
        }
        
        return result
    }
    
    public func reloadClips() {
        reloadClips(searchDelay: .zero)
    }

    private func reloadClips(searchDelay: Duration) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            searchTask = Task { [weak self] in
                if searchDelay > .zero {
                    try? await Task.sleep(for: searchDelay)
                }
                guard !Task.isCancelled else { return }
                let results = await DatabaseManager.shared.searchClips(query: trimmed)
                guard !Task.isCancelled else { return }
                self?.applyClips(results)
            }
            return
        }

        searchTask = nil
        if isQueueSelected {
            applyClips(PasteQueueManager.shared.items.map(\.clip))
        } else if let pinboardId = selectedPinboardId {
            applyClips(DatabaseManager.shared.getClipsByPinboard(pinboardId: pinboardId))
        } else {
            applyClips(DatabaseManager.shared.listClips())
        }
    }

    private func applyClips(_ results: [ClipRecord]) {
        clips = results
        if activeIndex >= filteredClips.count {
            activeIndex = max(0, filteredClips.count - 1)
        }
        
        let imagePaths = clips.compactMap { $0.type == .image ? $0.imagePath : nil }
        ThumbnailManager.shared.prefetchThumbnails(for: imagePaths)
    }
    
    public func reloadPinboards() {
        pinboards = DatabaseManager.shared.listPinboards()
        pinboardCounts = DatabaseManager.shared.getPinboardCounts()
    }
    
    public func reloadSettings() {
        settings = DatabaseManager.shared.getAllSettings()
        if settings["pasteTarget"] == "active" {
            saveSetting(key: "pasteTarget", value: "direct")
        }
        
        let autoPurgeHours = Int(settings["autoPurgeSensitiveHours"] ?? "0") ?? 0
        if autoPurgeHours > 0 {
            DatabaseManager.shared.purgeSensitiveClips(olderThanHours: autoPurgeHours)
        }
        
        // Language setting
        let languageRaw = settings["appLanguage"] ?? AppLanguage.system.rawValue
        appLanguage = AppLanguage(rawValue: languageRaw) ?? .system
        L10n.currentLanguage = appLanguage
        
        // Appearance setting
        let appearanceRaw = settings["appAppearance"] ?? AppAppearance.system.rawValue
        appAppearance = AppAppearance(rawValue: appearanceRaw) ?? .system
        applyAppearance(appAppearance)
        
        // Display mode settings
        let modeRaw = settings["windowPresentationMode"] ?? WindowPresentationMode.bottomShelf.rawValue
        windowPresentationMode = WindowPresentationMode(rawValue: modeRaw) ?? .bottomShelf
        
        let layoutRaw = settings["clipLayoutStyle"] ?? ClipLayoutStyle.cards.rawValue
        clipLayoutStyle = ClipLayoutStyle(rawValue: layoutRaw) ?? .cards
        
        compactShowAppIcons = (settings["compactShowAppIcons"] ?? "true") == "true"
        compactShowShortcuts = (settings["compactShowShortcuts"] ?? "true") == "true"
        compactPreviewLines = Int(settings["compactPreviewLines"] ?? "2") ?? 2
        
        reloadCustomSensitiveRules()
    }
    
    public func setAppLanguage(_ language: AppLanguage) {
        appLanguage = language
        L10n.currentLanguage = language
        saveSetting(key: "appLanguage", value: language.rawValue)
        NotificationCenter.default.post(name: .languageChanged, object: language)
    }
    
    public func setAppAppearance(_ appearance: AppAppearance) {
        appAppearance = appearance
        saveSetting(key: "appAppearance", value: appearance.rawValue)
        applyAppearance(appearance)
        NotificationCenter.default.post(name: .appearanceChanged, object: nil)
    }
    
    public func applyAppearance(_ appearance: AppAppearance) {
        DispatchQueue.main.async {
            NSApp.appearance = appearance.nsAppearance
            for window in NSApp.windows {
                window.appearance = appearance.nsAppearance
            }
        }
    }
    
    public func setWindowPresentationMode(_ mode: WindowPresentationMode) {
        windowPresentationMode = mode
        saveSetting(key: "windowPresentationMode", value: mode.rawValue)
        NotificationCenter.default.post(name: .displayModeChanged, object: nil)
    }
    
    public func setClipLayoutStyle(_ style: ClipLayoutStyle) {
        clipLayoutStyle = style
        saveSetting(key: "clipLayoutStyle", value: style.rawValue)
        NotificationCenter.default.post(name: .displayModeChanged, object: nil)
    }
    
    public func toggleClipLayoutStyle() {
        let newStyle: ClipLayoutStyle = (clipLayoutStyle == .cards) ? .compactList : .cards
        setClipLayoutStyle(newStyle)
    }
    
    public func reloadStats() {
        storageStats = DatabaseManager.shared.getStorageStats()
    }
    
    // MARK: - Actions
    
    public func paste(clip: ClipRecord, asPlainText: Bool = false) {
        guard PasteSimulator.shared.writeClipToClipboard(clip, asPlainText: asPlainText) else {
            NSSound.beep()
            return
        }
        let changeCount = NSPasteboard.general.changeCount

        let hideAfterPaste = settings["hideAfterPaste"] ?? "true"
        if hideAfterPaste == "true" {
            NotificationCenter.default.post(name: .hideFloatingPanel, object: nil)
        }
        
        PasteSimulator.shared.playPasteSound()
        
        let pasteTarget = settings["pasteTarget"] ?? "direct"
        if pasteTarget != "clipboard" {
            PasteSimulator.shared.simulatePaste(targetAppBundleId: lastActiveAppBundleId) {
                NSPasteboard.general.changeCount == changeCount
            } completion: { posted in
                if !posted { NSSound.beep() }
            }
        }
    }
    
    public func togglePin(_ clip: ClipRecord) {
        DatabaseManager.shared.setPinned(id: clip.id, pinned: !clip.pinned)
        reloadClips()
    }
    
    public func deleteClip(_ clipId: Int64) {
        revealedClipIds.remove(clipId)
        DatabaseManager.shared.deleteClip(id: clipId)
        PasteQueueManager.shared.remove(clipId: clipId)
        reloadClips()
        reloadPinboards()
    }
    
    public func renameClip(id: Int64, title: String?) {
        _ = DatabaseManager.shared.renameClip(id: id, title: title)
        reloadClips()
    }
    
    public func updateClip(id: Int64, content: String, preview: String, rtf: String? = nil, title: String? = nil) {
        _ = DatabaseManager.shared.updateClip(id: id, content: content, preview: preview, rtf: rtf, title: title)
        reloadClips()
    }
    
    public func clearAll() {
        revealedClipIds.removeAll()
        DatabaseManager.shared.clearAll()
        PasteQueueManager.shared.clear()
        reloadClips()
        reloadPinboards()
    }
    
    public func createPinboard(name: String, color: String) {
        _ = DatabaseManager.shared.createPinboard(name: name, color: color)
        reloadPinboards()
    }
    
    public func updatePinboard(id: Int64, name: String, color: String) {
        _ = DatabaseManager.shared.updatePinboard(id: id, name: name, color: color)
        reloadPinboards()
    }
    
    public func deletePinboard(id: Int64) {
        if selectedPinboardId == id {
            selectedPinboardId = nil
        }
        DatabaseManager.shared.deletePinboard(id: id)
        reloadPinboards()
        reloadClips()
    }
    
    public func reorderPinboards(orderedIds: [Int64]) {
        DatabaseManager.shared.reorderPinboards(orderedIds: orderedIds)
        reloadPinboards()
    }
    
    public func addClipToPinboard(clipId: Int64, pinboardId: Int64?) {
        DatabaseManager.shared.addClipToPinboard(clipId: clipId, pinboardId: pinboardId)
        reloadClips()
        reloadPinboards()
    }
    
    public func togglePause() {
        isPaused = ClipboardWatcher.shared.togglePause()
    }
    
    public func saveSetting(key: String, value: String) {
        DatabaseManager.shared.setSetting(key: key, value: value)
        settings[key] = value
    }
    
    // MARK: - App Lock & Security
    
    public var isLocked: Bool {
        SecurityManager.shared.isLocked
    }
    
    public var isAppLockEnabled: Bool {
        SecurityManager.shared.isEnabled
    }
    
    public func unlockApp() {
        Task { @MainActor in
            _ = await SecurityManager.shared.authenticate()
        }
    }
    
    public func lockAppNow() {
        SecurityManager.shared.lockNow()
    }
    
    public func updateLockSettings(enabled: Bool, timeout: SecurityManager.AutoLockTimeout, lockOnSleep: Bool) {
        SecurityManager.shared.updateSettings(enabled: enabled, timeout: timeout, lockOnSleep: lockOnSleep)
        reloadSettings()
    }
    
    // MARK: - Sensitive Data Masking & Reveal State
    
    public var revealedClipIds: Set<Int64> = []
    public var customSensitiveRules: [CustomSensitiveRule] = []
    
    public func isRevealed(clipId: Int64) -> Bool {
        revealedClipIds.contains(clipId)
    }
    
    public func toggleReveal(clip: ClipRecord) {
        if revealedClipIds.contains(clip.id) {
            revealedClipIds.remove(clip.id)
            return
        }
        
        let requireAuth = (settings["requireAuthToReveal"] ?? "false") == "true"
        if requireAuth {
            Task { @MainActor in
                let success = await SecurityManager.shared.authenticate(reason: "Authenticate to view sensitive data")
                if success {
                    self.revealedClipIds.insert(clip.id)
                }
            }
        } else {
            revealedClipIds.insert(clip.id)
        }
    }
    
    public func reloadCustomSensitiveRules() {
        customSensitiveRules = SensitiveDataService.shared.getCustomRules()
    }
    
    public func saveCustomSensitiveRule(_ rule: CustomSensitiveRule) {
        SensitiveDataService.shared.saveCustomRule(rule)
        reloadCustomSensitiveRules()
        reloadClips()
    }
    
    public func deleteCustomSensitiveRule(id: UUID) {
        SensitiveDataService.shared.deleteCustomRule(id: id)
        reloadCustomSensitiveRules()
        reloadClips()
    }
    
    public func toggleCustomSensitiveRule(id: UUID, isEnabled: Bool) {
        SensitiveDataService.shared.toggleCustomRule(id: id, isEnabled: isEnabled)
        reloadCustomSensitiveRules()
        reloadClips()
    }
}

extension Notification.Name {
    public static let hideFloatingPanel = Notification.Name("hideFloatingPanel")
    public static let showFloatingPanel = Notification.Name("showFloatingPanel")
    public static let toggleFloatingPanel = Notification.Name("toggleFloatingPanel")
    public static let panelDidShow = Notification.Name("panelDidShow")
    public static let panelDidHide = Notification.Name("panelDidHide")
    public static let displayModeChanged = Notification.Name("displayModeChanged")
    public static let appearanceChanged = Notification.Name("appearanceChanged")
    public static let languageChanged = Notification.Name("LibrePasteLanguageChanged")
    public static let openRenameModal = Notification.Name("openRenameModal")
}
