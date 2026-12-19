import CoreText
import CoreGraphics
import Foundation
import NaturalLanguage
import Vision

enum VisionOCR {
    struct EmptyText: Error {}
    // 新应用首次使用高精度 Vision 可能要准备几十秒。在用户启用屏幕识别后用合成文字初始化一次。
    static func prepareRecognition() -> Bool {
        let width = 340, height = 84
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let label = NSAttributedString(string: "Quick translation", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 34, nil)
        ])
        context.textPosition = CGPoint(x: 20, y: 26)
        CTLineDraw(CTLineCreateWithAttributedString(label), context)
        guard let image = context.makeImage() else { return false }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return (try? recognize(image, bounds: bounds, allowFast: false)) != nil
    }

    static func recognize(_ image: CGImage, bounds: CGRect, pointer: CGPoint? = nil,
                          allowFast: Bool = true) throws -> SourceText {
        // 单词使用快速识别。低置信度、非拉丁文字和整段内容交给多语言模型。
        let narrow = allowFast && image.height <= 256 && image.width >= image.height * 3
        var checked: [Line]?
        // 短标签有明确的中英文混排特征时先做一次双语识别，无法确认则沿用原有流程。
        if pointer == nil && allowFast, let bands = labelBands(image) {
            let items = readLabel(image, chineseFirst: true)
            if let labels = bilingual(image, bands, items, narrow: narrow) {
                return SourceText(labels.joined(separator: "\n"))
            }
            checked = lines(items)
        }
        if pointer != nil || narrow {
            let fast = VNRecognizeTextRequest()
            fast.recognitionLevel = .fast
            fast.recognitionLanguages = ["en-US"]
            // 快速路径只接受可信单行结果，避免同时运行两套语言纠错。
            fast.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image).perform([fast])
            if let pointer, let word = hit(in: fast.results ?? [], at: pointer, bounds: bounds, minimumConfidence: 0.5),
               word.contains(where: { $0.isASCII && $0.isLetter }) { return SourceText(word) }
            // 对可信的英文保持原来的快速路径。中文有时会被漏掉或变成一串字母和符号。
            if pointer == nil, let lines = fast.results, lines.count == 1,
               let line = lines.first, let first = line.topCandidates(1).first, first.confidence >= 0.5 {
                let text = first.string
                let reliable = text.allSatisfy(\.isASCII) && text.contains(" ")
                    && NLLanguageRecognizer.dominantLanguage(for: text) == .english
                    && plainMargins(in: image, around: line.boundingBox)
                // 保留常规英文原有结果和耗时。只有夹杂异常符号时才检查已通过的英文行。
                if reliable && text.allSatisfy({ $0.isLetter || $0.isNumber || " .,!?:;'-".contains($0) }) {
                    return SourceText(text, confirmedEnglish: true)
                }
                // 快速结果有可能只覆盖了英文半行。检测同一高度的其余部分。
                let band = CGRect(x: 0, y: line.boundingBox.minY, width: 1, height: line.boundingBox.height)
                if possibleLabel(text, partial: true), complexGlyphs(image, band) {
                    let result = checked ?? reread(image, chineseFirst: true)
                    checked = result
                    if result.count == 1, plainMargins(in: image, around: result[0].box),
                       let mixed = repair(text, using: result[0].text, partial: !reliable) {
                        return SourceText(mixed)
                    }
                }
                if reliable { return SourceText(text, confirmedEnglish: true) }
            }
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let observations = request.results ?? []
        guard let pointer else {
            let text = readRegion(image, observations, checked: checked).joined(separator: "\n")
            guard !text.isEmpty else { throw EmptyText() }
            return SourceText(text)
        }

        guard let word = hit(in: observations, at: pointer, bounds: bounds, minimumConfidence: 0) else {
            throw EmptyText()
        }
        return SourceText(word)
    }

    // 只对底色简单的短标签预判。记录实际行范围和词间距，避免再跑一次完整的语言判定。
    private struct Band {
        let rect: CGRect
        let gaps: [Range<Int>]
    }

    private static func labelBands(_ image: CGImage) -> [Band]? {
        let w = image.width, h = image.height
        guard w * h <= 1_048_576, image.bitsPerComponent == 8, image.bitsPerPixel == 32,
              image.bytesPerRow == 4 * w, let data = image.dataProvider?.data, CFDataGetLength(data) == 4 * w * h,
              let pixels = CFDataGetBytePtr(data) else { return nil }
        let base = Int(pixels[1])
        func ink(_ x: Int, _ y: Int) -> Bool {
            abs(Int(pixels[(y * w + x) * 4 + 1]) - base) > 96
        }
        func band(_ top: Int, _ bottom: Int) -> Band? {
            let height = bottom - top
            guard height >= 12 else { return nil }
            var gaps = [Range<Int>]()
            var minX = w, maxX = 0, width = 0, first = bottom, last = top, peak = 0
            var previous = 0, vertical = 0, priorVertical = 0, dense = false, simple = false
            // 同一列多段笔画可能来自方字，也可能来自百分号等符号。结合邻字和竖笔再判断。
            for x in 0...w {
                var count = 0, run = 0
                if x < w {
                    for y in top..<bottom {
                        if ink(x, y) {
                            if run == 0 { count += 1 }
                            run += 1
                            vertical = max(vertical, run)
                            first = min(first, y)
                            last = max(last, y)
                        } else { run = 0 }
                    }
                }
                if count > 0 {
                    if width == 0, maxX > 0, (x - maxX) * 5 >= height { gaps.append(maxX..<x) }
                    minX = min(minX, x)
                    maxX = x + 1
                    width += 1
                    peak = max(peak, count)
                } else if width > 0 {
                    let inkHeight = last - first + 1
                    let tall = inkHeight * 6 >= height * 5
                    if peak >= 4 || (peak >= 3 && tall && previous > 0 && max(width, previous) * 6 >= height * 5
                            && max(vertical, priorVertical) * 3 >= height * 2) {
                        dense = true
                    }
                    if width * 4 < height * 3 && (peak <= 2 || inkHeight * 4 < height * 3) { simple = true }
                    previous = peak >= 3 && tall ? width : 0
                    priorVertical = vertical
                    vertical = 0
                    width = 0
                    first = bottom
                    last = top
                    peak = 0
                }
            }
            guard dense, simple, !gaps.isEmpty, minX > 0, maxX < w else { return nil }
            return Band(rect: CGRect(x: minX, y: top, width: maxX - minX, height: height), gaps: gaps)
        }
        return withExtendedLifetime(data) {
            // 同色空行用整行比较跳过。遇到渐变、阴影时仍按前景阈值判断。
            guard !(0..<w).contains(where: { ink($0, 0) }) else { return nil }
            var result = [Band](), top = -1
            for y in 0...h {
                let active = y < h && memcmp(pixels, pixels.advanced(by: y * w * 4), w * 4) != 0
                    && (0..<w).contains { ink($0, y) }
                if active {
                    if top == -1 { top = y }
                } else if top >= 0 {
                    guard top > 0, y < h, result.count < 4, let row = band(top, y) else { return nil }
                    result.append(row)
                    top = -1
                }
            }
            return result.isEmpty ? nil : result
        }
    }

    private static func bilingual(_ image: CGImage, _ bands: [Band],
                                  _ items: [VNRecognizedTextObservation], narrow: Bool) -> [String]? {
        guard items.count == bands.count else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        var output = [String]()
        for (item, band) in zip(items.sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }), bands) {
            let r = item.boundingBox, box = band.rect
            guard abs((1 - r.midY) * h - box.midY) < box.height * 0.35,
                  r.minX * w < box.minX + box.height * 0.25, r.maxX * w > box.maxX - box.height * 0.25,
                  let candidate = item.topCandidates(1).first else { return nil }
            let text = candidate.string
            guard text.count <= 60, text.filter(han).count >= 2,
                  text.allSatisfy({ $0.isASCII || han($0) }),
                  text.split(whereSeparator: { !$0.isASCII || !$0.isLetter }).contains(where: { $0.count >= 3 })
            else { return nil }
            // 中文开头、英文紧跟的短标签，双语模型有时会分错词并拼错英文。
            // 实际间距不支持分词时，保留窄框原有的英文核对，并复用这次结果。
            if narrow, let first = text.first, han(first), text.contains(" "),
               band.gaps.count == 1, CGFloat(band.gaps[0].count) < box.height * 0.30 {
                return nil
            }
            // Vision 偶尔会合并中英文。只有实际间距足够且落在文字边界时才补空格。
            var line = ""
            for i in text.indices {
                if let prev = line.last, !prev.isWhitespace, !text[i].isWhitespace, han(prev) != han(text[i]),
                   let b = try? candidate.boundingBox(for: i..<text.index(after: i))?.boundingBox {
                    let x = b.minX * w
                    let tolerance = box.height * 0.16
                    if let gap = band.gaps.first(where: {
                        x >= CGFloat($0.lowerBound) - tolerance && x <= CGFloat($0.upperBound) + tolerance
                    }) {
                        // 系统字体本身也会给紧邻的中英文留白。间距不明确时保留原结果。
                        // 留半个像素给栅格化取整。已有分词空格时可参考另一侧的间距。
                        let minimum = box.height * (text.contains(" ") && band.gaps.count > 1 ? 0.25 : 0.30)
                        if CGFloat(gap.count) + 0.5 >= minimum { line.append(" ") }
                    }
                }
                line.append(text[i])
            }
            output.append(line)
        }
        return output
    }

    struct Line {
        let box: CGRect
        let confidence: Float
        var text: String
    }

    private static func lines(_ observations: [VNRecognizedTextObservation]) -> [Line] {
        observations.compactMap { item in
            guard let first = item.topCandidates(1).first else { return nil }
            return Line(box: item.boundingBox, confidence: first.confidence, text: first.string)
        }
    }

    // Vision 原点在左下。只有所有行都有共同横向范围、纵向互不交叠时才纠正行序。
    static func ordered(_ rows: [Line]) -> [Line] {
        guard rows.count > 1, let left = rows.lazy.map(\.box.minX).max(),
              let right = rows.lazy.map(\.box.maxX).min(), left < right else { return rows }
        let result = rows.sorted { $0.box.midY > $1.box.midY }
        for (a, b) in zip(result, result.dropFirst()) where a.box.minY < b.box.maxY { return rows }
        return result
    }

    private static func han(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        return (0x4E00...0x9FFF).contains(scalar.value)
    }

    // 拉丁单词通常不会在一列里有四段分离笔画。两个相邻方字各有三段时也值得复核。
    // 这两项只决定是否值得调用 Vision，不根据像素猜字。使用 RGB/BGR 共有的绿色通道。
    private static func complexGlyphs(_ image: CGImage, _ box: CGRect) -> Bool {
        let w = image.width, h = image.height
        // 限制在小框内，避免为整屏大图复制数据并运行第二次全图识别。
        guard w*h <= 1_048_576, image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.bytesPerRow == 4*w,
              let data = image.dataProvider?.data, CFDataGetLength(data) == 4*w*h,
              let p = CFDataGetBytePtr(data) else { return false }
        let r = CGRect(x: box.minX * CGFloat(w), y: (1-box.maxY) * CGFloat(h),
                       width: box.width * CGFloat(w), height: box.height * CGFloat(h))
            .integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !r.isEmpty else { return false }
        let y0 = Int(r.minY), y1 = Int(r.maxY)
        let side = Int(r.height * 0.75)
        let background = Int(p[1])
        var width = 0, first = y1, last = y0, peak = 0, previousSquare = false
        func square() -> Bool {
            peak >= 3 && width >= side && width <= Int(r.height * 1.25) && last - first + 1 >= side
        }
        return withExtendedLifetime(data) {
            for x in Int(r.minX)..<Int(r.maxX) {
                var strokes = 0, wasInk = false
                for y in y0..<y1 {
                    let ink = abs(Int(p[4*(y*w+x)+1]) - background) > 96
                    if ink {
                        if !wasInk { strokes += 1 }
                        first = min(first, y)
                        last = max(last, y)
                    }
                    wasInk = ink
                }
                if strokes >= 4 { return true }
                if strokes > 0 {
                    width += 1
                    peak = max(peak, strokes)
                    continue
                }
                guard width > 0 else { continue }
                if previousSquare && square() { return true }
                previousSquare = square()
                width = 0
                peak = 0
                first = y1
                last = y0
            }
            return previousSquare && square()
        }
    }

    private static func possibleLabel(_ text: String, partial: Bool = false) -> Bool {
        guard text.count <= 60, !text.contains(where: han) else { return false }
        let tokens = text.split(separator: " ")
        return ((partial ? 1 : 2)...6).contains(tokens.count)
            && tokens.contains { $0.count >= 3 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
    }

    // 只替换一段疑似错读的文字，保留已识别的英文、大小写和间隔。
    static func repair(_ text: String, using alternate: String, partial: Bool = false) -> String? {
        guard let start = alternate.firstIndex(where: han), let last = alternate.lastIndex(where: han),
              start != last, alternate[start...last].allSatisfy(han) else { return nil }
        let left = alternate[..<start].trimmingCharacters(in: .whitespaces)
        let right = alternate[alternate.index(after: last)...].trimmingCharacters(in: .whitespaces)
        guard (left + " " + right).split(separator: " ").contains(where: {
            $0.count >= 3 && $0.allSatisfy { $0.isASCII && $0.isLetter }
        }), text.hasPrefix(left), text.hasSuffix(right) else { return nil }
        if partial, (left.isEmpty || right.isEmpty), left + right == text,
           alternate.hasPrefix(text + " ") || alternate.hasSuffix(" " + text) {
            return alternate
        }
        guard text.count > left.count + right.count else { return nil }
        let middle = text.dropFirst(left.count).dropLast(right.count)
        let unknown = middle.trimmingCharacters(in: .whitespaces)
        guard !unknown.isEmpty, unknown.count <= 8,
              left.isEmpty || middle.first == " ", right.isEmpty || middle.last == " ",
              !unknown.split(separator: " ").contains(where: {
                  $0.count >= 4 && $0.allSatisfy { $0.isASCII && $0.isLetter }
              }) else { return nil }
        return left + (middle.first == " " ? " " : "") + alternate[start...last]
            + (middle.last == " " ? " " : "") + right
    }

    private static func reread(_ image: CGImage, chineseFirst: Bool) -> [Line] {
        lines(readLabel(image, chineseFirst: chineseFirst))
    }

    private static func readLabel(_ image: CGImage, chineseFirst: Bool) -> [VNRecognizedTextObservation] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.recognitionLanguages = chineseFirst ? ["zh-Hans", "en-US"] : ["en-US"]
        r.usesLanguageCorrection = true
        r.automaticallyDetectsLanguage = false
        do { try VNImageRequestHandler(cgImage: image).perform([r]) } catch { return [] }
        return r.results ?? []
    }

    private static func replacement(for text: String, at box: CGRect, in alternatives: [Line]) -> String? {
        let matches = alternatives.filter { $0.box.contains(CGPoint(x: box.midX, y: box.midY)) }
        guard matches.count == 1 else { return nil }
        return repair(text, using: matches[0].text)
    }

    private static func readRegion(_ image: CGImage, _ observations: [VNRecognizedTextObservation],
                                   checked: [Line]?) -> [String] {
        let input = lines(observations)
        var rows = ordered(input)
        // 两行倒序且末行明显更小，有时会被当成倒置的英文。只对疑似倒置的小字做局部复核。
        if rows.count == 2, rows[0].box != input[0].box,
           rows[1].box.height < rows[0].box.height * 0.65, rows[1].confidence <= 0.5,
           rows[1].text.count <= 3, rows[1].text.allSatisfy(\.isASCII),
           rows[0].text.allSatisfy(\.isASCII), rows[0].text.contains(where: \.isLetter) {
            let line = rows[1].box
            let w = CGFloat(image.width), h = CGFloat(image.height)
            let pad = line.height * h
            let box = CGRect(x: (line.minX*w).rounded(), y: ((1-line.maxY)*h).rounded(),
                             width: (line.width*w).rounded(), height: pad.rounded())
                .insetBy(dx: -pad.rounded(), dy: -pad.rounded())
            if let crop = image.cropping(to: box) {
                let local = reread(crop, chineseFirst: false)
                if local.count == 1, local[0].confidence > rows[1].confidence,
                   local[0].text.count == rows[1].text.count,
                   local[0].text.allSatisfy({ $0.isASCII && $0.isLetter }) {
                    rows[1].text = local[0].text
                }
            }
            return rows.map(\.text)
        }

        // 仅复核短标签。按几何位置匹配，不用中文优先结果覆盖其他行。
        guard (1...4).contains(rows.count) else { return rows.map(\.text) }
        let suspects = rows.indices.filter { possibleLabel(rows[$0].text) && complexGlyphs(image, rows[$0].box) }
        guard !suspects.isEmpty else { return rows.map(\.text) }
        let alternatives = checked ?? reread(image, chineseFirst: true)
        for i in suspects {
            if let update = replacement(for: rows[i].text, at: rows[i].box, in: alternatives) {
                rows[i].text = update
            }
        }
        return rows.map(\.text)
    }

    // 英文快速识别会忽略旁边的汉字和较小的第二行。只有文字框外确实是纯底色时才采纳结果。
    // 裁剪结果为连续的 8 位 RGBA。只检查候选框之外的像素，不创建另一张全图。
    static func plainMargins(in image: CGImage, around box: CGRect) -> Bool {
        let w = image.width, h = image.height
        guard image.bitsPerComponent == 8, image.bitsPerPixel == 32,
              image.bytesPerRow == 4*w, let data = image.dataProvider?.data,
              CFDataGetLength(data) == 4*w*h, let pixels = CFDataGetBytePtr(data) else { return false }
        let rect = CGRect(x: box.minX * CGFloat(w), y: (1 - box.maxY) * CGFloat(h),
                          width: box.width * CGFloat(w), height: box.height * CGFloat(h))
            .insetBy(dx: -4, dy: -4).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !rect.isEmpty else { return false }
        let x0 = Int(rect.minX), x1 = Int(rect.maxX), y0 = Int(rect.minY), y1 = Int(rect.maxY)
        // 允许纯色区域有轻微抗锯齿与渐变。照片、复杂底色或额外笔画走多语种识别。
        let r = Int(pixels[0]), g = Int(pixels[1]), b = Int(pixels[2])
        func plain(_ start: Int, _ end: Int) -> Bool {
            for x in start..<end {
                let p = pixels + x*4
                if abs(Int(p[0])-r) > 24 || abs(Int(p[1])-g) > 24 || abs(Int(p[2])-b) > 24 { return false }
            }
            return true
        }
        return withExtendedLifetime(data) {
            for y in 0..<h {
                let row = y*w
                if y < y0 || y >= y1 {
                    if !plain(row, row+w) { return false }
                } else if !plain(row, row+x0) || !plain(row+x1, row+w) { return false }
            }
            return true
        }
    }

    private static func hit(in observations: [VNRecognizedTextObservation], at pointer: CGPoint,
                            bounds: CGRect, minimumConfidence: Float) -> String? {
        // Vision 原点在左下，Quartz 在左上。用点计算，兼容不同 Retina 倍率。
        let cursor = CGPoint(x: (pointer.x - bounds.minX) / bounds.width, y: 1 - (pointer.y - bounds.minY) / bounds.height)
        let dx = 3 / bounds.width
        let dy = 3 / bounds.height
        var best: (word: String, distance: CGFloat)?
        for line in observations where line.boundingBox.insetBy(dx: -dx, dy: -dy).contains(cursor) {
            guard let candidate = line.topCandidates(1).first, candidate.confidence >= minimumConfidence else { continue }
            let text = candidate.string
            for range in WordBoundary.ranges(text) {
                guard let fragment = try? candidate.boundingBox(for: range) else { continue }
                let box = fragment.boundingBox
                guard box.insetBy(dx: -dx, dy: -dy).contains(cursor) else { continue }
                let distance = hypot((cursor.x - box.midX) * bounds.width, (cursor.y - box.midY) * bounds.height)
                if best == nil || distance < best!.distance { best = (String(text[range]), distance) }
            }
        }
        return best?.word
    }
}
