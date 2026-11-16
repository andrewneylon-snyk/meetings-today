// Renders tools/logos/*.svg into 60x60 PNGs at Resources/svc-*.png (run: swift tools/make-logos.swift)
import AppKit
let fm = FileManager.default
for name in ["event", "meet", "teams", "zoom", "webex", "link"] {
    guard let img = NSImage(contentsOfFile: "tools/logos/\(name).svg") else { print("can't read \(name)"); continue }
    let px = 60
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/svc-\(name).png"))
}
