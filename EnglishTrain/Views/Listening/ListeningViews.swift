import SwiftUI

/// Scheda "Ascolto": porta al video del giorno e allo shadowing.
struct ListeningHubView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @State private var store = LessonStore.shared
    @State private var showAllDone = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ascolto")
                    .font(.etTitle(30))
                    .foregroundStyle(Color.etNavy)
                    .padding(.top, 8)
                HubCard(icon: "play.rectangle.fill", tint: .etRedTint, iconColor: .etRedDark,
                        title: "Ascolto del giorno",
                        detail: "Un video NASA o Wikimedia Commons, o frasi di voci reali, del tuo livello: domande, testo da completare e shadowing. Ogni giorno una lezione mai vista.",
                        done: profile.isDone(.listening)) { screen = .listening(nil) }
                if profile.isDone(.listening), let extra = store.extra(level: profile.level) {
                    HubCard(icon: "plus.rectangle.on.rectangle", tint: .etAmberTint, iconColor: .etAmberDark,
                            title: "Un altro ascolto",
                            detail: "\(extra.title) · \(extra.level). Ancora \(store.remainingNew(level: profile.level)) lezioni nuove del tuo livello.",
                            done: false) { screen = .listening(extra.id) }
                }
                HubCard(icon: "text.badge.plus", tint: .etNavyTint, iconColor: .etNavy,
                        title: "Completa il testo",
                        detail: "Ascolti frasi registrate da persone reali e scrivi le parole che mancano.",
                        done: false) { screen = .cloze }
                HubCard(icon: "waveform", tint: .etGreenTint, iconColor: .etGreenDark,
                        title: "Shadowing",
                        detail: "Ascolta una frase di una persona reale e ripetila insieme a lei.",
                        done: profile.isDone(.shadowing)) { screen = .shadowing }
                if !store.completed.isEmpty {
                    doneSection
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Da dove arriva l’audio")
                        .font(.etTitle(17))
                    Text("Solo voci di persone reali: video con sottotitoli da NASA e Wikimedia Commons, frasi registrate su Tatoeba e pronunce da Wikimedia Commons.")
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

    /// Le lezioni già fatte: non tornano come nuove, ma si possono ripassare.
    private var doneSection: some View {
        let done = store.completed
        let shown = showAllDone ? done : Array(done.prefix(5))
        return VStack(alignment: .leading, spacing: 8) {
            Text("Da ripassare · \(done.count) ascolti fatti")
                .font(.etTitle(17))
                .foregroundStyle(Color.etInk)
            ForEach(shown, id: \.id) { clip in
                Button { screen = .listening(clip.id) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: clip.isAudioOnly ? "headphones" : "play.rectangle")
                            .foregroundStyle(Color.etNavy)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(clip.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.etInk)
                                .lineLimit(1)
                            Text("\(clip.level) · \(clip.sourceName) · \(clip.theme)")
                                .font(.system(size: 12)).foregroundStyle(Color.etMuted)
                        }
                        Spacer()
                        Image(systemName: "arrow.counterclockwise").foregroundStyle(Color.etMuted)
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if done.count > 5 {
                Button(showAllDone ? "Mostra meno" : "Mostra tutti (\(done.count))") { showAllDone.toggle() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.etNavy)
            }
        }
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
