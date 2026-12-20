import SwiftUI
import SwiftData

/// Una riga di testo da ascoltare: una frase di Tatoeba (con il suo audio) o un pezzo di trascrizione del video.
struct ClozeLine: Identifiable {
    let id = UUID()
    let text: String
    let audioURL: URL?
    /// Secondo del video in cui inizia la riga (solo per i video).
    let start: Double?
    let credit: String?
    /// Fine della riga nel video (solo per i video).
    var end: Double? = nil
}

/// Una parola della trascrizione: può essere un buco da riempire.
struct ClozeToken: Identifiable {
    let id = UUID()
    let lead: String
    let core: String
    let trail: String
    let isBlank: Bool
}

enum ClozeBuilder {
    private static let stopwords: Set<String> = [
        "the", "and", "that", "this", "with", "from", "have", "has", "had", "were", "was", "are", "is", "you", "your",
        "they", "them", "their", "there", "what", "when", "will", "would", "could", "should", "about", "into", "than",
        "then", "been", "very", "just", "some", "does", "did", "for", "but", "not", "can", "our", "his", "her", "she"
    ]

    /// Divide ogni riga in parole e sceglie quali nascondere: prima le parole che stai studiando, poi le più lunghe.
    static func tokens(for line: String, level: CEFRLevel, studying: Set<String>) -> [ClozeToken] {
        let parts = line.split(separator: " ").map(String.init)
        let split = parts.map { part -> (String, String, String) in
            let chars = Array(part)
            var start = 0, end = chars.count
            while start < end, !(chars[start].isLetter || chars[start].isNumber) { start += 1 }
            while end > start, !(chars[end - 1].isLetter || chars[end - 1].isNumber) { end -= 1 }
            return (String(chars[..<start]), String(chars[start..<end]), String(chars[end...]))
        }
        let blanksWanted = level <= .a2 ? 1 : (parts.count > 10 ? 3 : 2)
        let candidates = split.indices.filter { i in
            let word = split[i].1.lowercased()
            return word.count >= 4 && !stopwords.contains(word) && word.allSatisfy { $0.isLetter || $0 == "'" }
        }
        let ranked = candidates.sorted { a, b in
            let sa = studying.contains(split[a].1.lowercased()), sb = studying.contains(split[b].1.lowercased())
            if sa != sb { return sa }
            return split[a].1.count > split[b].1.count
        }
        let chosen = Set(ranked.prefix(blanksWanted))
        return split.indices.map { i in
            ClozeToken(lead: split[i].0, core: split[i].1, trail: split[i].2, isBlank: chosen.contains(i))
        }
    }

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .filter { $0.isLetter || $0.isNumber || $0 == "'" }
    }
}

/// "Completa il testo": ascolti, scrivi le parole mancanti e alla fine si correggono tutte insieme.
struct ClozeView: View {
    enum Source {
        case tatoeba
        case clip(ListeningClip)
    }

    @Bindable var profile: UserProfile
    let source: Source
    var onClose: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Query private var words: [Word]
    @State private var lines: [ClozeLine] = []
    @State private var tokens: [[ClozeToken]] = []
    @State private var answers: [UUID: String] = [:]
    @State private var checked = false
    @State private var loading = true
    @State private var player = AudioPlayer()
    @State private var command: MediaCommand?
    @FocusState private var focused: UUID?

    private var blanks: [ClozeToken] { tokens.flatMap { $0 }.filter(\.isBlank) }
    private var correctCount: Int {
        blanks.filter { ClozeBuilder.normalize(answers[$0.id] ?? "") == ClozeBuilder.normalize($0.core) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SessionHeader(progress: checked ? 1 : Double(answers.values.filter { !$0.isEmpty }.count) / Double(max(blanks.count, 1)),
                          counter: "\(blanks.count) parole") { close() }

            if case .clip(let clip) = source, let url = clip.url {
                MediaPlayerView(url: url, poster: clip.start, command: command, playlist: clip.playlist)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .aspectRatio(clip.isAudioOnly ? 4 : 16 / 9, contentMode: .fit)
            }

            Chip(text: "COMPLETA IL TESTO")
            Text(checked ? "Correzione: \(correctCount) su \(blanks.count)" : "Ascolta e scrivi le parole che mancano.")
                .font(.etTitle(20))
                .foregroundStyle(Color.etInk)

            if loading {
                Spacer()
                ProgressView("Preparo il testo…").frame(maxWidth: .infinity)
                Spacer()
            } else if lines.isEmpty {
                Spacer()
                Text("Non ho trovato un testo da completare. Controlla la connessione e riprova.")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.etMuted)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            lineRow(line, tokens: tokens.indices.contains(index) ? tokens[index] : [])
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)

                if checked {
                    Button("Fine") { close() }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Correggi") { check() }
                        .buttonStyle(PrimaryButtonStyle(background: .etNavy))
                }
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task { await load() }
    }

