import AVFoundation
import CoreImage
import Foundation
import ImageIO

@main enum Audit {
    static func main() throws {
        let src = URL(fileURLWithPath: CommandLine.arguments[1])
        let a = AVURLAsset(url: src)
        let v = a.tracks(withMediaType: .video)
        print(
            "tracks", a.tracks.count, "video", v.count, "audio", a.tracks(withMediaType: .audio).count,
            "seconds", a.duration.seconds, "metadata", a.commonMetadata.count, a.metadata.count)
        guard v.count == 1, a.tracks.count == 1, abs(a.duration.seconds - 18.0) < 0.001, let first = v.first
        else { exit(2) }
        print(
            "size", first.naturalSize, "fps", first.nominalFrameRate, "track metadata count",
            first.metadata.count)
        guard
            a.commonMetadata.isEmpty && a.metadata.isEmpty && first.metadata.isEmpty
                && abs(first.nominalFrameRate - 30) < 0.001
        else { exit(7) }
        let reader = try AVAssetReader(asset: a)
        let out = AVAssetReaderTrackOutput(
            track: first,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(out)
        guard reader.startReading() else { exit(3) }
        let samples = [
            0, 26, 43, 58, 131, 137, 161, 178, 192, 262, 269, 290, 305, 322, 354, 362, 373, 424, 437, 451,
            539,
        ]
        let ci = CIContext()
        let cg = CGContext(
            data: nil, width: 1260, height: 7 * 256, bitsPerComponent: 8, bytesPerRow: 1260 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.interpolationQuality = .high
        var i = 0
        while reader.status == .reading {
            autoreleasepool {
                guard let sb = out.copyNextSampleBuffer() else { return }
                guard let pixel = CMSampleBufferGetImageBuffer(sb), CVPixelBufferGetWidth(pixel) == 1680,
                    CVPixelBufferGetHeight(pixel) == 1024
                else { exit(4) }
                let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                guard abs(pts - Double(i) / 30.0) < 0.0001 else {
                    print("pts mismatch", i, pts)
                    exit(5)
                }
                if let j = samples.firstIndex(of: i) {
                    let im = CIImage(cvPixelBuffer: pixel)
                    let pic = ci.createCGImage(im, from: im.extent)!
                    cg.draw(pic, in: CGRect(x: (j % 3) * 420, y: (6 - j / 3) * 256, width: 420, height: 256))
                }
                i += 1
            }
        }
        guard reader.status == .completed && i == 540 else {
            print("playback error", i)
            exit(6)
        }
        let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
        print("decoded frames", i, "timeline OK", "preview", samples.count)
    }
}
