import Foundation
import CoreGraphics
import CommonCrypto
import Darwin

// 识别进程只读取本应用的匿名管道。主进程负责系统权限、屏幕取样和翻译。
final class OCRService: @unchecked Sendable {
    static let shared = OCRService()
    private let queue = DispatchQueue(label: "local.qingtranslate.ocr", qos: .userInitiated)
    private var worker: Worker?
    private var idle: DispatchWorkItem?
    private let limit: DispatchTimeInterval

    init(limit: DispatchTimeInterval = .seconds(30)) {
        self.limit = limit
    }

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

    // 管道由串行队列独占。超时、取消和读写失败可能同时发生，进程只回收一次。
    private final class Worker: @unchecked Sendable {
        let process: Process
        let input, output: FileHandle
        private let lock = NSLock()
        private var stopping = false

        init(_ process: Process, input: FileHandle, output: FileHandle) {
            self.process = process
            self.input = input
            self.output = output
        }

        func stop(graceful: Bool = false) {
            lock.withLock {
                guard !stopping else { return }
                stopping = true
                DispatchQueue.global(qos: .userInitiated).async { [process] in
                    OCRService.retire(process, graceful: graceful)
                }
            }
        }
    }

    // 空闲时让子进程先从 EOF 自行退出。取消时先中断子进程，解除另一线程的阻塞读写。
    private static func retire(_ process: Process, graceful: Bool = false) {
        guard process.isRunning else { return }
        if !graceful { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(300)) {
            guard process.isRunning, process.processIdentifier > 0 else { return }
            // 子进程可能已经挂起，无法处理 SIGTERM。不要按名称或进程组结束其他实例。
            _ = Darwin.kill(process.processIdentifier, SIGKILL)
        }
    }

    // 首次安装语言资源后的预热可能耗时较长，独立于正常识别的时间预算。
    static func prepareRecognition(limit: DispatchTimeInterval = .seconds(90)) -> Bool {
        let process = makeProcess()
        process.arguments = ["--prepare"]
        process.qualityOfService = .background
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        let deadline = DispatchTime.now() + limit
        do { try process.run() } catch { return false }
        guard done.wait(timeout: deadline) == .success else {
            retire(process)
            return false
        }
        return process.terminationStatus == 0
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
        // 对端提前退出或取消写入时，让这一条管道返回 EPIPE，不改变全局信号处理。
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw OCRPacket.Failure.disconnected
        }
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        worker = Worker(process, input: input.fileHandleForWriting, output: output.fileHandleForReading)
    }

    private func releaseWhenIdle() {
        idle?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.discardWorker(graceful: true)
            self.recent.removeAll()
            self.idle = nil
        }
        idle = item
        queue.asyncAfter(deadline: .now() + 6, execute: item)
    }

    private func discardWorker(graceful: Bool = false) {
        guard let worker else { return }
        self.worker = nil
        try? worker.input.close()
        try? worker.output.close()
        worker.stop(graceful: graceful)
    }

    // 超时不能排在阻塞的管道读写后面。结果、取消和超时只有先到者能完成本次请求。
    private final class Ticket: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var active: Worker?
        private var continuation: CheckedContinuation<SourceText, Error>?
        private var timer: DispatchSourceTimer?

        func begin(_ reply: CheckedContinuation<SourceText, Error>, limit: DispatchTimeInterval) -> Bool {
            lock.withLock {
                guard !done else { return false }
                continuation = reply
                let alarm = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
                alarm.setEventHandler { [weak self] in
                    self?.end(.failure(Notice(L("Text recognition timed out. Try again.",
                                                "文字识别超时，请重试。"))))
                }
                alarm.schedule(deadline: .now() + limit)
                timer = alarm
                alarm.activate()
                return true
            }
        }

        // 写入第一个字节前就关联本次进程，取消排队中的任务不能误伤其他请求。
        func attach(_ worker: Worker) throws {
            try lock.withLock {
                if done { throw CancellationError() }
                active = worker
            }
        }

        var finished: Bool { lock.withLock { done } }

        @discardableResult
        func end(_ result: Result<SourceText, Error>) -> Bool {
            lock.lock()
            guard !done else { lock.unlock(); return false }
            done = true
            let worker = active
            let reply = continuation
            timer?.cancel()
            timer = nil
            active = nil
            continuation = nil
            lock.unlock()
            if case .failure = result, let worker { worker.stop() }
            reply?.resume(with: result)
            return true
        }
    }

    func recognize(_ image: CGImage, bounds: CGRect, pointer: CGPoint?) async throws -> SourceText {
        try Task.checkCancellation()
        let ticket = Ticket()
        let result: SourceText = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard ticket.begin(continuation, limit: limit) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                queue.async {
                    guard !ticket.finished else { return }
                    defer { self.releaseWhenIdle() }
                    do {
                        let (text, key) = try autoreleasepool {
                            try self.read(image, bounds: bounds, pointer: pointer, ticket: ticket)
                        }
                        guard ticket.end(.success(text)) else {
                            self.discardWorker()
                            return
                        }
                        if let key, !text.text.isEmpty {
                            if self.recent.count == 8 { self.recent.removeFirst() }
                            self.recent.append((key, text, ProcessInfo.processInfo.systemUptime))
                        }
                    } catch {
                        self.discardWorker()
                        ticket.end(.failure(Notice(L("Could not recognize this image. Try a different area.",
                                                     "图片识别失败，请调整选区后重试。"))))
                    }
                }
            }
        } onCancel: { ticket.end(.failure(CancellationError())) }
        try Task.checkCancellation()
        if !result.text.isEmpty { return result }
        if pointer != nil {
            throw Notice(L("No word found. Hold the trigger key and right-drag.", "指针下没有识别到单词。可以长按触发键并用右键框选。"))
        }
        throw Notice(L("No text detected. Zoom in and try again.", "框内没有识别到文字，请放大内容后重试。"))
    }

    private func read(_ image: CGImage, bounds: CGRect, pointer: CGPoint?, ticket: Ticket) throws -> (SourceText, Key?) {
        if ticket.finished { throw CancellationError() }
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
            if let hit = recent.last(where: { $0.key == id }) { return (hit.text, nil) }
            key = id
        }
        if ticket.finished { throw CancellationError() }
        try start()
        guard let worker else { throw OCRPacket.Failure.disconnected }
        try ticket.attach(worker)
        try OCRPacket.send(frame.packet(colorSpace: image.colorSpace), to: worker.input)
        try OCRPacket.send(data as Data, to: worker.input)
        let response = try OCRPacket.receive(from: worker.output)
        return (try SourceText(packet: response), key)
    }
}
