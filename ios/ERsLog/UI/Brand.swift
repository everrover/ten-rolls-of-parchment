import SwiftUI

enum Brand {
    static let name = "ERs Log"
    /// The same 24-unit paths as `BRAND_PATHS` in components/brand.js (M/H/V/L/C/Z only).
    static let rolls = ["M5.3 3H15.5C16.5 3 17.3 3.8 17.3 4.8C17.3 5.8 16.5 6.6 15.5 6.6H5.3C4.3 6.6 3.5 5.8 3.5 4.8C3.5 3.8 4.3 3 5.3 3Z",
                        "M5.3 17.6H14.5C15.5 17.6 16.3 18.4 16.3 19.4C16.3 20.4 15.5 21.2 14.5 21.2H5.3C4.3 21.2 3.5 20.4 3.5 19.4C3.5 18.4 4.3 17.6 5.3 17.6Z"]
    static let sheet = ["M5.3 6.6V17.6", "M15.5 6.6V11.4", "M8 9.6H13", "M8 12.4H11.8"]
    static let vane = "M21.6 7C18.4 7.3 15.9 9.8 15.4 13.2C18.5 12.8 21 10.4 21.6 7Z"
    static let shaft = "M19.3 9.6L13.6 16.4"
    static let ink = "M8 15.2H11.4"
}

/// Minimal SVG path reader for the commands the brand uses (absolute M, L, H, V, C, Z).
struct SVGPath: Shape {
    let d: String
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let origin = CGPoint(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: origin.x + x * scale, y: origin.y + y * scale) }
        var path = Path(), tokens = SVGPath.tokens(d)[...], command: Character = "M", current = CGPoint.zero
        func number() -> Double { Double(tokens.popFirst() ?? "0") ?? 0 }
        while let token = tokens.first {
            if let letter = token.first, letter.isLetter { command = letter; tokens.removeFirst() }
            switch command {
            case "M": current = CGPoint(x: number(), y: number()); path.move(to: point(current.x, current.y)); command = "L"
            case "L": current = CGPoint(x: number(), y: number()); path.addLine(to: point(current.x, current.y))
            case "H": current.x = number(); path.addLine(to: point(current.x, current.y))
            case "V": current.y = number(); path.addLine(to: point(current.x, current.y))
            case "C":
                let c1 = point(number(), number()), c2 = point(number(), number())
                current = CGPoint(x: number(), y: number())
                path.addCurve(to: point(current.x, current.y), control1: c1, control2: c2)
            case "Z": path.closeSubpath(); if let next = tokens.first, next.first?.isLetter != true { tokens.removeFirst() }
            default: tokens.removeFirst()
            }
        }
        return path
    }
    private static func tokens(_ d: String) -> [String] {
        var out: [String] = [], number = ""
        for char in d {
            if char.isLetter { if !number.isEmpty { out.append(number); number = "" }; out.append(String(char)) }
            else if char == " " || char == "," { if !number.isEmpty { out.append(number); number = "" } }
            else if char == "-" && !number.isEmpty { out.append(number); number = "-" }
            else { number.append(char) }
        }
        if !number.isEmpty { out.append(number) }
        return out
    }
}

struct BrandGlyph: View {
    var lineWidth: CGFloat = 1.6
    var inkProgress: CGFloat = 1
    var body: some View {
        GeometryReader { proxy in
            let w = lineWidth * min(proxy.size.width, proxy.size.height) / 24
            let style = StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round)
            ZStack {
                ForEach(Brand.rolls + Brand.sheet + [Brand.shaft], id: \.self) { SVGPath(d: $0).stroke(style: style) }
                SVGPath(d: Brand.vane).fill()
                SVGPath(d: Brand.vane).stroke(style: StrokeStyle(lineWidth: w * 0.7, lineCap: .round, lineJoin: .round))
                SVGPath(d: Brand.ink).trim(from: 0, to: inkProgress).stroke(style: style)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The logo tile: accent fill (orange in dark mode, blue in light mode by default) with a dark glyph.
struct BrandMark: View {
    @Environment(\.palette) private var palette
    var size: CGFloat = 34
    var body: some View {
        BrandGlyph()
            .foregroundStyle(palette.buttonInk)
            .padding(size * 0.15)
            .frame(width: size, height: size)
            .background(palette.primaryFill, in: RoundedRectangle(cornerRadius: size * 0.26))
    }
}

/// Launch animation: the tile pops in, the ink line writes, the name rises, then it fades. Skipped with Reduce Motion.
struct SplashView: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var ink: CGFloat = 0
    @State private var name = false
    @State private var done = false
    var body: some View {
        if !done && !reduceMotion {
            ZStack {
                palette.canvas.ignoresSafeArea()
                VStack(spacing: 16) {
                    BrandGlyph(inkProgress: ink)
                        .foregroundStyle(palette.buttonInk)
                        .padding(13).frame(width: 88, height: 88)
                        .background(palette.primaryFill, in: RoundedRectangle(cornerRadius: 22))
                        .scaleEffect(shown ? 1 : 0.4).opacity(shown ? 1 : 0)
                    Text(Brand.name).font(Fonts.serif(24, bold: true)).foregroundStyle(palette.emphasis)
                        .offset(y: name ? 0 : 8).opacity(name ? 1 : 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { shown = true }
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation(.easeOut(duration: 0.4)) { ink = 1; name = true }
                try? await Task.sleep(for: .milliseconds(800))
                withAnimation(.easeOut(duration: 0.45)) { done = true }
            }
            .transition(.opacity)
        }
    }
}
