import AVFoundation
import AppKit
import CoreVideo
import Foundation
import ImageIO
import zlib

// 以差分帧保留原生界面的细小文字和湖景渐变，无需外部图床。
extension Data {
    mutating func be16(_ v: Int) {
        var x = UInt16(v).bigEndian
        Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
    }
    mutating func be32(_ v: Int) {
        var x = UInt32(v).bigEndian
        Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
    }
    mutating func chunk(_ name: String, _ content: Data) {
        be32(content.count)
        var part = Data(name.utf8)
        part.append(content)
        let sum = part.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count)) }
        append(part)
        be32(Int(sum))
    }
}

struct Canvas {
    var width = 1050, height = 640
    var count = 0, seq = 0
    var body = Data()
    var previous: [UInt32] = []
    var duration = 0
    mutating func append(_ image: CGImage, ms: Int) {
        let data = image.dataProvider!.data! as Data
        let bytes = data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
        precondition(bytes.count == width * height)
        var l = width
        var t = height
        var r = -1
        var b = -1
        if previous.isEmpty {
            l = 0
            t = 0
            r = width - 1
            b = height - 1
        } else {
            for i in bytes.indices where previous[i] != bytes[i] {
                let x = i % width
                let y = i / width
                l = min(l, x)
                r = max(r, x)
                t = min(t, y)
                b = max(b, y)
            }
            if l > r {
                l = 0
                t = 0
                r = 0
                b = 0
            }
        }
        let w = r - l + 1
        let h = b - t + 1
        var diff = [UInt32](repeating: 0, count: w * h)
        for y in t...b {
            for x in l...r {
                let i = y * width + x
                if previous.isEmpty || bytes[i] != previous[i] {
                    precondition((bytes[i] >> 24) == 255)
                    diff[(y - t) * w + x - l] = bytes[i]
                }
            }
        }
        previous = bytes
        let img: CGImage = diff.withUnsafeMutableBytes { ptr in
            let c = CGContext(
                data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return c.makeImage()!
        }
        let out = NSMutableData()
        let dst = CGImageDestinationCreateWithData(out as CFMutableData, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, img, nil)
        precondition(CGImageDestinationFinalize(dst))
        let png = out as Data
        var ctl = Data()
        for k in [seq, w, h, l, t] { ctl.be32(k) }
        seq += 1
        ctl.be16(ms)
        ctl.be16(1000)
        ctl.append(contentsOf: [0, count == 0 ? 0 : 1])
        body.chunk("fcTL", ctl)
        var z = Data()
        var i = 8
        while i < png.count {
            let n = png[i..<i + 4].reduce(0) { $0 * 256 + Int($1) }
            let name = String(decoding: png[i + 4..<i + 8], as: UTF8.self)
            if name == "IHDR" { precondition(png[i + 16] == 8 && png[i + 17] == 6 && png[i + 20] == 0) }
            if name == "IDAT" { z.append(png[i + 8..<i + 8 + n]) }
            i += n + 12
        }
        if count == 0 {
            body.chunk("IDAT", z)
        } else {
            var d = Data()
            d.be32(seq)
            seq += 1
            d.append(z)
            body.chunk("fdAT", d)
        }
        count += 1
        duration += ms
    }
    func export(_ path: String) throws {
        var out = Data([137, 80, 78, 71, 13, 10, 26, 10])
        var header = Data()
        header.be32(width)
        header.be32(height)
        header.append(contentsOf: [8, 6, 0, 0, 0])
        out.chunk("IHDR", header)
        out.chunk("sRGB", Data([0]))
        var ac = Data()
        ac.be32(count)
        ac.be32(0)
        out.chunk("acTL", ac)
        out.append(body)
        out.chunk("IEND", Data())
        try out.write(to: URL(fileURLWithPath: path))
        print("frames", count, "bytes", out.count, "ms", duration)
    }
}
@main enum Preview {
    static func main() throws {
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        var clip = Canvas()
        var plan: [(Int, Double, Int)] = [(0, 3.1, 1300), (0, 3.46, 230), (0, 3.8, 100), (0, 4.85, 1530)]
        for (k, n) in [(1, 24), (2, 24), (3, 45), (0, 36)] {
            for i in 0...n {
                plan.append((k, Double(i) * 0.08, i == n && k != 0 ? 1500 : 80))
            }
        }
        for (id, time, ms) in plan {
            autoreleasepool {
                let a = art(clip.width, clip.height) { scene(id, time) }
                clip.append(a, ms: ms)
            }
        }
        try clip.export("assets/preview.png")
        let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: "assets/preview.png") as CFURL, nil)!
        precondition(CGImageSourceGetCount(source) == plan.count)
        var n = 0
        for i in plan.indices {
            autoreleasepool {
                let im = CGImageSourceCreateImageAtIndex(source, i, nil)!
                precondition(im.width == clip.width && im.height == clip.height)
                let expect = art(clip.width, clip.height) { scene(plan[i].0, plan[i].1) }
                let decoded = art(clip.width, clip.height) { ctx.draw(im, in: full) }
                if (decoded.dataProvider!.data! as Data) == (expect.dataProvider!.data! as Data) { n += 1 }
            }
        }
        print("frames identical after decode", n)
        guard n == plan.count else { exit(3) }
    }
}
