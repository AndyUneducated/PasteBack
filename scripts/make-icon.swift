// Draws the PasteBack app icon and writes it as a 1024×1024 PNG.
//
//   swift scripts/make-icon.swift <output.png>
//
// The picture: a stack of clipboard sheets receding behind the front one
// (the history), and on the front sheet an arrow turning back.
// Everything is drawn from paths; no fonts or symbol images are used.
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

// Background: the standard macOS icon shape (824 pt squircle on a 1024 canvas).
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.30))
ctx.addPath(platePath); ctx.setFillColor(color(0x4338CA)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(platePath); ctx.clip()
let bg = CGGradient(colorsSpace: space, colors: [color(0x7C6CFF), color(0x4A3AE0), color(0x2E1F9E)] as CFArray,
                    locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// A soft highlight in the upper left.
let glow = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 330, y: 860), startRadius: 0,
                       endCenter: CGPoint(x: 330, y: 860), endRadius: 560, options: [])
ctx.restoreGState()

// Sheets. The two behind are offset up and to the right and fade out.
func sheet(dx: CGFloat, dy: CGFloat, fill: CGColor, shadow: Bool) {
    let r = CGRect(x: 292 + dx, y: 250 + dy, width: 390, height: 480)
    ctx.saveGState()
    if shadow { ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x1A1060, 0.45)) }
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 54, cornerHeight: 54, transform: nil))
    ctx.setFillColor(fill); ctx.fillPath()
    ctx.restoreGState()
}
sheet(dx: 96, dy: 84, fill: color(0xFFFFFF, 0.28), shadow: false)
sheet(dx: 48, dy: 42, fill: color(0xFFFFFF, 0.55), shadow: false)
sheet(dx: 0, dy: 0, fill: color(0xFFFFFF), shadow: true)

// The clip at the top of the front sheet.
let clip = CGRect(x: 292 + 195 - 92, y: 250 + 480 - 44, width: 184, height: 84)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: color(0x1A1060, 0.35))
ctx.addPath(CGPath(roundedRect: clip, cornerWidth: 30, cornerHeight: 30, transform: nil))
ctx.setFillColor(color(0x2E1F9E)); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(CGPath(ellipseIn: CGRect(x: clip.midX - 15, y: clip.midY - 5, width: 30, height: 30), transform: nil))
ctx.setFillColor(color(0xFFFFFF, 0.9)); ctx.fillPath()

// The arrow turning back (↺): most of a circle, with the head at the top
// pointing left, into the gap.
let center = CGPoint(x: 292 + 195 + 4, y: 250 + 200)
let radius: CGFloat = 94
let top = CGFloat.pi * 0.5
let tail = -CGFloat.pi * 1.22
let ink = color(0x4A3AE0)
ctx.setStrokeColor(ink); ctx.setLineWidth(44); ctx.setLineCap(.round)
ctx.addArc(center: center, radius: radius, startAngle: top, endAngle: tail, clockwise: true)
ctx.strokePath()
let base = CGPoint(x: center.x + 6, y: center.y + radius)
let head: CGFloat = 70
ctx.move(to: CGPoint(x: base.x - head, y: base.y))
ctx.addLine(to: CGPoint(x: base.x, y: base.y + head * 0.82))
ctx.addLine(to: CGPoint(x: base.x, y: base.y - head * 0.82))
ctx.closePath()
ctx.setFillColor(ink); ctx.setLineJoin(.round); ctx.setLineWidth(14)
ctx.drawPath(using: .fillStroke)

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
