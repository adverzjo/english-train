import SwiftUI

/// Shadowing del tabellone: le frasi di un video che hai già ascoltato (NASA, Commons, Archive),
/// con la voce originale presa dal video stesso.
struct DailyShadowingView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @State private var store = LessonStore.shared
    @State private var clip: ListeningClip?
    @State private var command: MediaCommand?
    @State private var slow = true
    @State private var finished = false
    @State private var loaded = false

    private var rate: Double { slow ? 0.75 : 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SessionHeader(progress: finished ? 1 : 0.3, counter: "") { dismiss() }
            if finished, let clip {
                SessionSummary(title: "Shadowing completato",
                               detail: "\(clip.shadowingLines.count) frasi ripetute da “\(clip.title)”") { dismiss() }
            } else if let clip, let url = clip.url {
                Text("Shadowing").font(.etTitle(26)).foregroundStyle(Color.etNavy)
                Text("Frasi da “\(clip.title)”, che hai già sentito: ascoltale e ripetile insieme alla voce.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
                MediaPlayerView(url: url, poster: clip.start, command: command, playlist: clip.playlist)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .aspectRatio(clip.isAudioOnly ? 4 : 16 / 9, contentMode: .fit)
                HStack {
                    Text("\(clip.sourceName) · \(clip.license)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.etMuted)
                        .lineLimit(1)
                    Spacer()
                    Button(slow ? "0.75×" : "1×") { slow.toggle() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.etNavy)
                }
                ClipShadowingView(clip: clip, rate: rate,
                                  play: { start, end in command = MediaCommand(start: start, end: end, rate: rate) },
                                  onDone: finish)
            } else if loaded {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "waveform").font(.system(size: 34)).foregroundStyle(Color.etNavy)
                    Text("Fai prima un ascolto").font(.etTitle(20))
                    Text("Lo shadowing usa le frasi dei video che hai già sentito. Completa l’ascolto del giorno e torna qui.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.etMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                Spacer()
                ProgressView().frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task {
            guard clip == nil else { return }
            if store.practiceClip(level: profile.level) == nil { await store.refresh(level: profile.level) }
            clip = store.practiceClip(level: profile.level).map(practiceVersion)
            loaded = true
        }
    }

    /// Fino a 5 frasi corte e chiare: prima quelle scelte per lo shadowing, poi altre dello stesso video.
    private func practiceVersion(_ original: ListeningClip) -> ListeningClip {
        var clip = original
        let good = original.transcript.indices.filter {
            (4...16).contains(original.transcript[$0].text.split(separator: " ").count)
        }
        var chosen = original.shadowingLines.filter { good.contains($0) }
        for index in good where !chosen.contains(index) && chosen.count < 5 {
            chosen.append(index)
        }
        clip.shadowingLines = Array(chosen.prefix(5)).sorted()
        if clip.shadowingLines.isEmpty { clip.shadowingLines = original.shadowingLines }
        return clip
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        profile.shadowingSentences += clip?.shadowingLines.count ?? 0
        profile.complete(.shadowing)
    }
}
