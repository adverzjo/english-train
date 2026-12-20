import SwiftUI
import SwiftData

// MARK: - Tabellone: le partenze di oggi

struct DepartureBoardView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @Binding var tab: AppTab
    @Query private var words: [Word]
    @State private var store = LessonStore.shared

    private var wordOfDay: Word? { WordOfDay.word(for: .now, words: words, level: profile.level) }
    private var tasks: [DailyTask] { DailyTask.allCases }
    private var nextTask: DailyTask? { tasks.first { !profile.isDone($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    board
                    if nextTask == nil {
                        allDeparted
                    }
                    Text("Tocca un treno per salire. Gli orari partono dalla notifica della parola del giorno.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.etMuted)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Color.etCream)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.etNavy)
                Text("Partenze di oggi")
                    .font(.etTitle(30))
                    .foregroundStyle(Color.etInk)
            }
            Spacer()
            HStack(spacing: 8) {
                Label("\(profile.streak)", systemImage: "flame.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(Color.etRedDark)
                    .background(Color.etRedTint, in: Capsule())
                Text(profile.level.code)
                    .font(.etTitle(14))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(.white)
                    .background(Color.etInk, in: Capsule())
            }
        }
        .padding(.top, 8)
    }

    // Il tabellone: fondo blu scuro, caratteri chiari, colonne come in stazione.
    private var board: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("ORA").frame(width: 46, alignment: .leading)
                Text("DESTINAZIONE").frame(maxWidth: .infinity, alignment: .leading)
                Text("BIN.").frame(width: 32)
                Text("STATO").frame(width: 78, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.boardAmber.opacity(0.8))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            ForEach(Array(tasks.enumerated()), id: \.element) { index, task in
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                Button { start(task) } label: { row(task, index: index) }
                    .buttonStyle(.plain)
            }
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            HStack {
                Text("\(profile.doneTodayCount) di \(tasks.count) partiti")
                Spacer()
                ProgressView(value: Double(profile.doneTodayCount), total: Double(tasks.count))
                    .tint(.boardGreen)
                    .frame(width: 120)
            }
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.7))
            .padding(14)
        }
        .background(Color.etNavyDark, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.snappy, value: profile.doneTodayCount)
    }

    private func row(_ task: DailyTask, index: Int) -> some View {
        let done = profile.isDone(task)
        let boarding = task == nextTask
        return HStack(spacing: 8) {
            Text(departure(for: index))
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(done ? .white.opacity(0.35) : Color.boardAmber)
                .frame(width: 46, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.destination.uppercased())
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(done ? .white.opacity(0.4) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(detail(task))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(done ? 0.3 : 0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(task.platform)")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 26, height: 22)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 32)
            Text(done ? "PARTITO" : boarding ? "IMBARCO" : "IN ORARIO")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(done ? Color.boardGreen : boarding ? Color.etNavyDark : .white.opacity(0.75))
                .padding(.horizontal, boarding ? 6 : 0)
                .padding(.vertical, boarding ? 3 : 0)
                .background(boarding ? Color.boardAmber : .clear, in: RoundedRectangle(cornerRadius: 4))
                .contentTransition(.numericText())
                .frame(width: 78, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(task.title), \(done ? "fatto" : "da fare")")
    }

    private func detail(_ task: DailyTask) -> String {
        switch task {
        case .wordOfDay: return (wordOfDay?.term ?? "") + " · 1 min"
        case .phrasal: return (store.todayPhrase(kind: "phrasal", level: profile.level)?.term).map { "\($0) · 2 min" } ?? task.subtitle
        case .idiom: return (store.todayPhrase(kind: "idiom", level: profile.level)?.term).map { "\($0) · 2 min" } ?? task.subtitle
        case .culture: return store.todayCulture(level: profile.level)?.title ?? task.subtitle
        case .listening: return store.today(level: profile.level)?.title ?? task.subtitle
        default: return task.subtitle
        }
    }

    /// Orario di partenza: dall'ora della notifica, sommando la durata dei treni prima.
    private func departure(for index: Int) -> String {
        let startMinutes = profile.notificationHour * 60 + profile.notificationMinute
        let offset = tasks.prefix(index).reduce(0) { $0 + $1.minutes + 1 }
        let total = (startMinutes + offset) % (24 * 60)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private var allDeparted: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tutti i treni sono partiti 🎉")
                .font(.etTitle(20))
                .foregroundStyle(Color.etInk)
            Text("Il biglietto di oggi è timbrato. Vuoi prendere una coincidenza?")
                .font(.system(size: 15))
                .foregroundStyle(Color.etMuted)
            Button("Vai alle coincidenze") { tab = .connections }
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
        .padding(16)
        .card()
    }

    private func start(_ task: DailyTask) {
        switch task {
        case .wordOfDay:
            if let word = wordOfDay { screen = .word(word.term, autoplay: false) }
        case .fillBlank: screen = .fillBlank
        case .writeSentence: screen = .writeSentence
        case .phrasal: screen = .phrase(kind: "phrasal", id: nil)
        case .idiom: screen = .phrase(kind: "idiom", id: nil)
        case .listening: screen = .listening(nil)
        case .culture: screen = .culture(nil)
        case .shadowing: screen = .shadowing
        }
    }
}

extension Color {
    static let boardAmber = Color(red: 1, green: 199 / 255, blue: 44 / 255)
    static let boardGreen = Color(red: 92 / 255, green: 214 / 255, blue: 140 / 255)
}

// MARK: - Coincidenze: allenamento libero

struct ConnectionsView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @State private var store = LessonStore.shared
    @State private var theme: String?

    private let themes: [(String?, String)] = [(nil, "Tutti"), ("carriera", "Lavoro"), ("business", "Business"),
                                               ("tecnologia", "Tecnologia"), ("scienza", "Scienza"),
                                               ("quotidiano", "Vita quotidiana")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Allenati quanto vuoi")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.etNavy)
                        Text("Coincidenze")
                            .font(.etTitle(30))
                            .foregroundStyle(Color.etInk)
                    }
                    .padding(.top, 8)
                    themePicker

                    platform(1, "Ascolto")
                    let extra = store.extra(level: profile.level, theme: theme)
                    HubCard(icon: "play.rectangle.fill", tint: .etRedTint, iconColor: .etRed,
                            title: extra?.title ?? "Nuovo ascolto",
                            detail: extra.map { "\($0.level) · \($0.sourceName) · ancora \(store.remainingNew(level: profile.level, theme: theme)) del tuo livello" }
                                ?? "Nessun ascolto nuovo per questo tema: ne arrivano ogni notte.",
                            done: false) { if let extra { screen = .listening(extra.id) } }
                    HubCard(icon: "text.badge.checkmark", tint: .etNavyTint, iconColor: .etNavy,
                            title: "Completa il testo", detail: "Frasi di voci reali con le parole mancanti",
                            done: false) { screen = .cloze }
                    HubCard(icon: "waveform", tint: .etGreenTint, iconColor: .etGreenDark,
                            title: "Shadowing", detail: "Ascolta e ripeti insieme alla voce",
                            done: false) { screen = .shadowing }

                    platform(2, "Parole")
                    HubCard(icon: "square.and.pencil", tint: .etNavyTint, iconColor: .etNavy,
                            title: "Completa la frase", detail: "6 domande sulle parole del tuo livello",
                            done: false) { screen = .fillBlank }
                    HubCard(icon: "pencil.line", tint: .etNavyTint, iconColor: .etNavy,
                            title: "Scrivi una frase", detail: "Con correzione", done: false) { screen = .writeSentence }

                    platform(3, "Phrasal verbs e modi di dire")
                    phraseCard(kind: "phrasal", icon: "arrow.up.right.square", title: "Un phrasal verb in più")
                    phraseCard(kind: "idiom", icon: "quote.bubble", title: "Un modo di dire in più")

                    platform(4, "Modi di fare")
                    let culture = store.extraCulture(level: profile.level)
                    HubCard(icon: "person.2.wave.2.fill", tint: .etAmberTint, iconColor: .etAmberDark,
                            title: culture?.title ?? "Modi di fare inglesi",
                            detail: culture.map { "\($0.level) · cosa dicono davvero i madrelingua" }
                                ?? "Nessuna lezione nuova: ne arrivano ogni notte.",
                            done: false) { if let culture { screen = .culture(culture.id) } }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .background(Color.etCream)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var themePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(themes, id: \.1) { value, name in
                    Button(name) { theme = value }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .foregroundStyle(theme == value ? .white : Color.etNavy)
                        .background(theme == value ? Color.etNavy : Color.white, in: Capsule())
                }
            }
        }
    }

    /// Il cartello del binario, come in stazione.
    private func platform(_ number: Int, _ name: String) -> some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.etNavy, in: RoundedRectangle(cornerRadius: 7))
            Text("Binario \(number) · \(name)")
                .font(.etTitle(17))
                .foregroundStyle(Color.etInk)
        }
        .padding(.top, 8)
    }

    private func phraseCard(kind: String, icon: String, title: String) -> some View {
        let today = store.todayPhrase(kind: kind, level: profile.level)?.id
        let next = store.nextPhrase(kind: kind, level: profile.level, theme: theme == "scienza" ? nil : theme, excluding: today)
        return HubCard(icon: icon, tint: .etNavyTint, iconColor: .etNavy,
                       title: next?.term ?? title,
                       detail: next.map { "\($0.level) · \($0.meaning)" } ?? "Ne arrivano di nuovi ogni notte.",
                       done: false) { if let next { screen = .phrase(kind: kind, id: next.id) } }
    }
}

