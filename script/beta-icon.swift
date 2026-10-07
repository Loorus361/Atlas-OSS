// Erzeugt das Beta-Icon (Issue #12) aus dem normalen iPhone-Icon: Farbton orange, Schriftzug BETA.
// Aufruf: swift script/beta-icon.swift AtlasPhone/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png AtlasPhone/Assets.xcassets/AppIconBeta.appiconset/AppIcon-1024.png
import AppKit
import CoreImage

let src = CommandLine.arguments[1], dst = CommandLine.arguments[2]
let input = CIImage(contentsOf: URL(fileURLWithPath: src))!
// Blau → Orange: Farbton drehen, das helle „A“ bleibt fast neutral.
let hue = CIFilter(name: "CIHueAdjust")!
hue.setValue(input, forKey: kCIInputImageKey)
hue.setValue(Float.pi * 0.93, forKey: kCIInputAngleKey)
let cc = CIFilter(name: "CIColorControls")!
cc.setValue(hue.outputImage!, forKey: kCIInputImageKey)
cc.setValue(1.25, forKey: kCIInputSaturationKey)
cc.setValue(0.1, forKey: kCIInputBrightnessKey)
let ctx = CIContext()
let cg = ctx.createCGImage(cc.outputImage!, from: input.extent)!
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let g = NSGraphicsContext.current!.cgContext
g.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
// Schriftzug BETA unten
let text = "BETA" as NSString
let font = NSFont.systemFont(ofSize: 150, weight: .heavy)
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .kern: 18]
let ts = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: (CGFloat(size) - ts.width) / 2 + 9, y: 70), withAttributes: attrs)
NSGraphicsContext.restoreGraphicsState()
// iOS-Icons ohne Alphakanal
let flat = rep.cgImage!.copy(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
let noAlpha = CIImage(cgImage: flat)
let final = ctx.createCGImage(noAlpha, from: noAlpha.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dst) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, final, [kCGImagePropertyHasAlpha: false] as CFDictionary)
CGImageDestinationFinalize(dest)
