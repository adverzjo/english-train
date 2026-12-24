import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case today, connections, review, journey
}

/// Le schermate che si aprono a tutto schermo sopra le schede.
enum ActiveScreen: Identifiable, Equatable {
    case word(String, autoplay: Bool)
    case fillBlank
    case writeSentence
    case listening(String?)
    case shadowing
    case cloze
    case culture(String?)
    case phrase(kind: String, id: String?)

    var id: String {
        switch self {
        case .word(let term, _): "word-\(term)"
        case .fillBlank: "fillBlank"
        case .writeSentence: "writeSentence"
        case .listening(let id): "listening-\(id ?? "today")"
        case .shadowing: "shadowing"
        case .cloze: "cloze"
        case .culture(let id): "culture-\(id ?? "today")"
        case .phrase(let kind, let id): "phrase-\(kind)-\(id ?? "today")"
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var profiles: [UserProfile]
    @Query private var words: [Word]
    @State private var notifications = NotificationManager.shared
    @State private var tab: AppTab = .today
    @State private var screen: ActiveScreen?

    var body: some View {
        Group {
            if let profile = profiles.first {
                if profile.placementDone {
                    MainTabs(profile: profile, tab: $tab, screen: $screen)
                } else {
                    OnboardingFlow(profile: profile)
                }
            } else {
                ProgressView()
            }
        }
        .task {
            SeedData.seedIfNeeded(context)
            handle(notifications.pendingAction)
        }
        .task(id: profiles.first?.level) {
            if let level = profiles.first?.level { await LessonStore.shared.refresh(level: level) }
            removeWithdrawnPhrases()
            syncWordsOfDay()
            await refreshNotifications()
        }
        .onChange(of: notifications.pendingAction) { _, action in
            handle(action)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshNotifications() }
                if let level = profiles.first?.level { Task { await LessonStore.shared.refresh(level: level) } }
            }
        }
    }

    /// Risponde alle azioni rapide della notifica.
    /// Aggiunge al vocabolario le parole del giorno delle prossime due settimane (scaricate dal repo),
    /// così la parola del giorno, i suoi esercizi e le notifiche le trovano.
    private func syncWordsOfDay() {
        guard let level = profiles.first?.level else { return }
        let known = Set(words.map { $0.term.lowercased() })
        for item in LessonStore.shared.wordsOfDay(level: level, days: 14) where !known.contains(item.term.lowercased()) {
            let word = Word(term: item.term, phonetic: "", partOfSpeech: item.pos ?? "word", meaning: item.meaning,
                            example: item.example, exampleTranslation: item.exampleTranslation, level: item.cefr)
            word.gapped = item.gapped
            word.answerForm = item.answer
            word.note = item.note
            context.insert(word)
        }
    }

    /// Toglie dal ripasso i phrasal verbs e modi di dire ritirati perché scritti male.
    private func removeWithdrawnPhrases() {
        let terms = LessonStore.shared.withdrawnPhraseTerms
        guard !terms.isEmpty else { return }
        for word in words where word.kindRaw != "word" && terms.contains(word.term.lowercased()) {
            context.delete(word)
        }
    }

    private func handle(_ pending: NotificationManager.PendingAction?) {
        guard let pending, let profile = profiles.first, profile.placementDone else { return }
        notifications.pendingAction = nil
        switch pending.action {
        case .open:
            tab = .today
            screen = .word(pending.term, autoplay: false)
        case .listen:
            tab = .today
            screen = .word(pending.term, autoplay: true)
        case .practice:
            tab = .today
            screen = .fillBlank
        case .known:
            if let word = words.first(where: { $0.term == pending.term }) {
                word.isKnown = true
                profile.wordsLearned += 1
            }
            Task { await refreshNotifications() }
        }
    }

    /// Rinnova la coda delle notifiche (14 giorni), togliendo le parole già note.
    private func refreshNotifications() async {
        guard let profile = profiles.first, profile.placementDone else { return }
        let upcoming = WordOfDay.upcoming(days: 14, words: words, level: profile.level)
        await NotificationManager.shared.scheduleWordOfDay(words: upcoming, hour: profile.notificationHour,
                                                          minute: profile.notificationMinute)
    }
}

struct MainTabs: View {
    @Bindable var profile: UserProfile
    @Binding var tab: AppTab
    @Binding var screen: ActiveScreen?

    var body: some View {
        TabView(selection: $tab) {
            Tab("Tabellone", systemImage: "train.side.front.car", value: AppTab.today) {
                DepartureBoardView(profile: profile, screen: $screen, tab: $tab)
            }
            Tab("Coincidenze", systemImage: "arrow.triangle.branch", value: AppTab.connections) {
                ConnectionsView(profile: profile, screen: $screen)
            }
            Tab("Ritorno", systemImage: "arrow.uturn.backward.circle", value: AppTab.review) {
                ReturnView(profile: profile, screen: $screen)
            }
            Tab("Itinerario", systemImage: "map", value: AppTab.journey) {
                JourneyView(profile: profile)
            }
        }
        .fullScreenCover(item: $screen) { screen in
            switch screen {
            case .word(let term, let autoplay):
                WordDetailView(term: term, profile: profile, autoplay: autoplay)
            case .fillBlank:
                FillBlankExerciseView(profile: profile)
            case .writeSentence:
                WriteSentenceView(profile: profile)
            case .listening(let id):
                ListeningSessionView(profile: profile, clipID: id)
            case .shadowing:
                DailyShadowingView(profile: profile)
            case .cloze:
                // Le frasi di un video già ascoltato; senza video, frasi di Tatoeba con audio a licenza libera.
                if let clip = LessonStore.shared.practiceClip(level: profile.level) {
                    ClozeView(profile: profile, source: .clip(clip))
                } else {
                    ClozeView(profile: profile, source: .tatoeba)
                }
            case .culture(let id):
                CultureView(profile: profile, lessonID: id)
            case .phrase(let kind, let id):
                PhraseSessionView(profile: profile, kind: kind, phraseID: id)
            }
        }
    }
}
