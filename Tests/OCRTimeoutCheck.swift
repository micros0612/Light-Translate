import Foundation
import CoreGraphics
import Darwin

// verify.sh 将测试程序和它的同名替身放在独立目录，绝不覆盖应用内的 LightOCR。
// 父进程直接调用 OCRService。测试替身只实现管道另一端，不使用屏幕、键盘或网络。
@main enum OCRTimeoutCheck {
    static let folder = Bundle.main.executableURL!.deletingLastPathComponent()
    static let modeFile = folder.appendingPathComponent("mode")
    static let readyFile = folder.appendingPathComponent("ready")

    static func check(_ ok: Bool, _ message: String) {
        guard ok else { print("FAIL", message); exit(1) }
    }

    static func stub() throws {
        alarm(12) // 测试失败时也不遗留僵住的替身。
        let mode = try String(contentsOf: modeFile, encoding: .utf8)
        if ["stalledWrite", "stalledRead", "warmHang", "ignoreEOF"].contains(mode) {
            signal(SIGTERM, SIG_IGN)
        }
        func ready() throws {
            try String(getpid()).write(to: readyFile, atomically: true, encoding: .utf8)
        }
        if CommandLine.arguments.contains("--prepare") {
            try ready()
            if mode == "warmHang" { sleep(10) }
            exit(mode == "warmOK" ? 0 : 1)
        }
        if mode == "stalledWrite" || mode == "disconnect" {
            try ready()
            usleep(mode == "disconnect" ? 120_000 : 10_000_000)
            return
        }
        while true {
            do {
                _ = try OCRPacket.receive(from: .standardInput)
                _ = try OCRPacket.receive(from: .standardInput)
            } catch OCRPacket.Failure.disconnected {
                if mode == "ignoreEOF" { sleep(10) }
                return
            }
            try ready()
            switch mode {
            case "stalledRead": sleep(10)
            case "partialHeader":
                try FileHandle.standardOutput.write(contentsOf: Data([5, 0]))
                sleep(10)
            case "partialBody":
                try FileHandle.standardOutput.write(contentsOf: Data([5, 0, 0, 0, 1, 65]))
                sleep(10)
            case "invalid":
                try OCRPacket.send(Data([7]), to: .standardOutput)
                return
            case "slowOK": usleep(250_000)
            default: break
            }
            try OCRPacket.send(SourceText("ok").packet, to: .standardOutput)
        }
    }

    static func select(_ mode: String) throws {
        try mode.write(to: modeFile, atomically: true, encoding: .utf8)
        try "".write(to: readyFile, atomically: true, encoding: .utf8)
    }

    static func readyPID() async throws -> pid_t {
        for _ in 0..<120 {
            if let pid = pid_t(try String(contentsOf: readyFile, encoding: .utf8)), pid > 0 { return pid }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        print("FAIL helper did not reach fixture")
        exit(1)
    }

    static func gone(_ pid: pid_t) async throws {
        for _ in 0..<150 {
            if kill(pid, 0) == -1 && errno == ESRCH { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        print("FAIL worker did not exit")
        exit(1)
    }

    static func recognize(_ service: OCRService, large: Bool = false) async throws -> String {
        let w = large ? 2048 : 16, h = large ? 1024 : 16
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = ctx.makeImage()!
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        return try await service.recognize(image, bounds: bounds, pointer: nil).text
    }

    static func recover(_ service: OCRService) async throws {
        try select("ok")
        check(try await recognize(service) == "ok", "next request")
    }

    static func run() async throws {
        for mode in ["warmOK", "warmFailure", "warmHang"] {
            try select(mode)
            let start = DispatchTime.now()
            let ok = OCRService.prepareRecognition(limit: .milliseconds(800))
            let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            check(ok == (mode == "warmOK"), mode)
            if mode == "warmHang" { check((700...2000).contains(ms), mode) }
            try await gone(readyPID())
            print("PASS", mode, ms, "ms")
        }

        for mode in ["stalledWrite", "stalledRead", "partialHeader", "partialBody", "disconnect", "invalid"] {
            let service = OCRService(limit: .milliseconds(800))
            try select(mode)
            let start = DispatchTime.now()
            let timeout = !["disconnect", "invalid"].contains(mode)
            do {
                _ = try await recognize(service, large: mode == "stalledWrite" || mode == "disconnect")
                check(false, mode)
            } catch let error as Notice {
                check((error.message.contains("timed out") || error.message.contains("超时")) == timeout, mode)
            }
            let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            if timeout { check((700...2000).contains(ms), mode) }
            let old = try await readyPID()
            try await recover(service)
            try await gone(old)
            print("PASS", mode, "and recovery", ms, "ms")
        }

        for mode in ["stalledWrite", "stalledRead"] {
            let service = OCRService(limit: .seconds(3))
            try select(mode)
            let operation = Task { try await recognize(service, large: mode == "stalledWrite") }
            let old = try await readyPID()
            try await Task.sleep(nanoseconds: 50_000_000)
            let start = DispatchTime.now()
            operation.cancel()
            do { _ = try await operation.value; check(false, "cancellation") } catch is CancellationError {}
            let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            check(ms < 500, "slow cancellation")
            try await recover(service)
            try await gone(old)
            print("PASS cancellation", mode, "and recovery", ms, "ms")
        }

        try select("slowOK")
        let service = OCRService(limit: .seconds(2))
        let running = Task { try await recognize(service) }
        _ = try await readyPID()
        let queued = Task { try await recognize(service) }
        try await Task.sleep(nanoseconds: 15_000_000)
        queued.cancel()
        do { _ = try await queued.value; check(false, "queue cancellation") } catch is CancellationError {}
        check(try await running.value == "ok", "unrelated task interrupted")
        print("PASS queued cancellation")

        try select("ignoreEOF")
        let idle = OCRService(limit: .seconds(2))
        check(try await recognize(idle) == "ok", "idle result")
        let old = try await readyPID()
        try await Task.sleep(nanoseconds: 6_100_000_000)
        try await gone(old)
        try await recover(idle)
        print("PASS idle shutdown and recovery")
    }

    // 分离一层启动者，让测试在主程序退出后仍能独立检查两个真实 Reader 的生命周期。
    static func parentExit() async throws {
        let markers = ["warm", "normal"].map { folder.appendingPathComponent($0) }
        if CommandLine.arguments.contains("--parent") {
            Task.detached { _ = OCRService.prepareRecognition() }
            Task { _ = try? await recognize(.shared) }
            for _ in 0..<300 {
                if markers.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { _exit(0) }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            _exit(1)
        }
        let parent = Process()
        parent.executableURL = Bundle.main.executableURL
        parent.arguments = ["--parent"]
        try parent.run()
        for _ in 0..<450 where parent.isRunning { try await Task.sleep(nanoseconds: 10_000_000) }
        check(!parent.isRunning && parent.terminationStatus == 0, "parent fixture")
        for file in markers {
            guard let pid = pid_t(try String(contentsOf: file, encoding: .utf8)), pid > 1 else { exit(1) }
            try await gone(pid)
        }
        print("PASS Reader exit")
    }

    static func main() async {
        setbuf(stdout, nil)
        do {
            if folder.lastPathComponent == "exit-fixture" { try await parentExit(); return }
            check(folder.lastPathComponent == "timeout-fixture", "use Tests/verify.sh")
            if Bundle.main.executableURL?.lastPathComponent == "LightOCR" { try stub(); return }
            try await run()
            print("PASS OCRTimeoutCheck")
        } catch { print("FAIL", type(of: error)); exit(1) }
    }
}