// MARK: - Ritorno: tutto il ripasso

struct ReturnView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @Query(sort: \Word.term) private var words: [Word]
    @State private var store = LessonStore.shared
    @State private var kind = "word"
    @State private var showAllListening = false

    private var due: [Word] { words.filter { $0.isDue && !$0.isKnown } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Il viaggio di ritorno")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.etNavy)
                        Text("Ritorno")
                            .font(.etTitle(30))
                            .foregroundStyle(Color.etInk)
                    }
                    .padding(.top, 8)

                    dueCard
                    doneListening
                    doneCulture
                    vocabulary
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .background(Color.etCream)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var dueCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Da ripassare oggi").font(.etTitle(19)).foregroundStyle(Color.etInk)
            let phrasal = due.filter { $0.kindRaw == "phrasal" }.count
            let idioms = due.filter { $0.kindRaw == "idiom" }.count
            Text(due.isEmpty ? "Niente in scadenza: ottimo! Puoi comunque allenarti con le parole del tuo livello."
                 : "\(due.count - phrasal - idioms) parole, \(phrasal) phrasal verbs, \(idioms) modi di dire")
                .font(.system(size: 14))
                .foregroundStyle(Color.etMuted)
            Button(due.isEmpty ? "Allenati lo stesso" : "Ripassa \(due.count) voci adesso") { screen = .fillBlank }
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
        .padding(16)
        .card()
    }

    @ViewBuilder
    private var doneListening: some View {
        let done = store.completed
        if !done.isEmpty {
            section("Ascolti fatti · \(done.count)")
            ForEach(showAllListening ? done : Array(done.prefix(4)), id: \.id) { clip in
                reviewRow(icon: clip.isAudioOnly ? "headphones" : "play.rectangle", title: clip.title,
                          detail: "\(clip.level) · \(clip.sourceName)") { screen = .listening(clip.id) }
            }
            if done.count > 4 {
                Button(showAllListening ? "Mostra meno" : "Mostra tutti (\(done.count))") { showAllListening.toggle() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.etNavy)
            }
        }
    }

    @ViewBuilder
    private var doneCulture: some View {
        let done = store.cultureCompleted
        if !done.isEmpty {
            section("Modi di fare visti · \(done.count)")
            ForEach(done.prefix(6), id: \.id) { lesson in
                reviewRow(icon: "person.2.wave.2", title: lesson.title, detail: lesson.level) {
                    screen = .culture(lesson.id)
                }
            }
        }
    }

    private var vocabulary: some View {
        let list = words.filter { $0.kindRaw == kind && ($0.introducedAt != nil || $0.isKnown) }
        return VStack(alignment: .leading, spacing: 8) {
            section("Il mio vocabolario")
            Picker("Tipo", selection: $kind) {
                Text("Parole").tag("word")
                Text("Phrasal verbs").tag("phrasal")
                Text("Modi di dire").tag("idiom")
            }
            .pickerStyle(.segmented)
            if list.isEmpty {
                Text(kind == "word" ? "Le parole che incontri negli esercizi finiscono qui."
                     : "Quelli che impari ogni giorno finiscono qui, e tornano quando è ora di ripassarli.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
                    .padding(.vertical, 6)
            }
            ForEach(list) { word in
                Button { screen = .word(word.term, autoplay: false) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(word.term).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.etInk)
                            Text(word.meaning).font(.system(size: 13)).foregroundStyle(Color.etMuted).lineLimit(1)
                        }
                        Spacer()
                        if word.isKnown {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.etGreen)
                        } else if word.isDue {
                            Chip(text: "Da ripassare", background: .etAmberTint, foreground: .etAmberDark)
                        }
                        Chip(text: word.level.code)
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.etTitle(17)).foregroundStyle(Color.etInk).padding(.top, 8)
    }

    private func reviewRow(icon: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(Color.etNavy).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.etInk).lineLimit(1)
                    Text(detail).font(.system(size: 12)).foregroundStyle(Color.etMuted)
                }
                Spacer()
                Image(systemName: "arrow.counterclockwise").foregroundStyle(Color.etMuted)
            }
            .padding(12)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
