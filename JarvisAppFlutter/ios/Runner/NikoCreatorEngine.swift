import AVFoundation
import Flutter
import UIKit

final class NikoCreatorEngine {
    private static let speech = AVSpeechSynthesizer()

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "com.niko.jarvis/creator", binaryMessenger: registrar.messenger())
        let engine = NikoCreatorEngine()
        channel.setMethodCallHandler { call, result in
            switch call.method {
            case "generateVideo":
                guard let args = call.arguments as? [String: Any],
                      let title = args["title"] as? String,
                      let script = args["script"] as? String else {
                    result(FlutterError(code: "INVALID_INPUT", message: "A title and script are required.", details: nil))
                    return
                }
                engine.render(title: title, script: script, result: result)
            case "shareVideo":
                guard let args = call.arguments as? [String: Any],
                      let path = args["path"] as? String,
                      FileManager.default.fileExists(atPath: path) else {
                    result(FlutterError(code: "VIDEO_NOT_FOUND", message: "The rendered video could not be found.", details: nil))
                    return
                }
                DispatchQueue.main.async {
                    guard let root = UIApplication.shared.connectedScenes
                        .compactMap({ $0 as? UIWindowScene })
                        .flatMap({ $0.windows })
                        .first(where: { $0.isKeyWindow })?.rootViewController else {
                        result(FlutterError(code: "SHARE_UNAVAILABLE", message: "Could not open the iPhone share sheet.", details: nil))
                        return
                    }
                    let sheet = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
                    if let popover = sheet.popoverPresentationController {
                        popover.sourceView = root.view
                        popover.sourceRect = CGRect(x: root.view.bounds.midX, y: root.view.bounds.midY, width: 0, height: 0)
                    }
                    root.present(sheet, animated: true)
                    result(nil)
                }
            case "readAloud":
                let args = call.arguments as? [String: Any]
                let text = args?["text"] as? String ?? ""
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    result(FlutterError(code: "INVALID_INPUT", message: "Text is required.", details: nil))
                    return
                }
                let utterance = AVSpeechUtterance(string: String(text.prefix(3000)))
                utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
                utterance.rate = AVSpeechUtteranceDefaultSpeechRate
                NikoCreatorEngine.speech.speak(utterance)
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func render(title: String, script: String, result: @escaping FlutterResult) {
        let cleanTitle = String(title.prefix(100))
        let cleanScript = String(script.prefix(700))
        let output = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NikoCreator-\(UUID().uuidString).mp4")
        let width = 1280
        let height = 720
        let fps: Int32 = 24
        let durationSeconds = 6
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        } catch {
            result(FlutterError(code: "WRITER_INIT", message: error.localizedDescription, details: nil))
            return
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else {
            result(FlutterError(code: "WRITER_INPUT", message: "This iPhone cannot create the requested MP4 format.", details: nil))
            return
        }
        writer.add(input)
        guard writer.startWriting() else {
            result(FlutterError(code: "WRITER_START", message: writer.error?.localizedDescription ?? "Could not start video rendering.", details: nil))
            return
        }
        writer.startSession(atSourceTime: .zero)
        let queue = DispatchQueue(label: "com.niko.jarvis.creator.render")
        input.requestMediaDataWhenReady(on: queue) {
            let totalFrames = durationSeconds * Int(fps)
            var frame = 0
            while input.isReadyForMoreMediaData && frame < totalFrames {
                autoreleasepool {
                    var pixelBuffer: CVPixelBuffer?
                    if let pool = adaptor.pixelBufferPool,
                       CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
                       let buffer = pixelBuffer {
                        CVPixelBufferLockBaseAddress(buffer, [])
                        if let base = CVPixelBufferGetBaseAddress(buffer),
                           let context = CGContext(data: base, width: width, height: height,
                                                   bitsPerComponent: 8,
                                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                                   space: CGColorSpaceCreateDeviceRGB(),
                                                   bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                            let progress = CGFloat(frame) / CGFloat(max(totalFrames - 1, 1))
                            let start = CGColor(red: 0.025, green: 0.075 + 0.08 * progress, blue: 0.13 + 0.12 * progress, alpha: 1)
                            let end = CGColor(red: 0.035, green: 0.10, blue: 0.19, alpha: 1)
                            if let gradient = CGGradient(colorsSpace: context.colorSpace, colors: [start, end] as CFArray, locations: [0, 1]) {
                                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
                            }
                            let pulse = 0.65 + 0.35 * sin(progress * .pi * 2)
                            context.setFillColor(UIColor(red: 0.20, green: 0.82, blue: 0.94, alpha: pulse).cgColor)
                            context.fillEllipse(in: CGRect(x: 930, y: 390, width: 220, height: 220))
                            let titleStyle: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 62, weight: .bold), .foregroundColor: UIColor.white]
                            let subtitleStyle: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 27, weight: .regular), .foregroundColor: UIColor(white: 0.82, alpha: 1)]
                            (cleanTitle as NSString).draw(in: CGRect(x: 100, y: 210, width: 1000, height: 150), withAttributes: titleStyle)
                            (cleanScript as NSString).draw(in: CGRect(x: 104, y: 375, width: 950, height: 170), withAttributes: subtitleStyle)
                            ("NIKO CREATOR" as NSString).draw(at: CGPoint(x: 104, y: 625), withAttributes: [.font: UIFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: UIColor(red: 0.35, green: 0.88, blue: 0.98, alpha: 1)])
                        }
                        _ = adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: fps))
                        CVPixelBufferUnlockBaseAddress(buffer, [])
                    }
                    frame += 1
                }
            }
            if frame >= totalFrames {
                input.markAsFinished()
                writer.finishWriting {
                    DispatchQueue.main.async {
                        if writer.status == .completed { result(output.path) }
                        else { result(FlutterError(code: "RENDER_FAILED", message: writer.error?.localizedDescription ?? "Video rendering failed.", details: nil)) }
                    }
                }
            }
        }
    }
}
