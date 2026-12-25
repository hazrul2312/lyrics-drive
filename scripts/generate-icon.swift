import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let catalog = root.appendingPathComponent("App/Assets.xcassets", isDirectory: true)
let icon = catalog.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: icon, withIntermediateDirectories: true)
let size = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let gradient = CGGradient(colorsSpace: colorSpace,
    colors: [CGColor(red: 0.08, green: 0.68, blue: 0.38, alpha: 1), CGColor(red: 0.02, green: 0.38, blue: 0.25, alpha: 1)] as CFArray,
    locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 150, y: 1024), end: CGPoint(x: 850, y: 0), options: [])
// Original lyric-line mark; iOS supplies the icon's outer corner mask.
for (y, width, opacity) in [(690.0, 350.0, 0.4), (492.0, 550.0, 1.0), (294.0, 430.0, 0.4)] {
    let rect = CGRect(x: 237, y: y, width: width, height: 64)
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: opacity))
    context.addPath(CGPath(roundedRect: rect, cornerWidth: 32, cornerHeight: 32, transform: nil))
    context.fillPath()
}
let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try bitmap.representation(using: .png, properties: [:])!.write(to: icon.appendingPathComponent("AppIcon.png"))
let contents = #"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#
try Data(contents.utf8).write(to: icon.appendingPathComponent("Contents.json"))
try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to: catalog.appendingPathComponent("Contents.json"))
