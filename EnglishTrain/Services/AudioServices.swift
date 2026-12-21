import AVFoundation
import Foundation
import Observation
import Speech

/// L'API di Tatoeba fornisce link audio che rispondono "404" (/v1/audio/<id>/file);
/// lo stesso file si scarica da tatoeba.org/audio/download/<id>.
enum TatoebaAudio {
    static func fixed(_ link: String) -> String {
        guard link.contains("api.tatoeba.org"),
              let match = link.firstMatch(of: #/\/audios?\/(\d+)\/file/#) else { return link }
        return "https://tatoeba.org/audio/download/\(match.1)"
    }

    static func fixed(_ url: URL) -> URL {
        URL(string: fixed(url.absoluteString)) ?? url
    }

    /// Licenze che permettono anche l'uso commerciale (niente NC né ND).
    static func isCommercialOK(_ license: String?) -> Bool {
        guard let license = license?.uppercased(), !license.isEmpty else { return false }
        return !license.contains("NC") && !license.contains("ND")
    }
}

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

    private func localFile(for original: URL) async throws -> URL {
        if original.isFileURL { return original }
        let url = TatoebaAudio.fixed(original)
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
/// Registra la tua voce e la trascrive mentre parli (riconoscimento vocale di iOS).
/// Non resta mai bloccato: dopo lo stop aspetta al massimo 3 secondi il risultato finale,
/// poi usa quello che ha capito fino a quel momento.
@MainActor
@Observable
final class ShadowingRecorder {
    var isRecording = false
    var isTranscribing = false
    var transcript = ""
    var permissionDenied = false
    /// Vero se iOS non riesce a riconoscere la voce (per esempio con Dettatura disattivata).
    var recognitionUnavailable = false

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var file: AVAudioFile?
    private var gotFinal = false
    private var waiter: CheckedContinuation<Void, Never>?
    private let playback = AudioPlayer()

    var recordingURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("shadowing.m4a")
    }

    /// C'è una registrazione vera (non un file vuoto).
    var hasRecording: Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: recordingURL.path)[.size] as? Int) ?? 0
        return size > 1_000
    }

    /// Vero se l'ultima volta la tua voce non è partita.
    var playbackFailed = false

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
        // Senza microfono non si può fare niente; senza riconoscimento si registra lo stesso.
        permissionDenied = !mic
        recognitionUnavailable = !speech
        return mic
    }

    /// Da chiamare prima di far partire l'audio originale, così registrazione e ascolto convivono.
    func prepareSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try? session.setActive(true)
    }

    private func makeRecognizer() -> SFSpeechRecognizer? {
        for id in ["en-GB", "en-US", "en"] {
            if let recognizer = SFSpeechRecognizer(locale: Locale(identifier: id)), recognizer.isAvailable {
                return recognizer
            }
        }
        return nil
    }

    func start() {
        prepareSession()
        transcript = ""
        gotFinal = false
        playbackFailed = false
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }

        try? FileManager.default.removeItem(at: recordingURL)
        // AAC (come i memo vocali): si riproduce senza problemi. Il file riceve i campioni del microfono così come sono.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let audioFile = try? AVAudioFile(forWriting: recordingURL, settings: settings,
                                         commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        file = audioFile
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        if !recognitionUnavailable, let recognizer = makeRecognizer() {
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    if let text, !text.isEmpty { self.transcript = text }
                    if isFinal || failed { self.finishWaiting() }
                }
            }
        } else {
            recognitionUnavailable = true
        }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            try? audioFile?.write(from: buffer)
        }
        engine.prepare()
        do {
            try engine.start()
            isRecording = true
        } catch {
            input.removeTap(onBus: 0)
            isRecording = false
        }
    }

    func stop() async {
        guard isRecording else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        file?.close() // chiude il file subito: senza, a volte restava incompleto e non si riascoltava
        file = nil
        isRecording = false
        if task != nil {
            isTranscribing = true
            await waitForFinal(seconds: 3)
            isTranscribing = false
        }
        task?.cancel()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
    }

    private func waitForFinal(seconds: Double) async {
        if gotFinal { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiter = continuation
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                self.finishWaiting()
            }
        }
    }

    private func finishWaiting() {
        gotFinal = true
        if let waiter {
            self.waiter = nil
            waiter.resume()
        }
    }

    func playRecording() {
        guard hasRecording else {
            playbackFailed = true
            return
        }
        playbackFailed = false
        Task {
            await playback.playNow(url: recordingURL)
            playbackFailed = playback.failed
        }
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
