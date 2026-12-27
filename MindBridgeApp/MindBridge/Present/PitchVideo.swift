import AVFoundation
import MindBridgeCore
import SwiftUI

/// The slides as an MP4 without sound, changing by themselves.
@MainActor
enum PitchVideo {
    nonisolated static let framesPerSecond = 30

    /// Replaces the file at `url` once everything is done; cancelling the
    /// task leaves it alone.
    static func write(_ renderer: PitchRenderer, theme: PitchTheme = .stored, transition: PitchTransition = .stored,
                      height: Int, secondsPerSlide: Int, to url: URL, progress: (Double) -> Void) async throws {
        let size = CGSize(width: CGFloat(height) * PitchDeck.canvas.width / PitchDeck.canvas.height, height: CGFloat(height))
        let draft = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: draft) }
        let encoder = try VideoEncoder(url: draft, size: size)
        let slides = renderer.deck.slides
        var last: CGImage?
        do {
            for (index, slide) in slides.enumerated() {
                try Task.checkCancellation()
                let image = try picture(of: slide, renderer, theme, size)
                try await encoder.add(image, after: last, transition: transition,
                                      frames: secondsPerSlide * framesPerSecond)
                last = image
                progress(Double(index + 1) / Double(slides.count))
            }
            try await encoder.finish()
        } catch {
            await encoder.cancel()
            throw error
        }
        try Task.checkCancellation()
        try Data(contentsOf: draft, options: .mappedIfSafe).write(to: url, options: .atomic)
    }

    private static func picture(of slide: PitchSlide, _ renderer: PitchRenderer, _ theme: PitchTheme,
                                _ size: CGSize) throws -> CGImage {
        guard let context = VideoEncoder.context(size: size) else { throw VideoEncoder.Failure() }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        renderer.draw(slide, theme: theme, in: context, size: size)
        guard let image = context.makeImage() else { throw VideoEncoder.Failure() }
        return image
    }
}

/// Off the main thread, so that the window stays responsive.
private actor VideoEncoder {
    struct Failure: LocalizedError { var errorDescription: String? { "無法製作影片。" } }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private var frame = 0

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func context(size: CGSize, data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext? {
        CGContext(data: data, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    init(url: URL, size: CGSize) throws {
        self.size = size
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure() }
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ slide: CGImage, after last: CGImage?, transition: PitchTransition, frames: Int) async throws {
        let moving = last == nil ? 0 : min(Int(transition.duration * Double(PitchVideo.framesPerSecond)), frames)
        for step in 0..<moving {
            let progress = UnitCurve.easeInOut.value(at: Double(step + 1) / Double(moving + 1))
            try await append(buffer { context in
                if let last { draw(last, isEntering: false, transition, progress, in: context) }
                draw(slide, isEntering: true, transition, progress, in: context)
            })
        }
        let still = try buffer { $0.draw(slide, in: CGRect(origin: .zero, size: size)) }
        for _ in moving..<frames { try await append(still) }
    }

    func finish() async throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: time(frame))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure() }
    }

    func cancel() { if writer.status == .writing { writer.cancelWriting() } }

    private func time(_ frame: Int) -> CMTime {
        CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(PitchVideo.framesPerSecond))
    }

    private func draw(_ slide: CGImage, isEntering: Bool, _ transition: PitchTransition, _ progress: Double, in context: CGContext) {
        let place = transition.placement(isEntering: isEntering, progress: progress, width: size.width)
        let width = size.width * place.scale, height = size.height * place.scale
        context.setAlpha(place.opacity)
        context.draw(slide, in: CGRect(x: (size.width - width) / 2 + place.offset, y: (size.height - height) / 2,
                                       width: width, height: height))
    }

    private func buffer(_ draw: (CGContext) -> Void) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess,
              let made, CVPixelBufferLockBaseAddress(made, []) == kCVReturnSuccess else { throw writer.error ?? Failure() }
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let context = Self.context(size: size, data: CVPixelBufferGetBaseAddress(made),
                                         bytesPerRow: CVPixelBufferGetBytesPerRow(made)) else { throw Failure() }
        draw(context)
        // Without it the pixels are taken for 709 and come out pale.
        CVBufferSetAttachment(made, kCVImageBufferCGColorSpaceKey, Self.colorSpace, .shouldPropagate)
        return made
    }

    private func append(_ buffer: CVPixelBuffer) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? Failure() }
            try await Task.sleep(for: .milliseconds(2))
        }
        try Task.checkCancellation()
        guard adaptor.append(buffer, withPresentationTime: time(frame)) else { throw writer.error ?? Failure() }
        frame += 1
    }
}
