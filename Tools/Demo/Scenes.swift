import AVFoundation
import AppKit
import CoreVideo
import Foundation
import ImageIO

// 视频由示例插画、单窗口截取的原生界面与指针示意组成，不读取屏幕或麦克风。
typealias R = CGRect
typealias P = CGPoint
typealias C = NSColor
let W: CGFloat = 840
let H: CGFloat = 512
let full = R(x: 0, y: 0, width: W, height: H)
let paper = R(x: 30, y: 26, width: 780, height: 416)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ h: UInt32, _ alpha: CGFloat = 1) -> C {
    C(
        srgbRed: CGFloat(h >> 16) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255,
        alpha: alpha)
}
let ink = col(0x162e37)
var ctx: CGContext { NSGraphicsContext.current!.cgContext }
func scope(_ f: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    f()
    NSGraphicsContext.restoreGraphicsState()
}
func box(_ r: R, _ color: C, _ radius: CGFloat = 0) {
    color.setFill()
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
}
func oval(_ r: R, _ color: C) {
    color.setFill()
    NSBezierPath(ovalIn: r).fill()
}
func disk(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: C) {
    oval(R(x: x - r, y: y - r, width: r * 2, height: r * 2), c)
}
func stroke(_ p: P, _ q: P, _ color: C, _ w: CGFloat) {
    let a = NSBezierPath()
    a.lineWidth = w
    a.lineCapStyle = .round
    a.move(to: p)
    a.line(to: q)
    color.setStroke()
    a.stroke()
}
func poly(_ list: [P], _ color: C) {
    let path = NSBezierPath()
    path.move(to: list[0])
    for p in list.dropFirst() { path.line(to: p) }
    path.close()
    color.setFill()
    path.fill()
}
func grad(_ r: R, _ colors: [C], _ locations: [CGFloat]) {
    let g = CGGradient(colorsSpace: rgb, colors: colors.map { $0.cgColor } as CFArray, locations: locations)!
    scope {
        ctx.clip(to: r)
        ctx.drawLinearGradient(g, start: P(x: r.minX, y: r.minY), end: P(x: r.minX, y: r.maxY), options: [])
    }
}
func clamp(_ t: Double) -> Double { max(0, min(t, 1)) }
func smooth(_ t: Double) -> Double {
    let x = clamp(t)
    return x * x * (3 - 2 * x)
}
func ease(_ t: Double) -> Double { 1 - pow(1 - clamp(t), 3) }
func font(_ size: CGFloat, _ bold: NSFont.Weight = .regular) -> NSFont {
    NSFont.systemFont(ofSize: size, weight: bold)
}
func printWidth(_ str: String, _ f: NSFont) -> CGFloat {
    (str as NSString).size(withAttributes: [.font: f]).width
}
func drawText(
    _ str: String, _ x: CGFloat, _ y: CGFloat, _ f: NSFont, _ color: C, _ anchor: CGFloat = 0,
    _ space: CGFloat = 0
) {
    let at: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .kern: space]
    let sz = (str as NSString).size(withAttributes: at)
    (str as NSString).draw(at: P(x: x - anchor * sz.width, y: y - sz.height / 2), withAttributes: at)
}
func art(_ w: Int, _ h: Int, _ f: () -> Void) -> CGImage {
    let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    c.scaleBy(x: CGFloat(w) / W, y: CGFloat(h) / H)
    f()
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()!
}
func load(_ n: String) -> CGImage {
    let url = URL(fileURLWithPath: "cache/ui/" + n + ".png")
    return CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
}
func save(_ image: CGImage, _ path: String) {
    let dst = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, image, nil)
    precondition(CGImageDestinationFinalize(dst))
}
struct Seed {
    var n: UInt64 = 2047
    mutating func r() -> CGFloat {
        n = n &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(n >> 32) / 4_294_967_296
    }
}
func pine(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ c: C, _ s: inout Seed) {
    stroke(P(x: x, y: y), P(x: x, y: y + h), c, max(0.45, h * 0.015))
    let count = Int(7 + h / 7)
    for index in 1...count {
        let i = CGFloat(index) / CGFloat(count)
        let a = y + h - h * i * 0.85
        let b = (i * 0.1 + 0.019) * h
        poly(
            [
                P(x: x, y: a + 0.14 * h), P(x: x - b * (0.65 + s.r() * 0.55), y: a - 0.032 * h * s.r()),
                P(x: x, y: a + h * 0.016), P(x: x + b * (0.7 + s.r() * 0.52), y: a - 0.036 * h * s.r()),
            ], c)
    }
}
func landscape(_ night: Bool) {
    scope {
        NSBezierPath(roundedRect: paper, xRadius: 18, yRadius: 18).addClip()
        ctx.translateBy(x: 30, y: 26)
        var seed = Seed()
        let bounds = R(x: 0, y: 0, width: 780, height: 416)
        let sky =
            night
            ? [col(0xF6C1A0), col(0x7790B7), col(0x294964), col(0x132D42)]
            : [col(0xF9C483), col(0xFFD9AC), col(0xFFEAD3), col(0xC4E3E2)]
        grad(bounds, sky, [0, 0.33, 0.61, 1])
        let sun = P(x: night ? 655 : 612, y: night ? 338 : 228)
        let glow = CGGradient(
            colorsSpace: rgb,
            colors: [col(0xFFEDBF, night ? 0.13 : 0.82).cgColor, col(0xFFF4BD, 0).cgColor] as CFArray,
            locations: [0, 1])!
        ctx.drawRadialGradient(
            glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: night ? 91 : 193, options: [])
        if night {
            for _ in 0..<166 {
                let x = seed.r() * 780
                let y = 238 + seed.r() * 187
                disk(x, y, 0.22 + seed.r() * 0.63, col(0xFFF7DE, 0.2 + seed.r() * 0.77))
            }
        }
        disk(sun.x, sun.y, night ? 19 : 48, col(night ? 0xfff5d8 : 0xFFFCDB))
        if !night {
            for _ in 0..<29 {
                let x = 360 + seed.r() * 465
                let y = 182 + seed.r() * 99
                oval(
                    R(x: x, y: y, width: 30 + seed.r() * 131, height: 0.3 + seed.r() * 3.4),
                    col(0xfffcf3, 0.12 + seed.r() * 0.21))
            }
        }
        let water: CGFloat = 99
        func ridge(_ peaks: [CGFloat], _ color: C, _ trees: Bool = false) {
            var pts = [P(x: -3, y: water - 1)]
            var drift: CGFloat = 0
            for j in 0...783 {
                let x = CGFloat(j)
                let loc = x / 784 * CGFloat(peaks.count - 1)
                let i = Int(loc)
                drift = 0.9 * drift + (seed.r() - 0.5) * 2.6
                let h =
                    peaks[i] + (loc - CGFloat(i)) * (loc - CGFloat(i) <= 0 ? 0 : peaks[i + 1] - peaks[i])
                    + drift + 1.05 * sin(x * 0.081) + 2.8 * sin(x * 0.14)
                pts.append(P(x: x, y: h))
                if trees && h > water + 3 && seed.r() < 0.68 {
                    pine(x, h - 2, 2 + seed.r() * 9, color, &seed)
                }
            }
            pts.append(P(x: 783, y: water - 1))
            poly(pts, color)
        }
        ridge(
            [186, 231, 192, 200, 172, 147, 160, 195, 223, 215, 176, 195, 200, 229, 251, 234, 286],
            col(night ? 0x56728b : 0xC49582))
        ridge(
            [213, 190, 213, 167, 169, 150, 127, 147, 166, 154, 135, 160, 190, 179, 220, 237, 215],
            col(night ? 0x405e7b : 0x8d9093))
        ridge(
            [189, 172, 153, 123, 115, 105, 119, 133, 112, 108, 125, 144, 171, 215],
            col(night ? 0x24485F : 0x517880), true)
        ridge(
            [180, 148, 116, 110, 96, 97, 96, 98, 96, 95, 99, 116, 150, 173, 180],
            col(night ? 0x15354D : 0x265668), true)
        grad(
            R(x: 0, y: 0, width: 780, height: water),
            night
                ? [col(0x274960), col(0x7894a4), col(0xDBAD9F)]
                : [col(0x387786), col(0x91B1AB), col(0xF4C295)], [0, 0.68, 1])
        for _ in 0..<890 {
            let y = seed.r() * 99
            let x = seed.r() * 790
            let w = seed.r() * 24 + 1
            let c = seed.r() > 0.60 ? col(0xffebc3, seed.r() * 0.28) : col(0x194454, seed.r() * 0.24)
            stroke(P(x: x, y: y), P(x: x + w, y: y), c, 0.23 + seed.r() * 0.57)
        }
        for _ in 0..<146 {
            let y = seed.r() * 99
            let x = sun.x + (seed.r() - 0.5) * (126 - 0.8 * y)
            stroke(
                P(x: x, y: y), P(x: x + seed.r() * 25 + 3, y: y),
                col(0xfff0bd, (night ? 0.36 : 0.7) * seed.r()), 0.32 + seed.r() * 1.7)
        }
        for i in 0..<2 {
            scope {
                if i == 1 {
                    ctx.translateBy(x: 780, y: 0)
                    ctx.scaleBy(x: -1, y: 1)
                }
                let width: CGFloat = i == 1 ? 173 : 260
                let base: CGFloat = i == 1 ? 42 : 60
                let color = col(i == 1 ? 0x0B303C : 0x164352)
                for _ in 0..<95 {
                    let f = seed.r()
                    let h = (1 - f) * (30 + seed.r() * (i == 1 ? 143 : 69)) + 6
                    pine(f * width, base + pow(1 - f, 2) * 46, h, color, &seed)
                }
                poly(
                    [
                        P(x: 0, y: base + 50), P(x: width * 0.53, y: base + 12), P(x: width, y: base + 4),
                        P(x: width + 20, y: base), P(x: 0, y: base - 13),
                    ], color)
                for _ in 0..<62 {
                    let f = seed.r()
                    stroke(
                        P(x: f * width, y: base - 3 - seed.r() * 14),
                        P(x: f * width + seed.r() * 34, y: base - 5 - seed.r() * 12), col(0x104351, 0.19), 1)
                }
            }
        }
        let pineColor = col(night ? 0x0a1d2c : 0x0C3340)
        for i in 0..<39 {
            let x = seed.r() * (i < 15 ? 155 : 208)
            let h = (1 - x / 220) * (16 + seed.r() * 92) + 12
            pine(x, -4, h, pineColor, &seed)
        }
        for x in [739.0, 768.0, 802.0, 713.0] { pine(x, -10, 158 + seed.r() * 93, pineColor, &seed) }
        poly(
            [P(x: 0, y: 57), P(x: 60, y: 29), P(x: 111, y: 21), P(x: 236, y: 0), P(x: 0, y: -12)], pineColor)
        poly([P(x: 780, y: 51), P(x: 707, y: 35), P(x: 612, y: -3), P(x: 780, y: -10)], pineColor)
        // 一叶白帆与水面倒影。
        let bx: CGFloat = 535
        let by: CGFloat = 60
        poly(
            [P(x: bx - 16, y: by), P(x: bx + 15, y: by), P(x: bx + 11, y: by - 4), P(x: bx - 9, y: by - 4)],
            col(0x102E3F))
        stroke(P(x: bx, y: by), P(x: bx, y: by + 35), ink, 1)
        poly([P(x: bx - 2, y: by + 33), P(x: bx - 2, y: by + 3), P(x: bx - 17, y: by + 3)], col(0xfff0cf))
        poly([P(x: bx + 2, y: by + 23), P(x: bx + 2, y: by + 3), P(x: bx + 12, y: by + 3)], col(0xfbe2c1))
        for j in 0..<8 {
            let y = by - 7 - CGFloat(j) * 1.7
            stroke(
                P(x: bx - 8 + seed.r() * 6, y: y), P(x: bx + 5 + seed.r() * 4, y: y), col(0xffefce, 0.44),
                0.77)
        }
    }
}
let panels = [
    "item": load("item"), "menuArea": load("menuArea"), "frozen": load("frozen"), "word": load("word"),
    "line": load("line"), "poster": load("poster"), "region": load("region"), "settings": load("settings"),
]
let logo = NSImage(contentsOfFile: "icon.icns")!
let intro = art(1680, 1024) { landscape(false) }
let dusk = art(1680, 1024) { landscape(true) }
func img(_ name: String, _ r: R, _ alpha: Double = 1, _ shadow: Bool = true) {
    if alpha <= 0 { return }
    scope {
        ctx.setAlpha(CGFloat(alpha))
        if shadow {
            ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 17, color: col(0x102435, 0.27).cgColor)
        }
        ctx.interpolationQuality = .high
        ctx.draw(panels[name]!, in: r)
    }
}
func arrow(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat = 1) {
    scope {
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: scale, y: scale)
        let p = NSBezierPath()
        p.move(to: .zero)
        for pt in [
            P(x: 0, y: -22), P(x: 5.7, y: -16.2), P(x: 10.6, y: -26.4), P(x: 15.2, y: -24.1),
            P(x: 10.3, y: -14.2), P(x: 18.6, y: -14.1),
        ] { p.line(to: pt) }
        p.close()
        p.lineJoinStyle = .round
        p.lineWidth = 2.5
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: col(0, 0.26).cgColor)
        C.white.setStroke()
        p.stroke()
        col(0x101518).setFill()
        p.fill()
    }
}
func cap(_ label: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ pressed: Double) {
    box(R(x: x, y: y - 16, width: w, height: 31), col(0xBDC9CA), 7)
    box(
        R(x: x, y: y - 13 - pressed * 2, width: w, height: 29), pressed > 0.5 ? col(0x1D5458) : col(0xF0F3F4),
        7)
    drawText(label, x + w / 2, y + 1 - 2 * pressed, font(16, .semibold), pressed > 0.5 ? .white : ink, 0.5)
}
func birds(_ t: Double) {
    for i in 0..<4 {
        let k = Double(i)
        let x = 560 + k * 27 + t * 4
        let y = 377 + sin(k + 2.3) * 13 + t * 0.8
        let a = NSBezierPath()
        let w = 6 + k.truncatingRemainder(dividingBy: 3) * 2
        let h = w * (0.35 + 0.17 * cos(1.9 * t - 1.3 * k))
        a.move(to: P(x: x - w, y: y + h))
        a.curve(
            to: P(x: x, y: y), controlPoint1: P(x: x - w * 0.7, y: y + h),
            controlPoint2: P(x: x - 2, y: y + 2))
        a.curve(
            to: P(x: x + w, y: y + h * 1.3), controlPoint1: P(x: x + 1, y: y + 2.2),
            controlPoint2: P(x: x + w * 0.6, y: y + h))
        col(0x214B58, 0.72).setStroke()
        a.lineWidth = 1.05
        a.lineCapStyle = .round
        a.stroke()
    }
}
// 演示数据固定。图层使用本次离线翻译的真实结果和选框，指针只画在视频中。
func brand() {
    logo.draw(in: R(x: 25, y: 452, width: 49, height: 49))
    drawText("Light Translate", 78, 477, font(22, .semibold), ink, 0, -0.40)
}
func keys(_ scene: Int, _ t: Double) {
    brand()
    let menu = scene == 0
    let image = scene == 3
    let f = font(16, .medium)
    if menu || image {
        let press = menu ? (t >= 0.62 && t < 2.78) : (t >= 0.4 && t < 2.52)
        let confirm = menu ? (t >= 3.45 && t < 3.8) : (t >= 3.04 && t < 3.37)
        let line = "to freeze, then right-drag and press"
        let keyX = 724 - printWidth(line, f) - 60
        drawText("Hold", keyX - 9, 476, f, ink, 1)
        cap("Fn", keyX, 476, 42, press ? 1 : 0)
        drawText(line, keyX + 51, 476, f, ink)
        cap("Return", 724, 476, 83, confirm ? 1 : 0)
    } else {
        drawText(scene == 1 ? "Select a word and hold" : "Select a sentence and hold", 754, 476, f, ink, 1)
        cap("Fn", 764, 476, 43, t >= 1.3 && t < 2.16 ? 1 : 0)
    }
}
func menuScene(_ t: Double) {
    let visible = t >= 0.28 && t < 3.58
    let start = P(x: 132, y: 291)
    let move = smooth((t - 1.72) / 0.91)
    let x = start.x + 284 * move
    let y = start.y - 56 * move
    scope {
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: col(0x0B182A, 0.22).cgColor)
        box(R(x: 84, y: 237, width: 56, height: 60), visible ? col(0xDCE8EA) : .white, 14)
        if visible { box(R(x: 147, y: 225, width: 280, height: 180), col(0xFCFCFC, 0.99), 16) }
    }
    for k in 0...2 {
        let ly = CGFloat(259 + k * 8)
        stroke(P(x: 100, y: ly), P(x: 124, y: ly), ink, 2.4)
    }
    if visible {
        drawText("Show Details", 174, 378, font(20, .medium), ink)
        drawText("Open File", 174, 340, font(20, .medium), ink)
        stroke(P(x: 166, y: 309), P(x: 408, y: 309), col(0xD4DDE0), 1)
        box(R(x: 157, y: 237, width: 260, height: 52), col(0xDFE9EC), 10)
        drawText("Save Changes", 174, 263, font(21, .semibold), ink)
        drawShot(t >= 0.85, t >= 1.72, t >= 2.63, "menuArea", start, P(x: x, y: y))
    } else if t >= 3.58 {
        let a = ease((t - 3.69) / 0.25)
        img("item", R(x: 146, y: 115 - 6 * (1 - a), width: 354, height: 174), a)
    }
    let u = smooth(t / 0.28)
    if t >= 1.72 && t <= 2.63 { cross(x, y) } else { arrow(x - 30 * (1 - u), y - 54 * (1 - u), 0.92) }
}
func cross(_ x: CGFloat, _ y: CGFloat) {
    for (color, w) in [(C.white, CGFloat(3)), (ink, CGFloat(1.5))] {
        stroke(P(x: x - 10, y: y), P(x: x + 10, y: y), color, w)
        stroke(P(x: x, y: y - 10), P(x: x, y: y + 10), color, w)
    }
}
func drawShot(_ ready: Bool, _ dragging: Bool, _ editing: Bool, _ panel: String, _ start: P, _ point: P) {
    guard ready else { return }
    scope {
        NSBezierPath(roundedRect: paper, xRadius: 18, yRadius: 18).addClip()
        if editing {
            img(panel, paper, 1, false)
        } else if dragging {
            let outline = NSBezierPath(rect: paper)
            let box = R(x: start.x, y: point.y, width: point.x - start.x, height: start.y - point.y)
            outline.append(NSBezierPath(rect: box))
            outline.windingRule = .evenOdd
            col(0, 0.25).setFill()
            outline.fill()
            C.white.setStroke()
            let edge = NSBezierPath(rect: box)
            edge.lineWidth = 1
            edge.stroke()
        } else {
            img("frozen", paper, 1, false)
        }
    }
}
func scene(_ id: Int, _ t: Double) {
    box(full, col(0xF7F8F5))
    ctx.draw(id == 3 ? dusk : intro, in: full)
    keys(id, t)
    if id == 0 {
        menuScene(t)
    } else if id == 1 || id == 2 {
        birds(t + Double(id) * 3)
        let word = id == 1
        let f = NSFont(name: "Baskerville", size: word ? 47 : 38) ?? font(37)
        let fi = NSFont(name: "Baskerville-Italic", size: 48) ?? f
        let x0: CGFloat = 78
        let y: CGFloat = word ? 350 : 357
        let x: CGFloat = word ? x0 + printWidth("We left before ", f) : x0
        let txt = "The first light touches the lake."
        let w = word ? printWidth("sunrise", fi) : printWidth(txt, f)
        let u = smooth((t - 0.26) / 0.83)
        let a = ease((t - 1.63) / 0.24)
        if u > 0 {
            let h: CGFloat = word ? 54 : 44
            box(R(x: x - 1, y: y - h / 2, width: (w + 2) * u, height: h), col(0x8CC7F7, 0.85), 3)
        }
        if word {
            drawText("We left before ", x0, y, f, ink)
            drawText("sunrise.", x, y, fi, ink)
            img("word", R(x: x - 10, y: y - 217 - 7 * (1 - a), width: 354, height: 174), a)
        } else {
            drawText(txt, x, y, f, ink)
            img("line", R(x: x - 9, y: y - 241 - 9 * (1 - a), width: 354, height: 202), a)
        }
        arrow(x + w * u, y - 10, 0.94)
    } else {
        let f = NSFont(name: "Baskerville-SemiBold", size: 41) ?? font(36, .semibold)
        drawText("Follow the trail to the lake.", 420, 299, f, col(0xFFF9E9), 0.5)
        let u = smooth((t - 1.35) / 0.93)
        let v = ease((t - 3.23) / 0.28)
        let x = 122 + 596 * u
        let y = 339 - 80 * u
        if t < 3.14 { drawShot(t >= 0.63, t >= 1.35, t >= 2.28, "region", P(x: 122, y: 339), P(x: x, y: y)) }
        img("poster", R(x: 119, y: 64 - 6 * (1 - v), width: 354, height: 174), v)
        if t >= 1.35 && t < 2.28 { cross(x, y) } else { arrow(x, y, 0.94) }
    }
}
func frame(_ t: Double) {
    let times: [Double] = [0, 5.5, 9.4, 13.05, 18]
    var id = 0
    for k in 1...3 where t >= times[k] { id = k }
    let local = t - times[id]
    if id > 0 && local < 0.24 {
        let v = local / 0.24
        box(full, col(0xF7F8F5))
        ctx.draw(intro, in: full)
        if id == 3 {
            scope {
                ctx.setAlpha(smooth(v))
                ctx.draw(dusk, in: full)
            }
        }
        brand()
        scope {
            ctx.setAlpha(smooth(abs(2 * v - 1)))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            if v < 0.5 { scene(id - 1, t - times[id - 1]) } else { scene(id, local) }
            ctx.endTransparencyLayer()
        }
    } else {
        scene(id, local)
    }
}
func overview() {
    grad(full, [col(0xD7E9E8), col(0xFBF4E7)], [0, 1])
    logo.draw(in: R(x: 27, y: 330, width: 86, height: 86))
    drawText("Light Translate", 34, 292, font(28, .semibold), ink, 0, -0.65)
    drawText("Translate text, menus", 35, 236, font(17, .regular), col(0x305357))
    drawText("and images on your Mac.", 35, 211, font(17, .regular), col(0x305357))
    drawText("Apple Silicon", 35, 113, font(14, .medium), col(0x416369))
    drawText("macOS 26 or later", 35, 91, font(14, .medium), col(0x416369))
    img("settings", R(x: 266, y: 49, width: 548, height: 548 * 578 / 764))
}
