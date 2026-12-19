import CoreGraphics
import Foundation

@main enum LayoutCheck {
    // 构造确定的 Vision 坐标，不依赖识别引擎碰巧产生乱序。
    static func main() {
        typealias Line = VisionOCR.Line
        func make(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat = 0.1) -> Line {
            Line(box: CGRect(x: x, y: y, width: w, height: h), confidence: 1, text: text)
        }
        var total = 0
        func verify(_ rows: [Line], _ expected: [String]) {
            precondition(VisionOCR.ordered(rows).map(\.text) == expected)
            total += 1
        }
        let a = make("A", x: 0.10, y: 0.8, w: 0.4)
        let b = make("B", x: 0.12, y: 0.5, w: 0.3)
        let c = make("C", x: 0.11, y: 0.1, w: 0.05, h: 0.03)
        let d = make("D", x: 0.72, y: 0.8, w: 0.18)
        let overlap = make("X", x: 0.10, y: 0.42, w: 0.4)
        verify([], [])
        verify([a], ["A"])
        verify([a, b, c], ["A", "B", "C"])
        verify([c, a], ["A", "C"])
        verify([c, a, b], ["A", "B", "C"])
        verify([b, c, a], ["A", "B", "C"])
        verify([c, b, a], ["A", "B", "C"])
        verify([c, d], ["C", "D"])
        verify([c, b, a, d], ["C", "B", "A", "D"])
        verify([d, a], ["D", "A"])
        verify([overlap, b], ["X", "B"])
        verify([b, b, a], ["B", "B", "A"])
        func check(_ source: String, _ alternative: String, _ expected: String?, partial: Bool = false) {
            precondition(VisionOCR.repair(source, using: alternative, partial: partial) == expected)
            total += 1
        }
        check("Language 1a", "Language 语言", "Language 语言")
        check("+X English", "中文 English", "中文 English")
        check("Menu 1a", "Menu菜单", "Menu 菜单")
        check("English and", "English and 中文", "English and 中文", partial: true)
        check("English and", "English and 中文", nil)
        check("English", "English中文", nil, partial: true)
        check("Language 1a", "language 语言", nil)
        check("Save File", "Save 文件", nil)
        check("Open Settings", "Open 设置", nil)
        check("List", "Lis中文", nil)
        check("Export PNG", "输出图片", nil)
        check("abc *4", "abc 中", nil)
        check("abc *4", "abc 中文 abc 文件", nil)
        check("abc *4", "abc", nil)
        check("Apple menu", "Apple manu", nil)
        print("PASS LayoutCheck", total)
    }
}
