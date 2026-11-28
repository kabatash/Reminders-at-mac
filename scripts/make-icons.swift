// Generates the Reminders@mac icons (DESIGN §5): an iMac with a green tick breaking out of the screen.
//   swift scripts/make-icons.swift "$PWD"
// Writes:
//   Design/Icon/*.svg                              layers (for editing in Icon Composer)
//   RemindersAtMac/Resources/AppIcon.icon          Icon Composer icon (background fill + layers)
//   RemindersAtMac/Resources/Assets.xcassets/MenuBarIcon.imageset   18 pt template PDF
//   Design/Icon/preview.png                        flat preview of the app icon
import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)

// MARK: Geometry (1024 × 1024 canvas, y down, like SVG). A generic desktop Mac — not Apple's logo.

let screen = CGRect(x: 202, y: 300, width: 560, height: 360)
let screenR = 52.0
let neck = CGRect(x: 427, y: 652, width: 110, height: 100)
let base = CGRect(x: 332, y: 744, width: 300, height: 44)
let baseR = 22.0
let tick = [CGPoint(x: 330, y: 470), CGPoint(x: 450, y: 590), CGPoint(x: 800, y: 210)]
let tickW = 88.0
let gapW = 124.0                     // tick + clear gap cut out of the Mac
let blue = (r: 0.29, g: 0.55, b: 1.00), indigo = (r: 0.31, g: 0.27, b: 0.90)
let green = (r: 0.20, g: 0.78, b: 0.35)   // Apple system green #34C759
let greenHex = "#34C759"

// MARK: SVG

