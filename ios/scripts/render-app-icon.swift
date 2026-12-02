import AppKit
import Foundation

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("Sadan/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
let source = root.appendingPathComponent("AppIcon.svg")
let destination = root.appendingPathComponent("AppIcon.png")

guard let image = NSImage(contentsOf: source),
      let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Unable to render AppIcon.svg. Check that the SVG is a valid 1024x1024 image.")
}

let bitmap = NSBitmapImageRep(cgImage: cgImage)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode AppIcon.png.")
}
try png.write(to: destination, options: .atomic)
print("Generated \(destination.path)")
