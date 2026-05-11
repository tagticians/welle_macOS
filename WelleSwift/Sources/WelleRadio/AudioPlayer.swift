import Foundation
import AVFoundation

/// Plays PCM int16 samples delivered by welle.io.
///
/// The `enqueue` method is callable from any thread (welle.io worker threads).
/// AVAudioEngine handles internal queueing.
public final class AudioPlayer: @unchecked Sendable {

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let queue = DispatchQueue(label: "WelleRadio.AudioPlayer", qos: .userInteractive)

    private var currentSampleRate: Double = 0
    private var currentStereo: Bool = false
    private var running: Bool = false

    public init() {
        engine.attach(playerNode)
    }

    deinit { stop() }

    public func stop() {
        queue.sync {
            if running {
                playerNode.stop()
                engine.stop()
                running = false
            }
        }
    }

    /// Push PCM samples. Reconfigures the engine if the format changed.
    public func enqueue(samples: UnsafePointer<Int16>,
                        count: Int,
                        sampleRate: Int,
                        stereo: Bool) {
        let sr = Double(sampleRate)
        let channels = AVAudioChannelCount(stereo ? 2 : 1)
        let frameCount = stereo ? count / 2 : count
        guard frameCount > 0 else { return }

        // Copy samples out before crossing thread boundary — caller's buffer
        // is only valid for the duration of the callback.
        let bytes = count * MemoryLayout<Int16>.size
        let copy = UnsafeMutableBufferPointer<Int16>.allocate(capacity: count)
        copy.baseAddress!.update(from: samples, count: count)

        queue.async { [weak self] in
            guard let self else {
                copy.deallocate()
                return
            }
            self.ensureRunning(sampleRate: sr, stereo: stereo)
            self.schedule(samples: copy, count: count, frameCount: frameCount,
                          sampleRate: sr, channels: channels)
            _ = bytes // silence unused warning
        }
    }

    // MARK: -

    private func ensureRunning(sampleRate: Double, stereo: Bool) {
        if running && currentSampleRate == sampleRate && currentStereo == stereo {
            return
        }
        if running {
            playerNode.stop()
            engine.stop()
            running = false
        }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: sampleRate,
                                         channels: AVAudioChannelCount(stereo ? 2 : 1),
                                         interleaved: false) else {
            return
        }
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            playerNode.play()
            running = true
            currentSampleRate = sampleRate
            currentStereo = stereo
        } catch {
            // Surface this through a delegate in the future. For now, drop silently.
        }
    }

    private func schedule(samples: UnsafeMutableBufferPointer<Int16>,
                          count: Int,
                          frameCount: Int,
                          sampleRate: Double,
                          channels: AVAudioChannelCount) {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: sampleRate,
                                         channels: channels,
                                         interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(frameCount)) else {
            samples.deallocate()
            return
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        guard let channelData = buffer.floatChannelData else {
            samples.deallocate()
            return
        }

        let scale = Float(Int16.max)
        if channels == 2 {
            let left  = channelData[0]
            let right = channelData[1]
            // Interleaved int16 → planar float32
            for f in 0..<frameCount {
                left[f]  = Float(samples[2 * f])     / scale
                right[f] = Float(samples[2 * f + 1]) / scale
            }
        } else {
            let mono = channelData[0]
            for f in 0..<frameCount {
                mono[f] = Float(samples[f]) / scale
            }
        }

        samples.deallocate()
        playerNode.scheduleBuffer(buffer, completionHandler: nil)
    }
}
