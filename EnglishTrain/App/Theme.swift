import SwiftUI

/// Colori di English Train, presi dalla Union Jack.
extension Color {
    static let etNavy = Color(red: 1 / 255, green: 33 / 255, blue: 105 / 255)
    static let etNavyDark = Color(red: 10 / 255, green: 20 / 255, blue: 64 / 255)
    static let etRed = Color(red: 200 / 255, green: 16 / 255, blue: 46 / 255)
    static let etRedDark = Color(red: 158 / 255, green: 12 / 255, blue: 36 / 255)
    static let etCream = Color(red: 247 / 255, green: 246 / 255, blue: 242 / 255)
    static let etInk = Color(red: 21 / 255, green: 23 / 255, blue: 28 / 255)
    static let etMuted = Color(red: 74 / 255, green: 78 / 255, blue: 88 / 255)
    static let etLine = Color(red: 228 / 255, green: 225 / 255, blue: 217 / 255)
    static let etGreen = Color(red: 31 / 255, green: 138 / 255, blue: 91 / 255)
    static let etGreenDark = Color(red: 20 / 255, green: 104 / 255, blue: 63 / 255)
    static let etGreenTint = Color(red: 221 / 255, green: 241 / 255, blue: 231 / 255)
    static let etNavyTint = Color(red: 230 / 255, green: 235 / 255, blue: 247 / 255)
    static let etRedTint = Color(red: 251 / 255, green: 227 / 255, blue: 231 / 255)
    static let etAmberTint = Color(red: 252 / 255, green: 231 / 255, blue: 196 / 255)
    static let etAmberDark = Color(red: 90 / 255, green: 55 / 255, blue: 0 / 255)
    static let etNavySoft = Color(red: 201 / 255, green: 210 / 255, blue: 236 / 255)
}

extension Font {
    /// Titoli: font di sistema arrotondato, in grassetto.
    static func etTitle(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Card bianca con angoli arrotondati.
struct CardBackground: ViewModifier {
    var color: Color = .white
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .background(color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func card(_ color: Color = .white, radius: CGFloat = 18) -> some View {
        modifier(CardBackground(color: color, radius: radius))
    }
}

/// Pulsante principale pieno (navy o altro colore).
struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = .etInk
    var foreground: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(foreground)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Pulsante secondario con bordo.
struct OutlineButtonStyle: ButtonStyle {
    var color: Color = .etInk
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .foregroundStyle(color)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(color, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Etichetta piccola (livello, accento, argomento).
struct Chip: View {
    let text: String
    var background: Color = .etNavyTint
    var foreground: Color = .etNavy
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
