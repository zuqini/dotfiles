// Reads or sets the main display's brightness as a percentage, through the private
// DisplayServices framework that the brightness keys use.
import CoreGraphics
import Foundation

typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
      let getSymbol = dlsym(framework, "DisplayServicesGetBrightness"),
      let setSymbol = dlsym(framework, "DisplayServicesSetBrightness") else {
    FileHandle.standardError.write("DisplayServices is unavailable\n".data(using: .utf8)!)
    exit(1)
}
let getBrightness = unsafeBitCast(getSymbol, to: GetBrightness.self)
let setBrightness = unsafeBitCast(setSymbol, to: SetBrightness.self)
let display = CGMainDisplayID()

let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == "set", let percent = Float(arguments[2]) {
    guard setBrightness(display, min(max(percent, 0), 100) / 100) == 0 else { exit(1) }
} else if arguments.count != 1 {
    FileHandle.standardError.write("usage: brightness [set <percent>]\n".data(using: .utf8)!)
    exit(2)
}

var brightness: Float = 0
guard getBrightness(display, &brightness) == 0 else { exit(1) }
print(Int((brightness * 100).rounded()))