    private func lineRow(_ line: ClozeLine, tokens: [ClozeToken]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                play(line)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.etNavy, in: Circle())
            }
            .accessibilityLabel("Ascolta la frase")
            .disabled(line.audioURL == nil && line.start == nil)

            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 5, lineSpacing: 8) {
                    ForEach(tokens) { token in
                        tokenView(token)
                    }
                }
                .font(.system(size: 18))
                .foregroundStyle(Color.etInk)
                if let credit = line.credit {
                    Text(credit).font(.system(size: 11)).foregroundStyle(Color.etMuted)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func tokenView(_ token: ClozeToken) -> some View {
        if token.isBlank {
            HStack(spacing: 0) {
                Text(token.lead)
                if checked {
                    let right = ClozeBuilder.normalize(answers[token.id] ?? "") == ClozeBuilder.normalize(token.core)
                    if right {
                        Text(token.core)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.etGreenDark)
                            .padding(.horizontal, 4)
                            .background(Color.etGreenTint, in: RoundedRectangle(cornerRadius: 6))
                    } else {
                        HStack(spacing: 4) {
                            let typed = answers[token.id] ?? ""
                            if !typed.isEmpty {
                                Text(typed).strikethrough().foregroundStyle(Color.etRedDark)
                            }
                            Text(token.core).fontWeight(.semibold).foregroundStyle(Color.etGreenDark)
                        }
                        .padding(.horizontal, 4)
                        .background(Color.etRedTint, in: RoundedRectangle(cornerRadius: 6))
                    }
                } else {
                    TextField("", text: binding(for: token))
                        .focused($focused, equals: token.id)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.center)
                        .frame(width: max(64, CGFloat(token.core.count) * 11 + 16), height: 30)
                        .background(Color.etNavyTint, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.etNavy.opacity(0.4), lineWidth: 1))
                        .accessibilityLabel("Parola mancante")
                }
                Text(token.trail)
            }
        } else {
            Text(token.lead + token.core + token.trail)
        }
    }

    private func binding(for token: ClozeToken) -> Binding<String> {
        Binding(get: { answers[token.id] ?? "" }, set: { answers[token.id] = $0 })
    }

    private func play(_ line: ClozeLine) {
        if let url = line.audioURL {
            player.play(url: url, rate: 0.9)
        } else if let start = line.start {
            command = MediaCommand(start: start, end: line.end ?? start + 8)
        }
    }

    private func load() async {
        guard lines.isEmpty else { return }
        let studying = Set(words.filter { $0.introducedAt != nil && !$0.isKnown }.map { $0.term.lowercased() })
        switch source {
        case .tatoeba:
            let sentences = await TatoebaService.sentences(level: profile.level, studying: Array(studying), count: 5)
            lines = sentences.map { ClozeLine(text: $0.text, audioURL: $0.audioURL, start: nil, credit: $0.credit) }
        case .clip(let clip):
            lines = clip.clozeLines.compactMap { index in
                guard clip.transcript.indices.contains(index) else { return nil }
                let line = clip.transcript[index]
                return ClozeLine(text: line.text, audioURL: nil, start: line.start, credit: nil, end: line.end)
            }
        }
        tokens = lines.map { ClozeBuilder.tokens(for: $0.text, level: profile.level, studying: studying) }
        loading = false
    }

    private func check() {
        focused = nil
        checked = true
        // Dentro l'ascolto del giorno il completamento lo segna la sessione.
        if case .tatoeba = source {
            profile.listeningsDone += 1
            profile.complete(.listening)
        }
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }
}
