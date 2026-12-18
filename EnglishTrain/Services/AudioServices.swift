import AVFoundation
import Foundation
import Observation
import Speech

/// Riproduce audio di persone reali, sia online (Tatoeba, Wikimedia) sia la registrazione dell'utente.
/// Niente voci sintetiche.
@MainActor
@Observable
final class AudioPlayer {
    private var player: AVPlayer?

    @discardableResult
    func play(url: URL?, rate: Float = 1) -> Bool {
        guard let url else { return false }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            return false
        }
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.playImmediately(atRate: rate)
        return true
    }

    func stop() { player?.pause() }
}

/// Registra la voce durante lo shadowing e la trascrive con il riconoscimento vocale di iOS.
@MainActor
@Observable
final class ShadowingRecorder {
    var isRecording = false
    var isTranscribing = false
    var transcript = ""
    var permissionDenied = false

    private var recorder: AVAudioRecorder?
    private let playback = AudioPlayer()

    var recordingURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("shadowing.m4a")
    }

    var hasRecording: Bool { FileManager.default.fileExists(atPath: recordingURL.path) }

    /// Vero se è collegato un auricolare: serve per lo shadowing in contemporanea.
    var headphonesConnected: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { output in
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains(output.portType)
        }
    }

    func requestPermissions() async -> Bool {
        let mic = await AVAudioApplication.requestRecordPermission()
        let speech = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        permissionDenied = !(mic && speech)
        return mic && speech
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            transcript = ""
            recorder = try AVAudioRecorder(url: recordingURL, settings: settings)
            recorder?.record()
            isRecording = true
        } catch {
            isRecording = false
        }
    }

    func stop() async {
        recorder?.stop()
        isRecording = false
        isTranscribing = true
        transcript = await transcribe(url: recordingURL)
        isTranscribing = false
    }

    func playRecording() {
        playback.play(url: hasRecording ? recordingURL : nil)
    }

    /// Trascrizione sul dispositivo quando possibile (gratis e privata).
    private func transcribe(url: URL) async -> String {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-GB")), recognizer.isAvailable else {
            return ""
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        let flag = ResumeFlag()
        return await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    if flag.claim() { continuation.resume(returning: result.bestTranscription.formattedString) }
                } else if error != nil {
                    if flag.claim() { continuation.resume(returning: "") }
                }
            }
        }
    }
}

/// Evita di riprendere due volte la stessa continuation.
private final class ResumeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
