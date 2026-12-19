import SwiftUI
import UIKit
import WebKit

/// Scheda "Ascolto": porta al video del giorno e allo shadowing.
struct ListeningHubView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ascolto")
                    .font(.etTitle(30))
                    .foregroundStyle(Color.etNavy)
                    .padding(.top, 8)
                HubCard(icon: "play.rectangle.fill", tint: .etRedTint, iconColor: .etRedDark,
                        title: "Video del giorno",
                        detail: Secrets.hasListeningKeys
                            ? "Un video YouTube del tuo livello con domande e testo da completare."
                            : "Da attivare: servono le chiavi di YouTube e Gemini nei segreti del repository.",
                        done: profile.isDone(.listening)) { screen = .listening }
                HubCard(icon: "text.badge.plus", tint: .etNavyTint, iconColor: .etNavy,
                        title: "Completa il testo",
                        detail: "Ascolti frasi registrate da persone reali e scrivi le parole che mancano.",
                        done: false) { screen = .cloze }
                HubCard(icon: "waveform", tint: .etGreenTint, iconColor: .etGreenDark,
                        title: "Shadowing",
                        detail: "Ascolta una frase di una persona reale e ripetila insieme a lei.",
                        done: profile.isDone(.shadowing)) { screen = .shadowing }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Da dove arriva l’audio")
                        .font(.etTitle(17))
                    Text("Solo voci di persone reali: frasi registrate su Tatoeba, pronunce da Wikimedia Commons e video YouTube incorporati, scelti in automatico per il tuo livello.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.etMuted)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            .padding(20)
        }
        .background(Color.etCream)
    }
}

private struct HubCard: View {
    let icon: String
    let tint: Color
    let iconColor: Color
    let title: String
    let detail: String
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 52, height: 52)
                    .foregroundStyle(iconColor)
                    .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.etTitle(18)).foregroundStyle(Color.etInk)
                    Text(detail).font(.system(size: 14)).foregroundStyle(Color.etMuted)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(done ? Color.etGreen : Color.etMuted)
            }
            .padding(16)
            .card()
        }
        .buttonStyle(.plain)
    }
}

