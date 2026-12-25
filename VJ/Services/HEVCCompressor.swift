import AVFoundation
import CoreGraphics
import Foundation
import UIKit

enum HEVCCompressorError: LocalizedError {
    case noVideoTrack
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "Recorded file has no video track."
        case .writerFailed(let msg): return "HEVC compression failed: \(msg)"
        }
    }
}

struct HEVCPresetSpec: Sendable {
    let maxDimension: CGFloat
    let fps: Int
    let videoBitrate: Int
    let audioBitrate: Int

    static func forProfile(_ name: String) -> HEVCPresetSpec {
        switch name.lowercased() {
        case "potato", "micro", "ultra", "tg-tiny", "tg-sharp":
            return HEVCPresetSpec(maxDimension: 320, fps: 15, videoBitrate: 65_000, audioBitrate: 24_000)
        case "compact":
            return HEVCPresetSpec(maxDimension: 480, fps: 15, videoBitrate: 120_000, audioBitrate: 24_000)
        case "terry", "default", "efficient":
            return HEVCPresetSpec(maxDimension: 640, fps: 15, videoBitrate: 200_000, audioBitrate: 32_000)
        case "balanced":
            return HEVCPresetSpec(maxDimension: 1280, fps: 24, videoBitrate: 500_000, audioBitrate: 48_000)
        case "hq", "screen":
            return HEVCPresetSpec(maxDimension: 1920, fps: 30, videoBitrate: 1_400_000, audioBitrate: 64_000)
        default:
            return HEVCPresetSpec(maxDimension: 640, fps: 15, videoBitrate: 200_000, audioBitrate: 32_000)
        }
    }
}

enum HEVCCompressor {
    static func compress(
        inputURL: URL,
        outputURL: URL,
        profileName: String
    ) async throws -> (width: Int, height: Int, fps: Int) {
        let spec = HEVCPresetSpec.forProfile(profileName)
        let asset = AVURLAsset(url: inputURL)

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw HEVCCompressorError.noVideoTrack
        }
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)

        let transformed = naturalSize.applying(preferredTransform)
        let srcW = abs(transformed.width)
        let srcH = abs(transformed.height)

        // Scale down preserving aspect ratio, ensuring even dimensions
        let longest = max(srcW, srcH)
        let scale = longest > spec.maxDimension ? (spec.maxDimension / longest) : 1.0
        let outW = max(16, Int((naturalSize.width * scale / 2.0).rounded()) * 2)
        let outH = max(16, Int((naturalSize.height * scale / 2.0).rounded()) * 2)

        try? FileManager.default.removeItem(at: outputURL)

        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        // Video reader output
        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ]
        )
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            throw HEVCCompressorError.writerFailed("Cannot attach video reader")
        }
        reader.add(videoReaderOutput)

        // Hardware HEVC video writer input
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: spec.videoBitrate,
                AVVideoExpectedSourceFrameRateKey: spec.fps,
                AVVideoMaxKeyFrameIntervalKey: spec.fps * 10
            ]
        ]
        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = preferredTransform
        guard writer.canAdd(videoWriterInput) else {
            throw HEVCCompressorError.writerFailed("Cannot attach HEVC video writer")
        }
        writer.add(videoWriterInput)

        // Optional audio track -> mono AAC
        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioWriterInput: AVAssetWriterInput?
        if let audioTrack = audioTracks.first {
            let aOut = AVAssetReaderTrackOutput(
                track: audioTrack,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
            )
            aOut.alwaysCopiesSampleData = false
            if reader.canAdd(aOut) {
                reader.add(aOut)
                audioReaderOutput = aOut
            }

            let aIn = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: 1,
                    AVSampleRateKey: 44_100,
                    AVEncoderBitRateKey: spec.audioBitrate
                ]
            )
            aIn.expectsMediaDataInRealTime = false
            if writer.canAdd(aIn) {
                writer.add(aIn)
                audioWriterInput = aIn
            }
        }

        guard reader.startReading(), writer.startWriting() else {
            throw HEVCCompressorError.writerFailed(writer.error?.localizedDescription ?? reader.error?.localizedDescription ?? "Start failed")
        }
        writer.startSession(atSourceTime: .zero)

        let minFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, spec.fps)))

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let group = DispatchGroup()

            group.enter()
            let vQueue = DispatchQueue(label: "com.miliaxe.vj.hevc.video")
            final class PTSBox: @unchecked Sendable { var value = CMTime.negativeInfinity }
            let lastVideoPTS = PTSBox()
            videoWriterInput.requestMediaDataWhenReady(on: vQueue) {
                while videoWriterInput.isReadyForMoreMediaData {
                    guard let sample = videoReaderOutput.copyNextSampleBuffer() else {
                        videoWriterInput.markAsFinished()
                        group.leave()
                        return
                    }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                    if !lastVideoPTS.value.isValid || lastVideoPTS.value == .negativeInfinity || (pts - lastVideoPTS.value) >= minFrameInterval {
                        if videoWriterInput.append(sample) {
                            lastVideoPTS.value = pts
                        }
                    }
                }
            }

            if let aOut = audioReaderOutput, let aIn = audioWriterInput {
                group.enter()
                let aQueue = DispatchQueue(label: "com.miliaxe.vj.hevc.audio")
                aIn.requestMediaDataWhenReady(on: aQueue) {
                    while aIn.isReadyForMoreMediaData {
                        guard let sample = aOut.copyNextSampleBuffer() else {
                            aIn.markAsFinished()
                            group.leave()
                            return
                        }
                        _ = aIn.append(sample)
                    }
                }
            }

            group.notify(queue: .global(qos: .userInitiated)) {
                writer.finishWriting {
                    continuation.resume()
                }
            }
        }

        if writer.status == .failed {
            throw HEVCCompressorError.writerFailed(writer.error?.localizedDescription ?? "Unknown error")
        }

        let displayW = Int((srcW * scale).rounded())
        let displayH = Int((srcH * scale).rounded())
        return (displayW, displayH, spec.fps)
    }

    static func generateThumbnail(for videoURL: URL) async -> Data? {
        let asset = AVURLAsset(url: videoURL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        return await withCheckedContinuation { continuation in
            gen.generateCGImageAsynchronously(for: CMTime(seconds: 0.2, preferredTimescale: 600)) { cgImage, _, _ in
                if let cgImage {
                    let ui = UIImage(cgImage: cgImage)
                    continuation.resume(returning: ui.jpegData(compressionQuality: 0.72))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
