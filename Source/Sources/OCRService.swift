import Foundation
import CoreGraphics
import CommonCrypto

// 识别进程只读取本应用的匿名管道。主进程负责系统权限、屏幕取样和翻译。
final class OCRService: @unchecked Sendable {
    static let shared = OCRService()
    private let queue = DispatchQueue(label: "local.qingtranslate.ocr", qos: .userInitiated)
    private var worker: (process: Process, input: FileHandle, output: FileHandle)?
    private var idle: DispatchWorkItem?

    // 缓存只保留最近八秒的摘要和文字。相同坐标的画面可能早已变化。
    private struct Key: Equatable {
        let digest: Data
        let width, height, row, bits: Int
        let format: UInt32
    }
    private var recent: [(key: Key, text: SourceText, at: Double)] = []

    static func makeProcess() -> Process {
        let process = Process()
        let directory = Bundle.main.executableURL!.deletingLastPathComponent()
        process.executableURL = directory.appendingPathComponent("LightOCR")
        process.qualityOfService = .userInitiated
        return process
    }

    // 确认选框后预启动子进程。这里只准备管道，不读取屏幕。
    func prime() {
        queue.async {
            try? self.start()
            self.releaseWhenIdle()
        }
    }

    private func start() throws {
        if worker?.process.isRunning == true { return }
        let process = Self.makeProcess()
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        worker = (process, input.fileHandleForWriting, output.fileHandleForReading)
    }

    private func releaseWhenIdle() {
        idle?.cancel()
        let item = DispatchWorkItem { [weak self] in
            try? self?.worker?.input.close()
            self?.worker = nil
            self?.recent.removeAll()
            self?.idle = nil
        }
        idle = item
        queue.asyncAfter(deadline: .now() + 6, execute: item)
    }

    // 仅取消属于本次请求的识别。在管道提交完整帧后才允许中断对应进程。
    private final class Ticket: @unchecked Sendable {
        let lock = NSLock()
        var cancelled = false
        var active: Process?

        func cancel() {
            lock.withLock {
                cancelled = true
                if let active, active.isRunning { active.terminate() }
            }
        }
    }

    func recognize(_ image: CGImage, bounds: CGRect, pointer: CGPoint?) async throws -> SourceText {
        try Task.checkCancellation()
        let ticket = Ticket()
        let result: SourceText = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    defer { self.releaseWhenIdle() }
                    do {
                        let text = try autoreleasepool {
                            try self.read(image, bounds: bounds, pointer: pointer, ticket: ticket)
                        }
                        continuation.resume(returning: text)
                    } catch {
                        try? self.worker?.input.close()
                        self.worker = nil
                        if ticket.lock.withLock({ ticket.cancelled }) {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(throwing: Notice(L("Could not recognize this image. Try a different area.", "图片识别失败，请调整选区后重试。")))
                        }
                    }
                }
            }
        } onCancel: { ticket.cancel() }
        try Task.checkCancellation()
        if !result.text.isEmpty { return result }
        if pointer != nil {
            throw Notice(L("No word found. Hold the trigger key and right-drag.", "指针下没有识别到单词。可以长按触发键并用右键框选。"))
        }
        throw Notice(L("No text detected. Zoom in and try again.", "框内没有识别到文字，请放大内容后重试。"))
    }

    private func read(_ image: CGImage, bounds: CGRect, pointer: CGPoint?, ticket: Ticket) throws -> SourceText {
        if ticket.lock.withLock({ ticket.cancelled }) { throw CancellationError() }
        guard let data = image.dataProvider?.data else { throw OCRPacket.Failure.invalidImage }
        let byteCount = CFDataGetLength(data)
        let frame = OCRFrame(image, bounds: bounds, pointer: pointer)
        var key: Key?
        if pointer == nil && byteCount <= 8 * 1024 * 1024 {
            // 直接读取已有像素。命中缓存时不再桥接整帧，摘要仍是完整的 SHA-256。
            var digest = Data(count: Int(CC_SHA256_DIGEST_LENGTH))
            digest.withUnsafeMutableBytes { buffer in
                _ = CC_SHA256(CFDataGetBytePtr(data), CC_LONG(byteCount), buffer.bindMemory(to: UInt8.self).baseAddress)
            }
            let id = Key(digest: digest, width: frame.width, height: frame.height,
                         row: frame.row, bits: frame.pixelBits, format: frame.format)
            let now = ProcessInfo.processInfo.systemUptime
            recent.removeAll { now - $0.at >= 8 }
            if let hit = recent.last(where: { $0.key == id }) { return hit.text }
            key = id
        }
        try start()
        guard let worker else { throw OCRPacket.Failure.disconnected }
        try OCRPacket.send(frame.packet(colorSpace: image.colorSpace), to: worker.input)
        try OCRPacket.send(data as Data, to: worker.input)
        try ticket.lock.withLock {
            if ticket.cancelled {
                if worker.process.isRunning { worker.process.terminate() }
                throw CancellationError()
            }
            ticket.active = worker.process
        }
        defer { ticket.lock.withLock { ticket.active = nil } }
        let response = try OCRPacket.receive(from: worker.output)
        let text = try SourceText(packet: response)
        if let key, !text.text.isEmpty {
            if recent.count == 8 { recent.removeFirst() }
            recent.append((key, text, ProcessInfo.processInfo.systemUptime))
        }
        return text
    }
}
