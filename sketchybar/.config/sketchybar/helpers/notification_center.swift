// Toggles Notification Center, which has no public API of its own, by sending the keys of the
// system's Show Notification Center shortcut (System Settings > Keyboard > Keyboard Shortcuts >
// Mission Control). The shortcut has no keys by default, so it is given some the first time; keys
// that are already set are kept, and switched on if they were off.
//
// Pressing the system clock through the Accessibility API no longer works on macOS 27: Control
// Center closes Notification Center again at once. System Events would not work either:
// sketchybar's scripts inherit their privacy permissions from whatever launched sketchybar (rift),
// and an app without an NSAppleEventsUsageDescription is silently refused Apple Events, with no
// prompt. Sending keys needs only Accessibility.
import ApplicationServices
import Carbon.HIToolbox
import Foundation

let unassigned = 0xFFFF

struct Shortcut {
    var character = unassigned
    let key: Int
    let modifiers: UInt64
}

let domain = "com.apple.symbolichotkeys" as CFString
let hotKeysKey = "AppleSymbolicHotKeys" as CFString
let showNotificationCenter = "163"
let fallback = Shortcut(
    key: kVK_F20,
    modifiers: CGEventFlags([.maskSecondaryFn, .maskControl, .maskShift, .maskCommand]).rawValue)
let activateSettings =
    "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("\(message)\n".data(using: .utf8)!)
    exit(1)
}

// An entry written by `defaults write` in the old plist style holds every value as a string. On
// macOS 27 the window server does not take those, so the keys are read from them and saved again
// as numbers.
func integer(_ value: Any?) -> Int? {
    (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0) }
}

func keys(of entry: [String: Any]) -> Shortcut? {
    guard let value = entry["value"] as? [String: Any],
          let parameters = value["parameters"] as? [Any], parameters.count == 3,
          let key = integer(parameters[1]), key != unassigned,
          let modifiers = integer(parameters[2]), modifiers >= 0 else { return nil }
    return Shortcut(
        character: integer(parameters[0]) ?? unassigned, key: key, modifiers: UInt64(modifiers))
}

func entry(for shortcut: Shortcut) -> [String: Any] {
    [
        "enabled": true,
        "value": [
            "type": "standard",
            "parameters": [shortcut.character, shortcut.key, Int(shortcut.modifiers)],
        ],
    ]
}

func save(_ hotKeys: CFPropertyList?) -> Bool {
    CFPreferencesSetAppValue(hotKeysKey, hotKeys, domain)
    return CFPreferencesAppSynchronize(domain)
}

func apply(_ entry: [String: Any], over saved: CFPropertyList?) {
    var hotKeys = saved as? [String: Any] ?? [:]
    hotKeys[showNotificationCenter] = entry
    guard save(hotKeys as CFDictionary) else {
        fail("could not save the Show Notification Center shortcut")
    }
    // The window server reads the shortcuts again only when told to.
    let activate = Process()
    activate.executableURL = URL(fileURLWithPath: activateSettings)
    activate.arguments = ["-u"]
    var problem: String?
    do {
        try activate.run()
        activate.waitUntilExit()
        if activate.terminationStatus != 0 {
            problem = "activateSettings exited with \(activate.terminationStatus)"
        }
    } catch {
        problem = error.localizedDescription
    }
    if let problem {
        // Otherwise every later click would find the shortcut saved and send keys the window
        // server never learned.
        _ = save(saved)
        fail("could not apply the Show Notification Center shortcut: \(problem)")
    }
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
    // Keys posted just before the process exits are often dropped.
    usleep(100_000)
}

let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
guard AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) else {
    fail("not trusted for Accessibility")
}

let saved = CFPreferencesCopyAppValue(hotKeysKey, domain)
let savedEntry = (saved as? [String: Any])?[showNotificationCenter] as? [String: Any] ?? [:]
let shortcut = keys(of: savedEntry) ?? fallback
let workingEntry = entry(for: shortcut)
if !(savedEntry as NSDictionary).isEqual(to: workingEntry) {
    apply(workingEntry, over: saved)
}
strike(shortcut)
