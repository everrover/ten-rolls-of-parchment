// Renders the ERs Log app icon (scroll-and-quill glyph on a coloured tile) as a 1024×1024 PNG.
// Usage: swift scripts/make-icon.swift out.png [dark]
//   default: blue tile (light appearance); "dark": neon orange tile.
// Paths are the 24-unit grid shared with components/brand.js and ERsLog/UI/Brand.swift.
import AppKit

let args = CommandLine.arguments
let dark = args.count > 2 && args[2] == "dark"
let size = 1024
func rgb(_ hex: Int) -> CGColor { CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
let ink = rgb(0x101317), tile = dark ? rgb(0xFF7A2B) : rgb(0x00B8FF)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// iOS masks the corners, so the tile is full-bleed.
ctx.setFillColor(tile); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
let box = CGFloat(size) * 0.7, origin = (CGFloat(size) - box) / 2, unit = box / 24
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin + x * unit, y: CGFloat(size) - (origin + y * unit)) }

func path(_ d: String) -> CGPath {
    var tokens: [String] = [], number = ""
    for char in d {
        if char.isLetter { if !number.isEmpty { tokens.append(number); number = "" }; tokens.append(String(char)) }
        else if char == " " { if !number.isEmpty { tokens.append(number); number = "" } }
        else { number.append(char) }
    }
    if !number.isEmpty { tokens.append(number) }
    let out = CGMutablePath(); var i = 0, cmd = "M", x: CGFloat = 0, y: CGFloat = 0
    func n() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i])!) }
    while i < tokens.count {
        if tokens[i].first!.isLetter { cmd = tokens[i]; i += 1; if cmd == "Z" { out.closeSubpath(); continue } }
        switch cmd {
        case "M": x = n(); y = n(); out.move(to: p(x, y)); cmd = "L"
        case "L": x = n(); y = n(); out.addLine(to: p(x, y))
        case "H": x = n(); out.addLine(to: p(x, y))
        case "V": y = n(); out.addLine(to: p(x, y))
        case "C": let c1 = p(n(), n()), c2 = p(n(), n()); x = n(); y = n(); out.addCurve(to: p(x, y), control1: c1, control2: c2)
        default: i += 1
        }
    }
    return out
}
let strokes = [
  "M5.3 3H15.5C16.5 3 17.3 3.8 17.3 4.8C17.3 5.8 16.5 6.6 15.5 6.6H5.3C4.3 6.6 3.5 5.8 3.5 4.8C3.5 3.8 4.3 3 5.3 3Z",
  "M5.3 17.6H14.5C15.5 17.6 16.3 18.4 16.3 19.4C16.3 20.4 15.5 21.2 14.5 21.2H5.3C4.3 21.2 3.5 20.4 3.5 19.4C3.5 18.4 4.3 17.6 5.3 17.6Z",
  "M5.3 6.6V17.6", "M15.5 6.6V11.4", "M8 9.6H13", "M8 12.4H11.8", "M19.3 9.6L13.6 16.4", "M8 15.2H11.4",
]
let vane = "M21.6 7C18.4 7.3 15.9 9.8 15.4 13.2C18.5 12.8 21 10.4 21.6 7Z"
ctx.setStrokeColor(ink); ctx.setFillColor(ink); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.setLineWidth(1.6 * unit)
for d in strokes { ctx.addPath(path(d)); ctx.strokePath() }
ctx.addPath(path(vane)); ctx.fillPath()
ctx.setLineWidth(1.1 * unit); ctx.addPath(path(vane)); ctx.strokePath()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
