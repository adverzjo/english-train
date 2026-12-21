import SwiftUI
import SwiftData

/// Ascolti una frase, la ripeti, e l'app confronta le parole che ha capito.
struct ShadowingView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @Query private var words: [Word]
    @State private var loading = true

    @State private var sentences: [SampleContent.ShadowingSentence] = []
    @State private var index = 0
    @State private var recorder = ShadowingRecorder()
    @State private var player = AudioPlayer()
    @State private var practiced = 0
    @State private var score: ShadowingScore?
    /// Registrato, ma iOS non ha riconosciuto parole: ti riascolti e valuti tu.
    @State private var selfCheck = false
    @State private var slow = true
    @State private var finished = false

    private var sentence: SampleContent.ShadowingSentence? {
        sentences.indices.contains(index) ? sentences[index] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SessionHeader(progress: Double(index) / Double(max(sentences.count, 1)),
                          counter: "Frase \(min(index + 1, max(sentences.count, 1)))/\(max(sentences.count, 1))") { dismiss() }

            if loading {
                Spacer()
                ProgressView("Cerco frasi registrate da persone reali…")
                    .frame(maxWidth: .infinity)
                Spacer()
            } else if finished {
                SessionSummary(title: "Shadowing completato", detail: "\(sentences.count) frasi ripetute") { dismiss() }
            } else if let sentence {
                sentenceCard(sentence)

                if player.failed {
                    MissingAudioNote(text: "Non riesco a scaricare l’audio di questa frase. Controlla la connessione o passa alla prossima.")
                }
                if sentence.audioURL == nil {
                    MissingAudioNote(text: "Sei offline: questa frase non ha l’audio originale. Leggila ad alta voce e registrati lo stesso.")
                }
                if recorder.permissionDenied {
                    MissingAudioNote(text: "Per lo shadowing serve il microfono: attivalo in Impostazioni → English Train.")
                }
                if selfCheck {
                    MissingAudioNote(text: recorder.recognitionUnavailable
                        ? "Il riconoscimento vocale di iPhone non è disponibile (controlla Impostazioni → Generali → Tastiera → Dettatura). Riascoltati e confrontati con l’originale."
                        : "Non ho riconosciuto parole: prova a parlare più vicino al microfono, oppure riascoltati e confrontati con l’originale.")
                }

                if let tip = score?.tip {
                    Label(tip, systemImage: "lightbulb.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.etAmberDark)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(.etAmberTint, radius: 16)
                }

                Label(recorder.headphonesConnected ? "Cuffie collegate: puoi parlare insieme all’audio"
                                                   : "Usa le cuffie per parlare insieme all’audio",
                      systemImage: "headphones")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.etMuted)

                Spacer()
                controls(sentence)
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task { await load() }
    }

    private func sentenceCard(_ sentence: SampleContent.ShadowingSentence) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Chip(text: sentence.accent.isEmpty ? sentence.source : "\(sentence.source) · Accento \(sentence.accent)")
                Spacer()
                if let score {
                    Text("\(Int((score.ratio * 100).rounded()))%")
                        .font(.etTitle(20))
                        .foregroundStyle(score.ratio >= 0.8 ? Color.etGreenDark : Color.etRedDark)
                }
            }
            FlowLayout {
                if let score {
                    ForEach(score.tokens) { token in
                        Text(token.text)
                            .foregroundStyle(token.matched ? Color.etInk : Color.etRed)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(token.matched ? Color.etGreen : Color.etRed)
                                    .frame(height: 3).offset(y: 4)
                            }
                    }
                } else {
                    ForEach(Array(sentence.text.split(separator: " ").enumerated()), id: \.offset) { _, word in
                        Text(String(word))
                    }
                }
            }
            .font(.etTitle(24, weight: .medium))
            if !sentence.translation.isEmpty {
                Text(sentence.translation)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
            }
            if let credit = sentence.credit {
                Text(credit)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.etMuted)
            }
            if score != nil {
                HStack(spacing: 14) {
                    Label("Corretta", systemImage: "circle.fill").foregroundStyle(Color.etGreen)
                    Label("Da ripetere", systemImage: "circle.fill").foregroundStyle(Color.etRed)
                }
                .font(.system(size: 12))
                .labelStyle(.titleAndIcon)
            }
            if recorder.isTranscribing {
                ProgressView("Ascolto quello che hai detto…")
                    .font(.system(size: 13))
            } else if !recorder.transcript.isEmpty {
                Text("Hai detto: “\(recorder.transcript)”")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.etMuted)
            }
        }
        .padding(18)
        .card(radius: 22)
    }

    private func controls(_ sentence: SampleContent.ShadowingSentence) -> some View {
        VStack(spacing: 14) {
            HStack {
                Button(slow ? "0.75×" : "1×") { slow.toggle() }
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 76, height: 48)
                    .overlay(Capsule().stroke(Color.etInk, lineWidth: 2))
                    .foregroundStyle(Color.etInk)
                    .accessibilityLabel("Velocità")

                Spacer()

                Button {
                    Task { await toggleRecording(sentence) }
                } label: {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.white)
                        .frame(width: 84, height: 84)
                        .background(Color.etRed, in: Circle())
                        .overlay(Circle().stroke(Color.etRedTint, lineWidth: 6))
                }
                .accessibilityLabel(recorder.isRecording ? "Ferma registrazione" : "Registra")

                Spacer()

                Button {
                    player.play(url: sentence.audioURL, rate: slow ? 0.75 : 1)
                } label: {
                    ZStack {
                        if player.isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 20))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 48)
                    .background(Color.etNavy, in: Capsule())
                }
                .accessibilityLabel("Ascolta l’originale")
                .disabled(sentence.audioURL == nil)
            }
            if score != nil || selfCheck {
                HStack(spacing: 10) {
                    Button { recorder.playRecording() } label: {
                        Label("La tua voce", systemImage: "person.wave.2")
                    }
                    .buttonStyle(OutlineButtonStyle())
                    Button(index + 1 < sentences.count ? "Frase successiva" : "Fine") { next() }
                        .buttonStyle(PrimaryButtonStyle())
                }
            } else if !recorder.isRecording && !recorder.isTranscribing {
                Button(index + 1 < sentences.count ? "Salta questa frase" : "Finisci qui") { next() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.etMuted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func toggleRecording(_ sentence: SampleContent.ShadowingSentence) async {
        if recorder.isRecording {
            await recorder.stop()
            if recorder.transcript.isEmpty {
                score = nil
                selfCheck = true
            } else {
                score = ShadowingScore.compare(target: sentence.text, spoken: recorder.transcript)
            }
        } else {
            guard await recorder.requestPermissions() else { return }
            score = nil
            selfCheck = false
            recorder.prepareSession()
            player.play(url: sentence.audioURL, rate: slow ? 0.75 : 1)
            recorder.start()
        }
    }

    /// Frasi da Tatoeba, se possibile con le parole che stai studiando. Offline: frasi di riserva.
    private func load() async {
        guard sentences.isEmpty else { return }
        let studying = words.filter { $0.introducedAt != nil && !$0.isKnown }.map(\.term)
        let online = await TatoebaService.sentences(level: profile.level, studying: studying)
        if online.isEmpty {
            let near = SampleContent.shadowing.filter { abs($0.level.rawValue - profile.level.rawValue) <= 1 }
            sentences = Array((near.isEmpty ? SampleContent.shadowing : near).prefix(5))
        } else {
            sentences = online
        }
        loading = false
    }

    private func next() {
        if score != nil || selfCheck {
            profile.shadowingSentences += 1
            practiced += 1
        }
        score = nil
        selfCheck = false
        recorder.transcript = ""
        // Bastano 3 frasi ripetute perché l'attività del giorno sia fatta.
        if practiced >= 3 { profile.complete(.shadowing) }
        if index + 1 < sentences.count {
            index += 1
        } else {
            finished = true
            if practiced > 0 { profile.complete(.shadowing) }
        }
    }
}
