import SwiftUI
import SwiftData
import UIKit
import WebKit

// MARK: - Lezioni di ascolto (EnglishTrain/Content/clips.json + content/lessons/ sul repo)

/// Uno spezzone di 1–2,5 minuti da NASA o Wikimedia Commons, oppure 6–8 frasi registrate
/// su Tatoeba (solo audio, una registrazione per frase), con i suoi esercizi.
struct ListeningClip: Codable, Identifiable {
    struct Keyword: Codable, Hashable {
        let term: String
        let meaning: String
        let example: String?
    }

    struct Question: Codable {
        let prompt: String
        let translation: String
        let options: [String]
        let correctIndex: Int
        /// Il pezzo dove si sente la risposta (secondi del video).
        let start: Double
        let end: Double

        var answer: String { options[correctIndex] }
    }

    struct Line: Codable {
        let text: String
        let translation: String?
        let start: Double
        let end: Double
        /// Solo per le lezioni Tatoeba: la registrazione di questa frase. I tempi sono allora 0, 1, 2…
        let audio: String?
    }

    let id: String
    let source: String
    let title: String
    let credit: String
    let license: String
    let pageURL: String?
    let mediaURL: String
    let start: Double
    let end: Double
    let level: String
    let theme: String
    let accent: String?
    let wpm: Int?
    let keywords: [Keyword]
    let gist: Question
    let questions: [Question]
    let transcript: [Line]
    let clozeLines: [Int]
    var shadowingLines: [Int]

    var cefr: CEFRLevel { CEFRLevel.allCases.first { $0.code == level } ?? .b1 }
    var url: URL? { URL(string: TatoebaAudio.fixed(mediaURL)) }
    var sourceName: String {
        switch source {
        case "nasa": "NASA"
        case "tatoeba": "Tatoeba"
        case "oxford": "University of Oxford"
        case "archive": "Internet Archive"
        default: "Wikimedia Commons"
        }
    }
    /// Le registrazioni frase per frase (vuoto per i video).
    var playlist: [String] { transcript.compactMap(\.audio).map(TatoebaAudio.fixed) }
    /// Frasi registrate una per una (Tatoeba), invece di un unico file.
    var isPlaylist: Bool { !playlist.isEmpty }
    /// Senza immagini: frasi Tatoeba o podcast (Oxford).
    var isAudioOnly: Bool { isPlaylist || mediaURL.lowercased().hasSuffix(".mp3") || mediaURL.lowercased().hasSuffix(".m4a") }
}

// MARK: - Player video (HTML5 in una WKWebView: legge MP4 e WebM)

struct MediaCommand: Equatable {
    let id = UUID()
    let start: Double
    let end: Double
    var rate: Double = 1
}

struct MediaPlayerView: UIViewRepresentable {
    let url: URL
    let poster: Double
    let command: MediaCommand?
    /// Se c'è, si suona una registrazione per frase: start/end sono numeri di frase.
    var playlist: [String] = []

    final class Coordinator {
        var last: MediaCommand?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard let command, command != context.coordinator.last else { return }
        context.coordinator.last = command
        webView.evaluateJavaScript("playSegment(\(command.start), \(command.end), \(command.rate));")
    }