/// Video con domande; "Riascolta" torna al punto in cui c'è la risposta.
/// Il video viene cercato su YouTube e Gemini prepara le domande.
struct ListeningView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss

    @State private var item: SampleContent.ListeningItem?
    @State private var loadError: String?
    @State private var index = 0
    @State private var selected: String?
    @State private var confirmed = false
    @State private var correctCount = 0
    @State private var finished = false
    @State private var seekRequest: SeekRequest?
    @State private var shuffledOptions: [String] = []
    @State private var showCloze = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let item, showCloze {
                ClozeView(profile: profile, source: .video(item)) { dismiss() }
                    .padding(-20)
            } else if let item {
                session(item)
            } else if let loadError {
                SessionHeader(progress: 0, counter: "") { dismiss() }
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.etMuted)
                    Text(loadError)
                        .font(.system(size: 16))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.etInk)
                    Button("Riprova") { Task { await load() } }
                        .buttonStyle(OutlineButtonStyle())
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                SessionHeader(progress: 0, counter: "") { dismiss() }
                Spacer()
                ProgressView("Cerco un video del tuo livello e preparo le domande…")
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task { await load() }
    }

    @ViewBuilder
    private func session(_ item: SampleContent.ListeningItem) -> some View {
        let question = item.questions.indices.contains(index) ? item.questions[index] : nil
        SessionHeader(progress: Double(index) / Double(max(item.questions.count, 1)),
                      counter: "Domanda \(min(index + 1, item.questions.count))/\(item.questions.count)") { dismiss() }

        YouTubePlayerView(videoID: item.youtubeID, seekRequest: seekRequest)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .aspectRatio(16 / 9, contentMode: .fit)

        HStack(spacing: 6) {
            Chip(text: item.level.code, background: .etInk, foreground: .white)
            if !item.accent.isEmpty { Chip(text: "Accento \(item.accent)") }
            if !item.topic.isEmpty { Chip(text: item.topic, background: .white, foreground: .etMuted) }
        }

        if showCloze {
            EmptyView()
        } else if finished {
            SessionSummary(title: "Ascolto completato",
                           detail: "\(correctCount) risposte giuste su \(item.questions.count)") { dismiss() }
            if !item.transcript.isEmpty {
                Button("Ora completa la trascrizione") { showCloze = true }
                    .buttonStyle(OutlineButtonStyle(color: .etNavy))
                    .frame(maxWidth: .infinity)
            }
        } else if let question {
            Text(question.prompt)
                .font(.etTitle(22))
                .padding(.top, 6)
            Text(question.translation)
                .font(.system(size: 14))
                .foregroundStyle(Color.etMuted)
            VStack(spacing: 10) {
                ForEach(shuffledOptions, id: \.self) { option in
                    OptionButton(text: option, state: look(option, question)) {
                        if !confirmed { selected = option }
                    }
                }
            }
            Spacer()
            HStack(spacing: 10) {
                Button {
                    seekRequest = SeekRequest(seconds: question.timestamp)
                } label: {
                    Label("Riascolta da \(Self.format(question.timestamp))", systemImage: "gobackward")
                }
                .buttonStyle(OutlineButtonStyle())

                Button(confirmed ? "Avanti" : "Conferma") { confirmOrNext(question, item) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(selected == nil)
            }
        }
    }

    private func load() async {
        loadError = nil
        do {
            let loaded = try await ListeningProvider.todayItem(level: profile.level)
            item = loaded
            shuffledOptions = loaded.questions.first?.options.shuffled() ?? []
        } catch {
            if let contentError = error as? ContentError {
                loadError = contentError.errorDescription
            } else if error is URLError {
                loadError = "Connessione non disponibile. Riprova tra poco."
            } else {
                loadError = "Qualcosa non ha funzionato: \(error.localizedDescription)"
            }
        }
    }

    private func look(_ option: String, _ question: SampleContent.ListeningQuestion) -> OptionButton.Look {
        let right = question.options[question.correctIndex]
        if confirmed {
            if option == right { return .correct }
            if option == selected { return .wrong }
            return .dimmed
        }
        return option == selected ? .selected : .idle
    }

    private func confirmOrNext(_ question: SampleContent.ListeningQuestion, _ item: SampleContent.ListeningItem) {
        if !confirmed {
            confirmed = true
            if selected == question.options[question.correctIndex] { correctCount += 1 }
            return
        }
        confirmed = false
        selected = nil
        if index + 1 < item.questions.count {
            index += 1
            shuffledOptions = item.questions[index].options.shuffled()
        } else {
            finished = true
            profile.listeningsDone += 1
            profile.complete(.listening)
        }
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct SeekRequest: Equatable {
    let id = UUID()
    let seconds: Double
}

/// Player YouTube ufficiale (IFrame API) dentro una WKWebView.
struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    let seekRequest: SeekRequest?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        // YouTube vuole un'origine valida: usa il dominio del tuo sito quando ce l'hai.
        webView.loadHTMLString(html, baseURL: URL(string: "https://englishtrain.app"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard let seekRequest, seekRequest != context.coordinator.lastSeek else { return }
        context.coordinator.lastSeek = seekRequest
        webView.evaluateJavaScript("player.seekTo(\(seekRequest.seconds), true); player.playVideo();")
    }

    final class Coordinator {
        var lastSeek: SeekRequest?
    }

    private var html: String {
        """
        <!doctype html>
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;background:#000;height:100%}#player{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="player"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player;
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('player', {
            videoId: '\(videoID)',
            playerVars: { playsinline: 1, rel: 0, modestbranding: 1, origin: 'https://englishtrain.app' }
          });
        }
        </script></body></html>
        """
    }
}
