import AVFoundation
import Foundation
import Observation
import Speech

/// Riproduce audio di persone reali (Tatoeba, Wikimedia) e la registrazione dell'utente.
/// I file online vengono prima scaricati: alcuni server non li inviano in un formato che iOS legge in streaming.
@MainActor
@Observable
final class AudioPlayer {
    private var player: AVAudioPlayer?
    var isLoading = false
    var failed = false

    private static var cache: [URL: URL] = [:]

    /// Restituisce false solo se manca l'indirizzo; il resto avviene in sottofondo.
    @discardableResult
    func play(url: URL?, rate: Float = 1) -> Bool {
        guard let url else { return false }
        Task { await playNow(url: url, rate: rate) }
        return true
    }

    func playNow(url: URL, rate: Float = 1) async {
        failed = false
        do {
            let local = try await localFile(for: url)
            let session = AVAudioSession.sharedInstance()
            // Durante lo shadowing la sessione è già in registrazione: non la tocchiamo.
            // Altrimenti usiamo la sola riproduzione, che suona dall'altoparlante anche con il silenzioso attivo.
            if session.category != .playAndRecord {
                try session.setCategory(.playback, mode: .spokenAudio, options: [])
            }
            try session.setActive(true)
            let newPlayer = try AVAudioPlayer(contentsOf: local)
            newPlayer.enableRate = true
            newPlayer.rate = rate
            newPlayer.prepareToPlay()
            newPlayer.play()
            player = newPlayer
        } catch {
            failed = true
        }
    }

    private func localFile(for url: URL) async throws -> URL {
        if url.isFileURL { return url }
        if let cached = Self.cache[url], FileManager.default.fileExists(atPath: cached.path) { return cached }
        isLoading = true
        defer { isLoading = false }
        let (temporary, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
        try FileManager.default.moveItem(at: temporary, to: destination)
        Self.cache[url] = destination
        return destination
    }

    func stop() { player?.stop() }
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


/// Riserva per la pronuncia di una parola quando non esiste una registrazione reale
/// o non si riesce a scaricarla: la voce inglese (britannica) di iPhone, offline e gratuita.
@MainActor
final class DeviceVoice {
    static let shared = DeviceVoice()
    private let synthesizer = AVSpeechSynthesizer()

    private lazy var voice: AVSpeechSynthesisVoice? = {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-GB" }
        return english.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }()

    func speak(_ text: String, slow: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        }
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = slow ? 0.38 : 0.46
        synthesizer.stopSpeaking(at: .immediate)
        synthesizer.speak(utterance)
    }
}
