// Opens Notification Center by pressing the system clock in the menu bar, which has no public API
// of its own. Goes through the Accessibility API rather than System Events: sketchybar's scripts
// inherit their privacy permissions from whatever launched sketchybar (rift), and an app without an
// NSAppleEventsUsageDescription is silently refused Apple Events, with no prompt.
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("\(message)\n".data(using: .utf8)!)
    exit(1)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
guard AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) else {
    fail("not trusted for Accessibility")
}
guard let controlCenter = NSRunningApplication.runningApplications(
    withBundleIdentifier: "com.apple.controlcenter").first else {
    fail("Control Center is not running")
}

let application = AXUIElementCreateApplication(controlCenter.processIdentifier)
let menuBars = ["AXExtrasMenuBar", kAXMenuBarAttribute].compactMap { attribute(application, $0) }
let items = menuBars.flatMap { attribute($0 as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
guard let clock = items.first(where: {
    attribute($0, "AXIdentifier") as? String == "com.apple.menuextra.clock"
}) else {
    fail("clock menu bar item not found")
}
guard AXUIElementPerformAction(clock, kAXPressAction as CFString) == .success else {
    fail("could not press the clock")
}
