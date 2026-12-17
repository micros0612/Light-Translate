import Foundation
import CoreGraphics

// 每次长按只拥有一个取帧任务。右键、双指轻点和调整边框只更新下一次绘制，绝不重截。
@MainActor
final class FrozenRegion {
    let bounds: CGRect
    private var shot: Task<CGImage, Error>?
    private var result: Result<CGImage, Error>?
    private var waiting: ((Result<CGImage, Error>) -> Void)?

    init(bounds: CGRect, capture: @escaping (CGRect) async throws -> CGImage = ScreenText.snapshot) {
        self.bounds = bounds
        shot = Task(priority: .userInitiated) { [weak self] in
            do {
                try Task.checkCancellation()
                let image = try await capture(bounds)
                try Task.checkCancellation()
                self?.receive(.success(image))
                return image
            } catch {
                if !Task.isCancelled { self?.receive(.failure(error)) }
                throw error
            }
        }
    }

    func whenReady(_ paint: @escaping (Result<CGImage, Error>) -> Void) {
        guard shot != nil else { return }
        if let result { paint(result) }
        else { waiting = paint }
    }

    private func receive(_ value: Result<CGImage, Error>) {
        guard shot != nil else { return }
        result = value
        let paint = waiting
        waiting = nil
        paint?(value)
    }

    func cancel() {
        shot?.cancel()
        shot = nil
        result = nil
        waiting = nil
    }
    deinit { shot?.cancel() }

    // 快速确认时等待原请求，事件回调不等截图也不做像素拷贝。
    func take(_ rect: CGRect) -> Task<CGImage, Error> {
        let request = shot
        let screen = bounds
        shot = nil
        result = nil
        waiting = nil
        return Task.detached(priority: .userInitiated) {
            guard let request else { throw CancellationError() }
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                let image = try await request.value
                try Task.checkCancellation()
                return try Self.crop(image, bounds: screen, rect: rect)
            } onCancel: { request.cancel() }
        }
    }

    // 屏幕坐标为左上原点的逻辑点。用实际图像宽高换算，兼容负坐标和不同像素倍率。
    nonisolated static func crop(_ image: CGImage, bounds: CGRect, rect: CGRect) throws -> CGImage {
        guard !bounds.isEmpty, !rect.isEmpty, bounds.contains(rect) else {
            throw Notice(L("Select an area on the frozen display.", "请在定格的显示器内框选。"))
        }
        let sx = CGFloat(image.width) / bounds.width, sy = CGFloat(image.height) / bounds.height
        let pixels = CGRect(x: (rect.minX - bounds.minX) * sx, y: (rect.minY - bounds.minY) * sy,
                            width: rect.width * sx, height: rect.height * sy).integral
        // CGImage 的子图可能与整屏共用数据和行跨度。管道只接收重新绘制的紧凑选区。
        guard let part = image.cropping(to: pixels),
              let ctx = CGContext(data: nil, width: part.width, height: part.height,
                                  bitsPerComponent: 8, bytesPerRow: part.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Notice(L("Could not crop the frozen frame.", "无法裁剪定格画面。"))
        }
        ctx.setBlendMode(.copy)
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        guard let compact = ctx.makeImage() else {
            throw Notice(L("Could not crop the frozen frame.", "无法裁剪定格画面。"))
        }
        return compact
    }
}
