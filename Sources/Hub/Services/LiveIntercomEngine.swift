import Foundation
import AVFoundation

@MainActor
final class LiveIntercomEngine: ObservableObject {
    @Published var isLive: Bool = false
    @Published var isConnecting: Bool = false
    @Published var speakerConnected: Bool = false
    @Published var elapsedSeconds: Int = 0
    @Published var audioLevel: CGFloat = 0
    @Published var statusMessage: String = "Chạm nút Micro bên dưới để nói trực tuyến ra loa Google Home Mini."
    @Published var errorMessage: String?

    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var activeSid: String?
    private var pcmLock = NSLock()
    private var pcmBuffer = Data()
    private var flushTimer: Timer?
    private var clockTimer: Timer?
    private var api: HubAPIClient?

    func startLive(api: HubAPIClient) async {
        guard !isLive && !isConnecting else { return }
        self.api = api
        errorMessage = nil
        isConnecting = true
        speakerConnected = false
        statusMessage = "Đang kết nối loa Google Home Mini (âm lượng 100%)..."

        let session = AVAudioSession.sharedInstance()
        let granted: Bool = await withCheckedContinuation { cont in
            session.requestRecordPermission { ok in cont.resume(returning: ok) }
        }
        guard granted else {
            isConnecting = false
            errorMessage = "Vui lòng cấp quyền Micro trong Cài đặt iPhone."
            return
        }

        // Auto set speaker volume to 100%
        Task {
            let _: BasicActionResponse? = try? await api.post("/api/intercom/volume", body: ["volume": 100])
        }

        // Start live stream session on server
        do {
            let startRes: IntercomLiveStartResponse = try await api.post("/api/intercom/live-start?rate=24000")
            guard startRes.ok == true, let sid = startRes.sid, !sid.isEmpty else {
                isConnecting = false
                errorMessage = startRes.error ?? "Không khởi tạo được phiên bộ đàm."
                return
            }
            activeSid = sid
        } catch {
            isConnecting = false
            errorMessage = "Lỗi kết nối máy chủ: \(error.localizedDescription)"
            return
        }

        // Start AVAudioEngine capture -> 24kHz mono Int16 PCM
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setPreferredSampleRate(24000)
            try session.setActive(true)

            let audioEngine = AVAudioEngine()
            let inputNode = audioEngine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true),
                  let conv = AVAudioConverter(from: inputFormat, to: targetFormat) else {
                throw NSError(domain: "Intercom", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ chuyển âm thanh."])
            }
            converter = conv
            pcmLock.lock()
            pcmBuffer.removeAll(keepingCapacity: true)
            pcmLock.unlock()

            inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
                guard let self else { return }
                let ratio = targetFormat.sampleRate / inputFormat.sampleRate
                let outFrames = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
                guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else { return }
                var provided = false
                var err: NSError?
                conv.convert(to: outBuf, error: &err) { _, outStatus in
                    if provided {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    provided = true
                    outStatus.pointee = .haveData
                    return buffer
                }
                if let ch = outBuf.int16ChannelData?[0], outBuf.frameLength > 0 {
                    let count = Int(outBuf.frameLength)
                    let bytes = Data(bytes: ch, count: count * 2)
                    var sumSq: Double = 0
                    for i in stride(from: 0, to: count, by: 4) {
                        let s = Double(ch[i]) / 32768.0
                        sumSq += s * s
                    }
                    let rms = sqrt(sumSq / Double(max(1, count / 4)))
                    let level = CGFloat(min(1.0, rms * 4.5))
                    self.pcmLock.lock()
                    self.pcmBuffer.append(bytes)
                    self.pcmLock.unlock()
                    Task { @MainActor in
                        self.audioLevel = level
                    }
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            engine = audioEngine
            isConnecting = false
            isLive = true
            elapsedSeconds = 0
            statusMessage = "Đang nói trực tuyến ra loa cửa hàng..."

            flushTimer?.invalidate()
            flushTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    await self?.flushChunk()
                }
            }

            clockTimer?.invalidate()
            clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.elapsedSeconds += 1
                }
            }
        } catch {
            isConnecting = false
            errorMessage = "Lỗi Micro: \(error.localizedDescription)"
            await stopLive()
        }
    }

    private func flushChunk() async {
        guard let sid = activeSid, let api else { return }
        pcmLock.lock()
        let chunk = pcmBuffer
        pcmBuffer.removeAll(keepingCapacity: true)
        pcmLock.unlock()
        guard !chunk.isEmpty else { return }
        do {
            let res: IntercomLiveChunkResponse = try await api.postBinary(
                "/api/intercom/live-chunk?sid=\(sid)",
                data: chunk,
                contentType: "application/octet-stream"
            )
            if res.connected == true && !speakerConnected {
                speakerConnected = true
                statusMessage = "Loa đã nhận tiếng — cứ nói tự nhiên!"
            }
            if let haErr = res.haError, !haErr.isEmpty {
                errorMessage = haErr
            }
        } catch {}
    }

    func stopLive() async {
        flushTimer?.invalidate()
        flushTimer = nil
        clockTimer?.invalidate()
        clockTimer = nil

        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        converter = nil

        await flushChunk()

        let sidToStop = activeSid
        activeSid = nil
        isLive = false
        isConnecting = false
        speakerConnected = false
        audioLevel = 0
        statusMessage = "Đã ngắt kết nối. Chạm nút Micro bên dưới để nói tiếp."

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        if let sid = sidToStop, let api {
            let _: BasicActionResponse? = try? await api.post("/api/intercom/live-stop?sid=\(sid)")
        }
    }
}
