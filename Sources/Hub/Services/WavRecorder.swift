import Foundation
import AVFoundation

@MainActor
final class WavRecorder: ObservableObject {
    @Published var isRecording: Bool = false
    @Published var elapsedSeconds: Int = 0
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var tempURL: URL?

    func startRecording() async -> Bool {
        errorMessage = nil
        let session = AVAudioSession.sharedInstance()
        let granted: Bool = await withCheckedContinuation { cont in
            session.requestRecordPermission { ok in
                cont.resume(returning: ok)
            }
        }
        guard granted else {
            errorMessage = "Vui lòng cấp quyền Micro trong Cài đặt iPhone."
            return false
        }

        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("intercom_\(UUID().uuidString).wav")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 24000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.prepareToRecord()
            rec.record()
            recorder = rec
            tempURL = url
            isRecording = true
            elapsedSeconds = 0
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.elapsedSeconds += 1
                }
            }
            return true
        } catch {
            errorMessage = "Không khởi động được Micro: \(error.localizedDescription)"
            return false
        }
    }

    func stopRecording() -> Data? {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard let url = tempURL else { return nil }
        let data = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        tempURL = nil
        return data
    }
}
