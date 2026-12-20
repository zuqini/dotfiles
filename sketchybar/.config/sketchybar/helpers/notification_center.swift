// Toggles Notification Center, which has no public API of its own, by sending the keys of the
// system's Show Notification Center shortcut (System Settings > Keyboard > Keyboard Shortcuts >
// Mission Control). The shortcut has no keys by default, so it is given some the first time; keys
// that are already set are used as they are.
//
// Pressing the system clock through the Accessibility API no longer works on macOS 27: Control
// Center closes Notification Center again at once. System Events would not work either:
// sketchybar's scripts inherit their privacy permissions from whatever launched sketchybar (rift),
// and an app without an NSAppleEventsUsageDescription is silently refused Apple Events, with no
// prompt. Sending keys needs only Accessibility.
import ApplicationServices
import Carbon.HIToolbox
import Foundation

struct Shortcut {
    let key: Int
    let modifiers: UInt64
}

let domain = "com.apple.symbolichotkeys" as CFString
let hotKeysKey = "AppleSymbolicHotKeys" as CFString
let showNotificationCenter = "163"
let unassigned = 0xFFFF
// Not Option: Notification Center reads it as a request to toggle Do Not Disturb.
let fallback = Shortcut(
    key: kVK_F20,
    modifiers: CGEventFlags([.maskSecondaryFn, .maskControl, .maskShift, .maskCommand]).rawValue)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("\(message)\n".data(using: .utf8)!)
    exit(1)
}

func assignedShortcut(in hotKeys: [String: Any]) -> Shortcut? {
    guard let entry = hotKeys[showNotificationCenter] as? [String: Any],
          entry["enabled"] as? Bool == true,
          let value = entry["value"] as? [String: Any],
          let parameters = value["parameters"] as? [Int], parameters.count == 3,
          parameters[1] != unassigned else { return nil }
    return Shortcut(key: parameters[1], modifiers: UInt64(parameters[2]))
}

func assign(_ shortcut: Shortcut, in hotKeys: [String: Any]) {
    var hotKeys = hotKeys
    hotKeys[showNotificationCenter] = [
        "enabled": true,
        "value": ["type": "standard", "parameters": [unassigned, shortcut.key, Int(shortcut.modifiers)]],
    ]
    CFPreferencesSetAppValue(hotKeysKey, hotKeys as CFDictionary, domain)
    guard CFPreferencesAppSynchronize(domain) else {
        fail("could not save the Show Notification Center shortcut")
    }
    // The window server reads the shortcuts again only when told to.
    let activate = Process()
    activate.executableURL = URL(fileURLWithPath:
        "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
    activate.arguments = ["-u"]
    do {
        try activate.run()
    } catch {
        fail("could not apply the Show Notification Center shortcut: \(error.localizedDescription)")
    }
    activate.waitUntilExit()
}

func strike(_ shortcut: Shortcut) {
    let source = CGEventSource(stateID: .hidSystemState)
    for keyDown in [true, false] {
        guard let event = CGEvent(
            keyboardEventSource: source, virtualKey: CGKeyCode(shortcut.key), keyDown: keyDown) else {
            fail("could not make a key event")
        }
        event.flags = CGEventFlags(rawValue: shortcut.modifiers)
        event.post(tap: .cghidEventTap)
    }
}

let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
guard AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) else {
    fail("not trusted for Accessibility")
}

let hotKeys = CFPreferencesCopyAppValue(hotKeysKey, domain) as? [String: Any] ?? [:]
if let shortcut = assignedShortcut(in: hotKeys) {
    strike(shortcut)
} else {
    assign(fallback, in: hotKeys)
    strike(fallback)
}