    private var html: String {
        let source = (try? String(data: JSONEncoder().encode(url.absoluteString), encoding: .utf8)) ?? "\"\""
        let list = (try? String(data: JSONEncoder().encode(playlist), encoding: .utf8)) ?? "[]"
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;background:#000;height:100%}video{width:100%;height:100%;object-fit:contain;background:#000}
        .audio body,.audio{background:#012169}.audio video{opacity:0}
        #badge{display:none;position:absolute;inset:0;align-items:center;justify-content:center;color:#F7F6F2;font:600 15px -apple-system;letter-spacing:.5px}
        .audio #badge{display:flex}</style>
        </head><body>
        <video id="v" playsinline webkit-playsinline preload="metadata" controls></video>
        <div id="badge">🎧 Solo audio</div>
        <script>
        var v = document.getElementById('v');
        var stopAt = null;
        var list = \(list);
        var queue = [];
        v.src = \(source);
        if (list.length) { document.documentElement.className = 'audio'; v.controls = false; }
        else if (/\\.(mp3|m4a)(\\?|$)/i.test(v.src)) { document.documentElement.className = 'audio'; }
        v.addEventListener('ended', function () {
          if (queue.length) { v.src = queue.shift(); v.play(); }
        });
        v.addEventListener('loadedmetadata', function () {
          if (list.length) { v.playbackRate = v.defaultPlaybackRate; return; }
          if (v.currentTime < \(poster)) { v.currentTime = \(poster); }
        });
        v.addEventListener('timeupdate', function () {
          if (stopAt !== null && v.currentTime >= stopAt) { v.pause(); stopAt = null; }
        });
        function playSegment(start, end, rate) {
          if (list.length) {
            var from = Math.max(0, Math.floor(start));
            var to = Math.min(list.length, Math.max(from + 1, Math.ceil(end)));
            stopAt = null;
            queue = list.slice(from + 1, to);
            v.src = list[from];
            v.playbackRate = rate;
            v.defaultPlaybackRate = rate;
            v.play();
            return;
          }
          v.playbackRate = rate;
          v.currentTime = start;
          stopAt = end;
          v.play();
        }
        </script></body></html>
        """
    }
}

// MARK: - L'ascolto del giorno, in 6 fasi

struct ListeningSessionView: View {
    enum Phase: Int, CaseIterable {
        case prepare, gist, details, cloze, shadowing, transcript, done

        var title: String {
            switch self {
            case .prepare: "Prepararsi"
            case .gist: "Primo ascolto"
            case .details: "Secondo ascolto"
            case .cloze: "Completa il testo"
            case .shadowing: "Shadowing"
            case .transcript: "Testo completo"
            case .done: "Fatto"
            }
        }
    }

    @Bindable var profile: UserProfile
    /// nil = la lezione del giorno; altrimenti una lezione extra o da ripassare.
    var clipID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var words: [Word]
    @State private var store = LessonStore.shared

    @State private var clip: ListeningClip?
    @State private var phase: Phase = .prepare
    @State private var command: MediaCommand?
    @State private var slow = false
    @State private var questionIndex = 0
    @State private var selected: String?
    @State private var confirmed = false
    @State private var correct = 0
    @State private var gistMissed = false
    @State private var savedTerms: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SessionHeader(progress: Double(phase.rawValue) / Double(Phase.allCases.count - 1),
                          counter: phase == .done ? "" : "\(phase.rawValue + 1)/6") { dismiss() }

            if let clip, let url = clip.url {
                if phase != .cloze {
                    MediaPlayerView(url: url, poster: clip.start, command: command, playlist: clip.playlist)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .aspectRatio(clip.isAudioOnly ? 4 : 16 / 9, contentMode: .fit)
                    HStack(spacing: 6) {
                        Chip(text: clip.level, background: .etInk, foreground: .white)
                        Chip(text: clip.sourceName)
                        if let accent = clip.accent { Chip(text: "Accento \(accent)", background: .white, foreground: .etMuted) }
                        Spacer()
                        Button(slow ? "0.75×" : "1×") { slow.toggle() }
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 52, height: 32)
                            .overlay(Capsule().stroke(Color.etInk, lineWidth: 1.5))
                            .foregroundStyle(Color.etInk)
                            .accessibilityLabel("Velocità")
                    }
                }
                Text(phase.title.uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Color.etNavy)
                content(clip)
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.etMuted)
                    if store.isRefreshing {
                        ProgressView()
                    }
                    Text(store.isRefreshing ? "Scarico le lezioni nuove…" : "Gli ascolti del tuo livello sono in preparazione.")
                        .font(.etTitle(18))
                    Text("Ogni notte ne arrivano di nuovi. Nel frattempo puoi allenarti con “Completa il testo” e lo shadowing.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.etMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .onChange(of: phase) { _, newPhase in
            if newPhase.rawValue >= Phase.cloze.rawValue { markCompleted() }
        }
        .task {
            guard clip == nil else { return }
            clip = pick()
            if clip == nil {
                await store.refresh(level: profile.level)
                clip = pick()
            }
        }
    }

    private var rate: Double { slow ? 0.75 : 1 }

    private func pick() -> ListeningClip? {
        if let clipID { return store.clip(id: clipID) }
        return store.today(level: profile.level)
    }

    private func play(_ start: Double, _ end: Double) {
        command = MediaCommand(start: start, end: end, rate: rate)
    }

    @ViewBuilder
    private func content(_ clip: ListeningClip) -> some View {
        switch phase {
        case .prepare: prepare(clip)
        case .gist: questionView(clip.gist, clip: clip, isGist: true)
        case .details:
            if clip.questions.indices.contains(questionIndex) {
                questionView(clip.questions[questionIndex], clip: clip, isGist: false)
            }
        case .cloze:
            ClozeView(profile: profile, source: .clip(clip)) { phase = .shadowing }
                .padding(-20)
        case .shadowing:
            ClipShadowingView(clip: clip, rate: rate, play: play) { phase = .transcript }
        case .transcript: transcript(clip)
        case .done: summary(clip)
        }
    }

    // Fase 1
    private func prepare(_ clip: ListeningClip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(clip.isAudioOnly ? "Queste parole le sentirai nelle frasi. Salvale nel ripasso se sono nuove."
                                  : "Queste parole le sentirai nel video. Salvale nel ripasso se sono nuove.")
                .font(.system(size: 14))
                .foregroundStyle(Color.etMuted)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(clip.keywords, id: \.self) { keyword in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(keyword.term).font(.etTitle(18)).foregroundStyle(Color.etNavy)
                                Text(keyword.meaning).font(.system(size: 14)).foregroundStyle(Color.etInk)
                                if let example = keyword.example {
                                    Text("“\(example)”").font(.system(size: 13).italic()).foregroundStyle(Color.etMuted)
                                }
                            }
                            Spacer()
                            Button {
                                save(keyword, clip: clip)
                            } label: {
                                Image(systemName: savedTerms.contains(keyword.term) ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.system(size: 24))
                                    .foregroundStyle(savedTerms.contains(keyword.term) ? Color.etGreen : Color.etNavy)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Salva nel ripasso")
                        }
                        .padding(14)
                        .card()
                    }
                }
            }
            Button("Inizia l’ascolto") {
                phase = .gist
                play(clip.start, clip.end)
            }
            .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
    }

    // Fasi 2 e 3
    private func questionView(_ question: ListeningClip.Question, clip: ListeningClip, isGist: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question.prompt).font(.etTitle(21)).foregroundStyle(Color.etInk)
            Text(question.translation).font(.system(size: 14)).foregroundStyle(Color.etMuted)
            VStack(spacing: 8) {
                ForEach(question.options, id: \.self) { option in
                    OptionButton(text: option, state: look(option, question)) {
                        if !confirmed { selected = option }
                    }
                }
            }
            if isGist && confirmed && selected != question.answer {
                Label("Nessun problema: riascoltalo più lento, con calma.", systemImage: "tortoise")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etAmberDark)
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button {
                    if isGist {
                        if gistMissed { slow = true }
                        play(clip.start, clip.end)
                    } else {
                        play(question.start, question.end)
                    }
                } label: {
                    Label(isGist ? "Riascolta tutto" : "Riascolta il pezzo", systemImage: "gobackward")
                }
                .buttonStyle(OutlineButtonStyle())
                Button(confirmed ? "Avanti" : "Conferma") { confirmOrNext(question, clip: clip, isGist: isGist) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(selected == nil)
            }
        }
    }

    private func look(_ option: String, _ question: ListeningClip.Question) -> OptionButton.Look {
        if confirmed {
            if option == question.answer { return .correct }
            if option == selected { return .wrong }
            return .dimmed
        }
        return option == selected ? .selected : .idle
    }

    private func confirmOrNext(_ question: ListeningClip.Question, clip: ListeningClip, isGist: Bool) {
        if !confirmed {
            confirmed = true
            if selected == question.answer { correct += 1 } else if isGist { gistMissed = true }
            return
        }
        confirmed = false
        selected = nil
        if isGist {
            phase = clip.questions.isEmpty ? .cloze : .details
            questionIndex = 0
        } else if questionIndex + 1 < clip.questions.count {
            questionIndex += 1
        } else {
            phase = clip.clozeLines.isEmpty ? .shadowing : .cloze
        }
    }

    // Fase 6
    private func transcript(_ clip: ListeningClip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tocca una frase per riascoltarla.")
                .font(.system(size: 14))
                .foregroundStyle(Color.etMuted)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(clip.transcript.enumerated()), id: \.offset) { _, line in
                        Button {
                            play(line.start, line.end)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(line.text).font(.system(size: 16)).foregroundStyle(Color.etInk)
                                if let translation = line.translation {
                                    Text(translation).font(.system(size: 13)).foregroundStyle(Color.etMuted)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }
                        .buttonStyle(.plain)
                    }
                    Text("\(clip.title) · \(clip.credit) · \(clip.license)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.etMuted)
                }
            }
            Button("Finisci") { finish() }
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
    }

    private func summary(_ clip: ListeningClip) -> some View {
        SessionSummary(title: "Ascolto completato",
                       detail: "\(correct) risposte giuste su \(clip.questions.count + 1)") { dismiss() }
    }

    private func finish() {
        markCompleted()
        phase = .done
    }

    /// L'ascolto conta come fatto appena finiscono le domande, anche con qualche errore
    /// e anche se poi chiudi prima della trascrizione.
    private func markCompleted() {
        guard let clip else { return }
        if !store.isDone(clip) {
            profile.listeningsDone += 1
            store.markDone(clip)
        }
        profile.complete(.listening)
    }

    /// Le parole chiave salvate entrano nel lessico e nella ripetizione dilazionata.
    private func save(_ keyword: ListeningClip.Keyword, clip: ListeningClip) {
        if let existing = words.first(where: { $0.term.lowercased() == keyword.term.lowercased() }) {
            if existing.introducedAt == nil { SpacedRepetition.apply(.again, to: existing) }
        } else {
            let word = Word(term: keyword.term, phonetic: "", partOfSpeech: "espressione", meaning: keyword.meaning,
                            example: keyword.example ?? "", exampleTranslation: "", level: clip.cefr)
            context.insert(word)
            SpacedRepetition.apply(.again, to: word)
        }
        savedTerms.insert(keyword.term)
    }
}

/// Fase 5: ripeti 2–3 frasi dello stesso spezzone.
struct ClipShadowingView: View {
    let clip: ListeningClip
    let rate: Double
    let play: (Double, Double) -> Void
    let onDone: () -> Void

    @State private var index = 0
    @State private var recorder = ShadowingRecorder()
    @State private var score: ShadowingScore?
    @State private var selfCheck = false

    private var lines: [ListeningClip.Line] {
        clip.shadowingLines.compactMap { clip.transcript.indices.contains($0) ? clip.transcript[$0] : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if lines.indices.contains(index) {
                let line = lines[index]
                Text("Frase \(index + 1) di \(lines.count): ascoltala e ripetila insieme alla voce.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
                VStack(alignment: .leading, spacing: 8) {
                    FlowLayout {
                        if let score {
                            ForEach(score.tokens) { token in
                                Text(token.text)
                                    .foregroundStyle(token.matched ? Color.etInk : Color.etRed)
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(token.matched ? Color.etGreen : Color.etRed).frame(height: 3).offset(y: 4)
                                    }
                            }
                        } else {
                            ForEach(Array(line.text.split(separator: " ").enumerated()), id: \.offset) { _, word in
                                Text(String(word))
                            }
                        }
                    }
                    .font(.etTitle(21, weight: .medium))
                    .foregroundStyle(Color.etInk)
                    if let score {
                        Text("\(Int((score.ratio * 100).rounded()))% delle parole riconosciute")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(score.ratio >= 0.8 ? Color.etGreenDark : Color.etRedDark)
                        if let tip = score.tip {
                            Text(tip).font(.system(size: 13)).foregroundStyle(Color.etAmberDark)
                        }
                    }
                }
                .padding(16)
                .card(radius: 20)

                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    Button { play(line.start, line.end) } label: {
                        Label("Ascolta", systemImage: "play.fill")
                    }
                    .buttonStyle(OutlineButtonStyle())
                    Button {
                        Task { await toggle(line) }
                    } label: {
                        Label(recorder.isRecording ? "Stop" : "Registra", systemImage: recorder.isRecording ? "stop.fill" : "mic.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(background: .etRed))
                }
                if recorder.isTranscribing {
                    ProgressView("Ascolto quello che hai detto…").font(.system(size: 13))
                }
                if selfCheck {
                    Text(recorder.recognitionUnavailable
                         ? "Il riconoscimento vocale di iPhone non è disponibile: riascoltati e confrontati con l’originale."
                         : "Non ho riconosciuto parole: riascoltati e confrontati con l’originale.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.etAmberDark)
                }

                if recorder.playbackFailed {
                    Text("Non trovo la tua registrazione: riprova a registrare la frase.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.etRed)
                }
                if score != nil || selfCheck {
                    HStack(spacing: 10) {
                        Button { recorder.playRecording() } label: {
                            Label("La tua voce", systemImage: "person.wave.2")
                        }
                        .buttonStyle(OutlineButtonStyle())
                        Button(index + 1 < lines.count ? "Frase successiva" : "Avanti") {
                            score = nil
                            selfCheck = false
                            if index + 1 < lines.count { index += 1 } else { onDone() }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                } else if !recorder.isRecording && !recorder.isTranscribing {
                    Button(index + 1 < lines.count ? "Salta questa frase" : "Salta e vai avanti") {
                        if index + 1 < lines.count { index += 1 } else { onDone() }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.etMuted)
                    .frame(maxWidth: .infinity)
                }
            } else {
                Spacer().onAppear(perform: onDone)
            }
        }
    }

    private func toggle(_ line: ListeningClip.Line) async {
        if recorder.isRecording {
            await recorder.stop()
            if recorder.transcript.isEmpty {
                score = nil
                selfCheck = true
            } else {
                score = ShadowingScore.compare(target: line.text, spoken: recorder.transcript)
            }
        } else {
            guard await recorder.requestPermissions() else { return }
            score = nil
            selfCheck = false
            recorder.prepareSession()
            play(line.start, line.end)
            recorder.start()
        }
    }
}