func f(_ v: Double) -> String { String(format: "%.1f", v) }
func svg(_ body: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    \(body)
    </svg>

    """
}
func rect(_ r: CGRect, _ radius: Double, _ fill: String) -> String {
    "<rect x=\"\(f(r.minX))\" y=\"\(f(r.minY))\" width=\"\(f(r.width))\" height=\"\(f(r.height))\" rx=\"\(f(radius))\" fill=\"\(fill)\"/>"
}
let tickPath = "M\(f(tick[0].x)) \(f(tick[0].y)) L\(f(tick[1].x)) \(f(tick[1].y)) L\(f(tick[2].x)) \(f(tick[2].y))"
let macSVG = svg("""
  <defs>
    <mask id="gap" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
      <rect width="1024" height="1024" fill="#FFFFFF"/>
      <path d="\(tickPath)" fill="none" stroke="#000000" stroke-width="\(f(gapW))" stroke-linecap="round" stroke-linejoin="round"/>
    </mask>
  </defs>
  <g mask="url(#gap)">
    \(rect(screen, screenR, "#FFFFFF"))
    \(rect(neck, 0, "#FFFFFF"))
    \(rect(base, baseR, "#FFFFFF"))
  </g>
""")
let tickSVG = svg("""
  <path d="\(tickPath)" fill="none" stroke="\(greenHex)" stroke-width="\(f(tickW))" stroke-linecap="round" stroke-linejoin="round"/>
""")
let backgroundSVG = svg("""
  <defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#4A8CFF"/><stop offset="1" stop-color="#4F45E6"/></linearGradient></defs>
  <rect width="1024" height="1024" fill="url(#g)"/>
""")

// MARK: Core Graphics (same geometry)

func yDown(_ ctx: CGContext, height: Double) {
    ctx.translateBy(x: 0, y: height); ctx.scaleBy(x: 1, y: -1)
}
func rounded(_ r: CGRect, _ radius: Double) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func tickCGPath() -> CGPath {
    let p = CGMutablePath(); p.move(to: tick[0]); p.addLine(to: tick[1]); p.addLine(to: tick[2]); return p
}
/// Clip everything except a band of `width` around the tick (so the Mac has a gap where the tick crosses it).
func clipOutTick(_ ctx: CGContext, width: Double) {
    let band = tickCGPath().copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addRect(CGRect(x: -2000, y: -2000, width: 5000, height: 5000))
    ctx.addPath(band)
    ctx.clip(using: .evenOdd)
}
func strokeTick(_ ctx: CGContext, color: CGColor, width: Double) {
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setStrokeColor(color); ctx.setLineWidth(width)
    ctx.addPath(tickCGPath()); ctx.strokePath()
}

func previewPNG(size: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = Double(size) / 1024
    yDown(ctx, height: Double(size)); ctx.scaleBy(x: s, y: s)
    ctx.addPath(rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)); ctx.clip()
    let gradient = CGGradient(colorsSpace: cs, colors: [CGColor(red: blue.r, green: blue.g, blue: blue.b, alpha: 1),
                                                         CGColor(red: indigo.r, green: indigo.g, blue: indigo.b, alpha: 1)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    ctx.saveGState()
    clipOutTick(ctx, width: gapW)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.addPath(rounded(screen, screenR)); ctx.addRect(neck); ctx.addPath(rounded(base, baseR)); ctx.fillPath()
    ctx.restoreGState()
    strokeTick(ctx, color: CGColor(red: green.r, green: green.g, blue: green.b, alpha: 1), width: tickW)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

/// 18 × 18 pt template PDF: Mac outline with the tick breaking out of the screen.
func menuBarPDF() -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 18, height: 18)
    let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    yDown(ctx, height: 18)
    let glyph = screen.union(base).union(CGRect(x: tick[2].x - 40, y: tick[2].y - 40, width: 80, height: 80))
    let scale = 17.0 / max(glyph.width, glyph.height)
    ctx.translateBy(x: 9, y: 9); ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -glyph.midX, y: -glyph.midY)
    let black = CGColor(gray: 0, alpha: 1)
    let line = 1.6 / scale
    let tickLine = 2.2 / scale
    ctx.saveGState()
    clipOutTick(ctx, width: tickLine + 2.0 / scale)
    ctx.setStrokeColor(black); ctx.setFillColor(black); ctx.setLineWidth(line)
    ctx.addPath(rounded(screen.insetBy(dx: line / 2, dy: line / 2), screenR)); ctx.strokePath()
    ctx.fill(CGRect(x: neck.minX + neck.width * 0.2, y: neck.minY, width: neck.width * 0.6, height: neck.height))
    ctx.addPath(rounded(base, baseR)); ctx.fillPath()
    ctx.restoreGState()
    strokeTick(ctx, color: black, width: tickLine)
    ctx.endPDFPage(); ctx.closePDF()
    return data as Data
}

// MARK: Write files

func write(_ data: Data, _ path: String) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
    print("wrote \(path)")
}
func write(_ text: String, _ path: String) throws { try write(Data(text.utf8), path) }

for old in ["Design/Icon/at.svg", "RemindersAtMac/Resources/AppIcon.icon/Assets/at.svg"] {
    try? FileManager.default.removeItem(at: root.appendingPathComponent(old))
}

try write(macSVG, "Design/Icon/mac.svg")
try write(tickSVG, "Design/Icon/tick.svg")
try write(backgroundSVG, "Design/Icon/background.svg")
try write(previewPNG(size: 1024), "Design/Icon/preview.png")

let icon = "RemindersAtMac/Resources/AppIcon.icon"
try write(macSVG, "\(icon)/Assets/mac.svg")
try write(tickSVG, "\(icon)/Assets/tick.svg")
try write("""
{
  "fill" : {
    "linear-gradient" : [
      "srgb:\(f(blue.r)),\(f(blue.g)),\(f(blue.b)),1.00000",
      "srgb:\(f(indigo.r)),\(f(indigo.g)),\(f(indigo.b)),1.00000"
    ]
  },
  "groups" : [
    {
      "layers" : [
        { "image-name" : "tick.svg", "name" : "tick" }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0.5 }
    },
    {
      "layers" : [
        { "image-name" : "mac.svg", "name" : "mac" }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : true, "value" : 0.3 }
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}

""", "\(icon)/icon.json")

let menu = "RemindersAtMac/Resources/Assets.xcassets/MenuBarIcon.imageset"
try write(menuBarPDF(), "\(menu)/MenuBarIcon.pdf")
try write("""
{
  "images" : [ { "filename" : "MenuBarIcon.pdf", "idiom" : "universal" } ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "preserves-vector-representation" : true, "template-rendering-intent" : "template" }
}

""", "\(menu)/Contents.json")
