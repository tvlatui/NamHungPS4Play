import Foundation
import AVFoundation

/// Low-latency PCM audio player fed by C ChiakiOpusDecoder (with built-in Opus PLC)
final class OpusAudioPlayer {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var outputFormat: AVAudioFormat?
    private let queue = DispatchQueue(label: "vn.namhung.ps4play.audio")
    private let channelLock = NSLock()
    private var configuredChannels: Int = 2
    private var pendingBuffers = 0
    private let maxPendingBuffers = 8
    private var isStarted = false

    func configure(channels: Int, sampleRate: Double) {
        let ch = max(1, min(8, channels))
        let rate = sampleRate > 0 ? sampleRate : 48000
        channelLock.lock()
        configuredChannels = ch
        channelLock.unlock()

        queue.async { [weak self] in
            self?.setupLocked(channels: ch, sampleRate: rate)
        }
    }

    private func setupLocked(channels: Int, sampleRate: Double) {
        stopLocked()

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(sampleRate)
        try? session.setPreferredIOBufferDuration(0.01)
        try? session.setActive(true)

        guard let outFmt = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: AVAudioChannelCount(channels),
            interleaved: false
        ) else {
            return
        }

        self.outputFormat = outFmt
        if playerNode.engine == nil {
            engine.attach(playerNode)
        }
        engine.disconnectNodeOutput(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: outFmt)
        engine.prepare()
        do {
            try engine.start()
            playerNode.play()
            isStarted = true
        } catch {
            isStarted = false
        }
    }

    func enqueuePCM(_ ptr: UnsafePointer<Int16>, frameCount: Int) {
        guard frameCount > 0 else { return }
        channelLock.lock()
        let ch = configuredChannels
        channelLock.unlock()

        let sampleCount = frameCount * ch
        let samples = Array(UnsafeBufferPointer(start: ptr, count: sampleCount))

        queue.async { [weak self] in
            guard let self = self, self.isStarted, let outFmt = self.outputFormat else { return }
            if self.pendingBuffers >= self.maxPendingBuffers {
                // Drop excess queued frame to prevent audio latency buildup
                return
            }

            let chCount = Int(outFmt.channelCount)
            guard chCount == ch,
                  let pcmBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: AVAudioFrameCount(frameCount)),
                  let floatData = pcmBuf.floatChannelData else {
                return
            }

            pcmBuf.frameLength = AVAudioFrameCount(frameCount)
            let scale: Float = 1.0 / 32768.0
            for c in 0..<chCount {
                let dst = floatData[c]
                for f in 0..<frameCount {
                    dst[f] = Float(samples[f * chCount + c]) * scale
                }
            }

            self.pendingBuffers += 1
            self.playerNode.scheduleBuffer(pcmBuf) { [weak self] in
                self?.queue.async {
                    guard let self = self else { return }
                    self.pendingBuffers = max(0, self.pendingBuffers - 1)
                }
            }
        }
    }

    func pauseForBackground() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isStarted = false
            if self.playerNode.engine != nil {
                self.playerNode.pause()
            }
            if self.engine.isRunning {
                self.engine.pause()
            }
            self.pendingBuffers = 0
        }
    }

    func resumeIfNeeded() {
        queue.async { [weak self] in
            guard let self = self, let outFmt = self.outputFormat else { return }
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setPreferredSampleRate(outFmt.sampleRate)
            try? session.setPreferredIOBufferDuration(0.01)
            try? session.setActive(true)

            if self.playerNode.engine == nil {
                self.engine.attach(self.playerNode)
                self.engine.connect(self.playerNode, to: self.engine.mainMixerNode, format: outFmt)
            }
            if !self.engine.isRunning {
                self.engine.prepare()
                do {
                    try self.engine.start()
                } catch {
                    self.setupLocked(channels: Int(outFmt.channelCount), sampleRate: outFmt.sampleRate)
                    return
                }
            }
            if !self.playerNode.isPlaying {
                self.playerNode.play()
            }
            self.pendingBuffers = 0
            self.isStarted = true
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func stopLocked() {
        isStarted = false
        if playerNode.engine != nil {
            playerNode.stop()
        }
        if engine.isRunning {
            engine.stop()
        }
        engine.reset()
        pendingBuffers = 0
    }
}
