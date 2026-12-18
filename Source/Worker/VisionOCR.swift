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
        if pointer != nil || narrow {
            let fast = VNRecognizeTextRequest()
            fast.recognitionLevel = .fast
            fast.recognitionLanguages = ["en-US"]
            // 快速路径只接受可信单行结果，避免同时运行两套语言纠错。
            fast.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image).perform([fast])
            if let pointer, let word = hit(in: fast.results ?? [], at: pointer, bounds: bounds, minimumConfidence: 0.5),
               word.contains(where: { $0.isASCII && $0.isLetter }) { return SourceText(word) }
            // 窄框只有一行可信的英文句子才采用快速结果。中文、小字、混排及多行仍用完整识别。
            if pointer == nil, let lines = fast.results, lines.count == 1,
               let line = lines.first, let first = line.topCandidates(1).first, first.confidence >= 0.5,
               first.string.allSatisfy({$0.isASCII}), first.string.contains(" "),
               NLLanguageRecognizer.dominantLanguage(for:first.string) == .english,
               plainMargins(in: image, around: line.boundingBox) {
                return SourceText(first.string, confirmedEnglish: true)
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
            let text = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            guard !text.isEmpty else { throw EmptyText() }
            return SourceText(text)
        }

        guard let word = hit(in: observations, at: pointer, bounds: bounds, minimumConfidence: 0) else {
            throw EmptyText()
        }
        return SourceText(word)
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
