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
        let narrow = allowFast && image.height <= 180 && image.width >= image.height * 3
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
               let first = lines.first?.topCandidates(1).first, first.confidence >= 0.5,
               first.string.allSatisfy({$0.isASCII}), first.string.contains(" "),
               NLLanguageRecognizer.dominantLanguage(for:first.string) == .english {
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
