import SwiftUI

/// Pulsante di risposta per test ed esercizi.
struct OptionButton: View {
    enum Look { case idle, selected, correct, wrong, dimmed }

    let text: String
    let state: Look
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(text)
                    .font(.system(size: 17, weight: state == .idle || state == .dimmed ? .medium : .semibold))
                    .multilineTextAlignment(.leading)
                Spacer()
                switch state {
                case .correct:
                    Image(systemName: "checkmark").fontWeight(.bold)
                case .wrong:
                    Image(systemName: "xmark").fontWeight(.bold)
                default:
                    EmptyView()
                }
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(border, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private var foreground: Color {
        switch state {
        case .idle: .etInk
        case .selected: .etNavy
        case .correct: .etGreenDark
        case .wrong: .etRedDark
        case .dimmed: .etMuted
        }
    }

    private var background: Color {
        switch state {
        case .idle, .dimmed: .white
        case .selected: .etNavyTint
        case .correct: .etGreenTint
        case .wrong: .etRedTint
        }
    }

    private var border: Color {
        switch state {
        case .idle, .dimmed: .etLine
        case .selected: .etNavy
        case .correct: .etGreen
        case .wrong: .etRed
        }
    }
}

/// Barra in alto con pulsante di chiusura, avanzamento e contatore.
struct SessionHeader: View {
    let progress: Double
    let counter: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.white, in: Circle())
            }
            .foregroundStyle(Color.etInk)
            .accessibilityLabel("Chiudi")
            ProgressView(value: progress)
                .tint(.etNavy)
            Text(counter)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.etMuted)
        }
    }
}

/// Dispone le parole su più righe (per le frasi dello shadowing).
struct FlowLayout: Layout {
    var spacing: CGFloat = 7
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Avviso quando manca un file audio reale.
struct MissingAudioNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "speaker.slash")
            .font(.system(size: 13))
            .foregroundStyle(Color.etAmberDark)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(.etAmberTint, radius: 14)
    }
}
