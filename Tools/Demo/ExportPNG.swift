import Foundation
import ImageIO

// 仅在导出时保留渲染所需的标准 PNG 数据块。原始窗口、QA 和像素数据不变。
@main enum ExportPNG {
    static func main() throws {
        for name in [
            "frozen", "menu", "menu-result", "lookup", "selection", "region", "image-result", "overview",
        ] {
            let data = try Data(contentsOf: URL(fileURLWithPath: "cache/stills/" + name + ".png"))
            guard data.prefix(8) == Data([137, 80, 78, 71, 13, 10, 26, 10]) else { exit(1) }
            var content = Data(data.prefix(8))
            var i = 8
            while i < data.count {
                let length = data[i..<i + 4].reduce(0) { $0 * 256 + Int($1) }
                let kind = String(decoding: data[i + 4..<i + 8], as: UTF8.self)
                let end = i + length + 12
                if ["IHDR", "sRGB", "IDAT", "IEND"].contains(kind) {
                    content.append(data[i..<end])
                } else {
                    guard kind == "eXIf" else { exit(2) }
                }
                i = end
            }
            let src = CGImageSourceCreateWithData(content as CFData, nil)!
            let image = CGImageSourceCreateImageAtIndex(src, 0, nil)!
            guard image.width == 1680 && image.height == 1024 && CGImageSourceGetCount(src) == 1 else {
                exit(3)
            }
            try content.write(to: URL(fileURLWithPath: "assets/" + name + ".png"), options: .atomic)
            print(name, "validated", data.count - content.count, "metadata bytes omitted")
        }
    }
}
