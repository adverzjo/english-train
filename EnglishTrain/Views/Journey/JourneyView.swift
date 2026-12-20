import SwiftUI
import SwiftData

/// "Itinerario": i livelli come tappe da Dover a Edimburgo, il livello e i progressi.
struct JourneyView: View {
    @Bindable var profile: UserProfile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Da Dover a Edimburgo")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.etMuted)
                        Text("Itinerario")
                            .font(.etTitle(30))
                            .foregroundStyle(Color.etNavy)
                    }
                    Spacer()
                    Text("\(profile.streak) \(profile.streak == 1 ? "giorno" : "giorni") di fila")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .foregroundStyle(.white)
                        .background(Color.etRed, in: Capsule())
                }
                .padding(.top, 8)

                ticket
                Menu {
                    Picker("Livello", selection: Binding(get: { profile.level }, set: { newLevel in
                        profile.level = newLevel
                        profile.progressInLevel = 0
                    })) {
                        ForEach(CEFRLevel.allCases) { level in
                            Text("\(level.code) · \(level.city)").tag(level)
                        }
                    }
                } label: {
                    Label("Il livello non ti torna? Cambialo", systemImage: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.etNavy)
                }
                weekRow
                JourneyMap(level: profile.level, progress: profile.progressInLevel)
                    .frame(height: 440)
                    .card(.etNavyTint, radius: 24)
            }
            .padding(20)
        }
        .background(Color.etCream)
    }

    private var ticket: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(profile.level.next == nil ? "CAPOLINEA" : "PROSSIMA TAPPA")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
                Spacer()
                Text("\(Int(profile.progressInLevel * 100))%")
                    .font(.system(size: 13))
            }
            .foregroundStyle(Color.etNavySoft)
            let target = profile.level.next ?? profile.level
            (Text(target.city).font(.etTitle(28))
             + Text("  · livello \(target.code)").font(.system(size: 16, weight: .medium)).foregroundColor(.etNavySoft))
            ProgressView(value: profile.progressInLevel)
                .tint(.white)
            HStack {
                stat("\(profile.wordsLearned)", "parole")
                stat("\(profile.listeningsDone)", "ascolti")
                stat("\(profile.shadowingSentences)", "frasi ripetute")
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .card(.etNavy, radius: 22)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.etTitle(20))
            Text(label).font(.system(size: 12)).foregroundStyle(Color.etNavySoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var weekRow: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7 // 0 = lunedì
        let monday = calendar.date(byAdding: .day, value: -weekday, to: today) ?? today
        let letters = ["L", "M", "M", "G", "V", "S", "D"]
        return HStack {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: monday) ?? monday
                let active = profile.wasActive(on: day)
                let isToday = calendar.isDateInToday(day)
                VStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(active ? Color.etNavy : .white)
                        Circle()
                            .stroke(active ? Color.etNavy : (isToday ? Color.etRed : Color.etLine), lineWidth: 2)
                        if active {
                            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 36, height: 36)
                    Text(letters[offset]).font(.system(size: 11)).foregroundStyle(Color.etMuted)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Percorso curvo con le sei città.
struct JourneyMap: View {
    let level: CEFRLevel
    let progress: Double

    // Coordinate su una tela di 350 × 440, poi adattate alla larghezza reale.
    private let points: [CGPoint] = [
        CGPoint(x: 60, y: 405), CGPoint(x: 280, y: 335), CGPoint(x: 70, y: 260),
        CGPoint(x: 280, y: 185), CGPoint(x: 70, y: 110), CGPoint(x: 270, y: 38)
    ]

    var body: some View {
        GeometryReader { proxy in
            let sx = proxy.size.width / 350
            let sy = proxy.size.height / 440
            let scaled = points.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
            ZStack(alignment: .topLeading) {
                route(scaled, upTo: level.rawValue - 1)
                    .stroke(Color.etNavy, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                route(scaled, from: level.rawValue - 1)
                    .stroke(Color(red: 154 / 255, green: 166 / 255, blue: 196 / 255),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [2, 12]))
                ForEach(CEFRLevel.allCases) { stop in
                    station(stop, at: scaled[stop.rawValue - 1], width: proxy.size.width)
                }
            }
        }
    }

    /// Curva tra due tappe consecutive.
    private func segment(_ path: inout Path, _ a: CGPoint, _ b: CGPoint) {
        let midY = (a.y + b.y) / 2
        path.addCurve(to: b, control1: CGPoint(x: a.x, y: midY - (a.y - b.y) * 0.1),
                      control2: CGPoint(x: b.x, y: midY + (a.y - b.y) * 0.1))
    }

    private func route(_ pts: [CGPoint], upTo end: Int) -> Path {
        Path { path in
            guard end > 0 else { return }
            path.move(to: pts[0])
            for i in 1...end { segment(&path, pts[i - 1], pts[i]) }
        }
    }

    private func route(_ pts: [CGPoint], from start: Int) -> Path {
        Path { path in
            guard start < pts.count - 1 else { return }
            path.move(to: pts[start])
            for i in (start + 1)..<pts.count { segment(&path, pts[i - 1], pts[i]) }
        }
    }

    private func station(_ stop: CEFRLevel, at point: CGPoint, width: CGFloat) -> some View {
        let state: StationState = stop < level ? .done : (stop == level ? .here : .next)
        let labelOnRight = point.x < width / 2
        let subtitle: String = switch state {
        case .done: stop == .a1 ? "Partenza" : "Superata"
        case .here: "Sei qui"
        case .next: stop == .c2 ? "Arrivo" : (stop == level.next ? "Prossima tappa" : "Da raggiungere")
        }
        return HStack(spacing: 10) {
            if !labelOnRight { label(stop, subtitle, state, alignment: .trailing) }
            Text(stop.code)
                .font(.etTitle(14))
                .frame(width: 44, height: 44)
                .foregroundStyle(state == .next ? Color.etMuted : .white)
                .background(Circle().fill(state == .done ? Color.etNavy : (state == .here ? Color.etRed : .white)))
                .overlay(Circle().stroke(state == .here ? .white : (state == .done ? Color.etNavy : Color.etNavySoft), lineWidth: 3))
                .shadow(color: state == .here ? Color.etRed.opacity(0.35) : .clear, radius: 6)
            if labelOnRight { label(stop, subtitle, state, alignment: .leading) }
        }
        .fixedSize()
        .position(x: labelOnRight ? point.x + 53 : point.x - 53, y: point.y)
        .accessibilityElement(children: .combine)
    }

    private func label(_ stop: CEFRLevel, _ subtitle: String, _ state: StationState, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(stop.city)
                .font(.etTitle(17))
                .foregroundStyle(state == .next ? Color.etMuted : Color.etNavy)
            Text(subtitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(state == .here ? Color.etRedDark : Color.etMuted)
        }
        .frame(width: 96, alignment: alignment == .leading ? .leading : .trailing)
    }

    private enum StationState { case done, here, next }
}
