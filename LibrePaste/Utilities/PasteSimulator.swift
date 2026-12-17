//
//  PasteSimulator.swift
//  LibrePaste
//
//  Created by LibrePaste Team.
//

import Cocoa
import ApplicationServices

public final class PasteSimulator {
    public static let shared = PasteSimulator()
    
    private init() {}
    
    private var isPasting = false

    @discardableResult
    public func writeClipToClipboard(_ clip: ClipRecord, asPlainText: Bool = false) -> Bool {
        let item = NSPasteboardItem()
        switch clip.type {
        case .image:
            guard !asPlainText, let imagePath = clip.imagePath,
                  let data = ThumbnailManager.shared.loadDecryptedImageData(from: imagePath) else { return false }

            let type: NSPasteboard.PasteboardType
            switch URL(fileURLWithPath: imagePath).pathExtension.lowercased() {
            case "jpg", "jpeg": type = NSPasteboard.PasteboardType("public.jpeg")
            case "gif": type = NSPasteboard.PasteboardType("com.compuserve.gif")
            case "heic": type = NSPasteboard.PasteboardType("public.heic")
            case "webp": type = NSPasteboard.PasteboardType("org.webmproject.webp")
            default: type = .png
            }
            guard item.setData(data, forType: type) else { return false }
            if let tiff = NSImage(data: data)?.tiffRepresentation {
                item.setData(tiff, forType: .tiff)
            }
        case .richtext:
            let hasHTML = clip.content.contains("<") && clip.content.contains(">")
            if !asPlainText {
                if let rtf = clip.rtf { item.setData(Data(rtf.utf8), forType: .rtf) }
                if hasHTML { item.setData(Data(clip.content.utf8), forType: .html) }
            }
            let text = hasHTML
                ? clip.content.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                : clip.content
            guard item.setString(text, forType: .string) else { return false }
        case .link:
            if !asPlainText, let url = URL(string: clip.content) {
                item.setString(url.absoluteString, forType: .URL)
            }
            guard item.setString(clip.content, forType: .string) else { return false }
        case .text:
            guard item.setString(clip.content, forType: .string) else { return false }
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { return false }
        ClipboardWatcher.shared.markSelfWrite(hash: clip.hash)
        return true
    }

    /// Reports whether the shortcut was posted to the intended app.
    public func simulatePaste(
        targetAppBundleId: String?,
        preparePaste: @escaping () -> Bool,
        completion: @escaping (Bool) -> Void
    ) {
        guard !isPasting else {
            completion(false)
            return
        }
        guard Self.isAccessibilityGranted() else {
            Self.requestAccessibilityPermissions()
            completion(false)
            return
        }

        let frontmostApp = NSWorkspace.shared.frontmostApplication
        let target: NSRunningApplication?
        if let bundleId = targetAppBundleId, bundleId != frontmostApp?.bundleIdentifier {
            target = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
        } else {
            target = frontmostApp
        }
        guard let target, !target.isTerminated,
              target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            completion(false)
            return
        }

        if !target.isActive { target.activate(options: []) }
        isPasting = true

        // Allow activation to complete, then verify focus before writing and posting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.isPasting = false
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier,
                  Self.isAccessibilityGranted(),
                  let source = CGEventSource(stateID: .combinedSessionState),
                  let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false),
                  preparePaste() else {
                completion(false)
                return
            }

            keyDown.flags = .maskCommand
            keyUp.flags = .maskCommand
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
            completion(true)
        }
    }

    /// Check if Accessibility permissions are granted without caching
    public static func isAccessibilityGranted() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
    
    /// Prompt user for Accessibility permissions if not granted
    public static func requestAccessibilityPermissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    
    private var cachedPlaySound: Bool? = nil
    private var cachedSoundName: String? = nil
    
    public func invalidateSoundCache() {
        cachedPlaySound = nil
        cachedSoundName = nil
    }
    
    /// Play audio feedback on paste if enabled
    public func playPasteSound() {
        let playSound: Bool
        if let cached = cachedPlaySound {
            playSound = cached
        } else {
            let setting = DatabaseManager.shared.getSetting("playSoundOnPaste") ?? "true"
            playSound = (setting == "true")
            cachedPlaySound = playSound
        }
        guard playSound else { return }
        
        let soundName: String
        if let cached = cachedSoundName {
            soundName = cached
        } else {
            soundName = DatabaseManager.shared.getSetting("pasteSoundName") ?? "Tink"
            cachedSoundName = soundName
        }
        if soundName.lowercased() == "none" { return }
        
        if let sound = NSSound(named: soundName) {
            sound.volume = 0.5
            sound.play()
        }
    }
}
