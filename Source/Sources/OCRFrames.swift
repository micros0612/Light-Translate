import Foundation
import CoreGraphics
import NaturalLanguage

enum WordBoundary {
    static func ranges(_ text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            // 保留英文复合词和撇号，如 event-driven 和 don't。
            if let last = result.last,
               ["-", "‑", "'", "’"].contains(String(text[last.upperBound..<range.lowerBound])),
               text[last.lowerBound].isASCII, text[range.lowerBound].isASCII {
                result[result.count - 1] = last.lowerBound..<range.upperBound
            } else {
                result.append(range)
            }
            return true
        }
        return result
    }

    static func word(in text: String, utf16Offset offset: Int) -> String? {
        // AX 给出 UTF-16 偏移。只对空白分隔的纯英文字母直接取界，其余交给原分词器。
        guard offset >= 0 else { return nil }
        let units = text.utf16
        guard let hit = units.index(units.startIndex, offsetBy: offset, limitedBy: units.endIndex),
              hit != units.endIndex else { return nil }
        func letter(_ c: UInt16) -> Bool { (65...90).contains(c) || (97...122).contains(c) }
        func space(_ c: UInt16) -> Bool { c == 32 || (9...13).contains(c) }
        if letter(units[hit]) {
            var lo = hit
            var hi = units.index(after: hit)
            while lo > units.startIndex && letter(units[units.index(before: lo)]) { units.formIndex(before: &lo) }
            while hi < units.endIndex && letter(units[hi]) { units.formIndex(after: &hi) }
            if (lo == units.startIndex || space(units[units.index(before: lo)])),
               (hi == units.endIndex || space(units[hi])) {
                return String(text[lo..<hi])
            }
        }
        for range in ranges(text) where NSLocationInRange(offset, NSRange(range, in: text)) {
            return String(text[range])
        }
        return nil
    }
}

// 只传递已由快速识别明确验证的语种。其余来源仍走统一的语种判断。
struct SourceText {
    let text: String
    let confirmedEnglish: Bool

    init(_ text: String, confirmedEnglish: Bool = false) {
        self.text = text
        self.confirmedEnglish = confirmedEnglish
    }

    // 单字节语种标记后接原始 UTF-8，保留换行和空的识别结果。
    var packet: Data {
        var data = Data([confirmedEnglish ? 1 : 0])
        data.append(contentsOf: text.utf8)
        return data
    }

    init(packet: Data) throws {
        guard let flag = packet.first, flag <= 1 else { throw OCRPacket.Failure.invalidImage }
        text = String(decoding: packet.dropFirst(), as: UTF8.self)
        confirmedEnglish = flag == 1
    }
}

// 两个本机进程共用匿名管道。仅发送单次截取的像素和坐标，不写入文件。
// 两端从同一份声明按相同架构构建。定长部分只有可直接拷贝的数值，不能包含对象或地址。
struct OCRFrame: BitwiseCopyable {
    let width, height, row, componentBits, pixelBits: Int
    let format: UInt32
    private let hasPointer: UInt32
    let bounds: CGRect
    private let location: CGPoint
    var pointer: CGPoint? { hasPointer == 1 ? location : nil }

    init(_ image: CGImage, bounds: CGRect, pointer: CGPoint?) {
        width = image.width
        height = image.height
        row = image.bytesPerRow
        componentBits = image.bitsPerComponent
        pixelBits = image.bitsPerPixel
        format = image.bitmapInfo.rawValue
        hasPointer = pointer == nil ? 0 : 1
        self.bounds = bounds
        location = pointer ?? .zero
    }

    // 色彩空间的名字长度不固定，放在帧参数之后。像素管道保持原格式。
    func packet(colorSpace: CGColorSpace?) -> Data {
        var data = withUnsafeBytes(of: self) { Data($0) }
        if let name = colorSpace?.name as String? { data.append(contentsOf: name.utf8) }
        return data
    }

    static func decode(_ packet: Data) throws -> (OCRFrame, CGColorSpace?) {
        let size = MemoryLayout<OCRFrame>.size
        guard packet.count >= size else { throw OCRPacket.Failure.invalidImage }
        let frame = packet.withUnsafeBytes { $0.loadUnaligned(as: OCRFrame.self) }
        let name = packet.dropFirst(size)
        let space = name.isEmpty ? nil : CGColorSpace(name: String(decoding: name, as: UTF8.self) as CFString)
        return (frame, space)
    }
}

enum OCRPacket {
    enum Failure: Error { case disconnected, invalidImage }

    static func send(_ data: Data, to pipe: FileHandle) throws {
        var count = UInt32(data.count)
        try withUnsafeBytes(of: &count) { try pipe.write(contentsOf: $0) }
        try pipe.write(contentsOf: data)
    }

    static func receive(from pipe: FileHandle) throws -> Data {
        let bytes = MemoryLayout<UInt32>.size
        let header = pipe.readData(ofLength: bytes)
        guard header.count == bytes else { throw Failure.disconnected }
        let count = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        if count == 0 { return Data() }
        let payload = pipe.readData(ofLength: count)
        guard payload.count == count else { throw Failure.disconnected }
        return payload
    }
}
