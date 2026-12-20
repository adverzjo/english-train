import SwiftUI

/// Riquadro con icona, titolo e dettaglio: usato in Coincidenze.
struct HubCard: View {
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
