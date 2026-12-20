import SwiftUI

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
                        title: "Ascolto del giorno",
                        detail: "Un video NASA o Wikimedia Commons del tuo livello: domande, trascrizione da completare e shadowing.",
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
