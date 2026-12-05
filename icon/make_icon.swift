// Draws the SitUp app icon: a seated figure with a straight back.
// Usage: swift icon/make_icon.swift icon/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Rounded square in the standard macOS icon proportions, with a soft shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.28))
ctx.addPath(shape)
ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.66, blue: 0.56, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

// Green-to-teal gradient.
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let gradient = CGGradient(colorsSpace: space, colors: [
    CGColor(srgbRed: 0.27, green: 0.86, blue: 0.62, alpha: 1),
    CGColor(srgbRed: 0.04, green: 0.56, blue: 0.55, alpha: 1),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Chair, faint behind the figure.
ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.38))
ctx.setLineWidth(30)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 356, y: 640))
ctx.addLine(to: CGPoint(x: 356, y: 352))
ctx.addLine(to: CGPoint(x: 560, y: 352))
ctx.move(to: CGPoint(x: 372, y: 352))
ctx.addLine(to: CGPoint(x: 372, y: 236))
ctx.move(to: CGPoint(x: 548, y: 352))
ctx.addLine(to: CGPoint(x: 548, y: 236))
ctx.strokePath()

// Seated figure: straight back, thigh, shin.
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: CGColor(gray: 0, alpha: 0.18))
ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
ctx.setLineWidth(78)
ctx.move(to: CGPoint(x: 452, y: 622))
ctx.addLine(to: CGPoint(x: 452, y: 446))
ctx.addLine(to: CGPoint(x: 632, y: 446))
ctx.addLine(to: CGPoint(x: 632, y: 270))
ctx.strokePath()

// Head.
ctx.setFillColor(CGColor(gray: 1, alpha: 1))
ctx.fillEllipse(in: CGRect(x: 452 - 66, y: 754 - 66, width: 132, height: 132))
ctx.restoreGState()

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
