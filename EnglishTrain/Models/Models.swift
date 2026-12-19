import Foundation
import SwiftData

/// Livelli del Quadro europeo, ognuno legato a una città del viaggio.
enum CEFRLevel: Int, Codable, CaseIterable, Comparable, Identifiable {
    case a1 = 1, a2, b1, b2, c1, c2

    var id: Int { rawValue }

    var code: String {
        switch self {
        case .a1: "A1"
        case .a2: "A2"
        case .b1: "B1"
        case .b2: "B2"
        case .c1: "C1"
        case .c2: "C2"
        }
    }

    var name: String {
        switch self {
        case .a1: "Beginner"
        case .a2: "Elementary"
        case .b1: "Intermediate"
        case .b2: "Upper Intermediate"
        case .c1: "Advanced"
        case .c2: "Proficiency"
        }
    }

    var city: String {
        switch self {
        case .a1: "Dover"
        case .a2: "Canterbury"
        case .b1: "London"
        case .b2: "Oxford"
        case .c1: "York"
        case .c2: "Edinburgh"
        }
    }

    var next: CEFRLevel? { CEFRLevel(rawValue: rawValue + 1) }
    var previous: CEFRLevel? { CEFRLevel(rawValue: rawValue - 1) }

    static func < (lhs: CEFRLevel, rhs: CEFRLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Una parola del vocabolario, con i dati della ripetizione dilazionata.
@Model
final class Word {
    @Attribute(.unique) var term: String
    var phonetic: String
    var partOfSpeech: String
    var meaning: String
    var example: String
    var exampleTranslation: String
    var levelRaw: Int

    // Ripetizione dilazionata (algoritmo SM-2 semplificato)
    var easeFactor: Double = 2.5
    var intervalDays: Int = 0
    var repetitions: Int = 0
    var introducedAt: Date?
    var dueDate: Date?
    var isKnown: Bool = false

    init(term: String, phonetic: String, partOfSpeech: String, meaning: String,
         example: String, exampleTranslation: String, level: CEFRLevel) {
        self.term = term
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
        self.meaning = meaning
        self.example = example
        self.exampleTranslation = exampleTranslation
        self.levelRaw = level.rawValue
    }

    var level: CEFRLevel { CEFRLevel(rawValue: levelRaw) ?? .a1 }

    var isDue: Bool {
        guard let dueDate else { return false }
        return dueDate <= .now
    }
}

/// Le attività del piano giornaliero.
enum DailyTask: String, CaseIterable, Identifiable {
    case wordOfDay, fillBlank, writeSentence, listening, shadowing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wordOfDay: "Parola del giorno"
        case .fillBlank: "Lessico · Completa la frase"
        case .writeSentence: "Lessico · Scrivi una frase"
        case .listening: Secrets.hasListeningKeys ? "Ascolto · Video" : "Ascolto · Completa il testo"
        case .shadowing: "Shadowing"
        }
    }

    var subtitle: String {
        switch self {
        case .wordOfDay: "1 min"
        case .fillBlank: "6 domande · 2 min"
        case .writeSentence: "Con correzione · 2 min"
        case .listening: Secrets.hasListeningKeys ? "Video con domande · 3 min" : "Frasi reali con parole mancanti · 3 min"
        case .shadowing: "5 frasi · 4 min"
        }
    }

    var systemImage: String {
        switch self {
        case .wordOfDay: "textformat.abc"
        case .fillBlank: "square.and.pencil"
        case .writeSentence: "pencil.line"
        case .listening: "play.rectangle.fill"
        case .shadowing: "waveform"
        }
    }
}

/// Profilo dell'utente: livello, serie di giorni, impostazioni.
@Model
final class UserProfile {
    var levelRaw: Int = 1
    var placementDone: Bool = false
    var progressInLevel: Double = 0
    var streak: Int = 0
    var lastActiveDay: Date?
    var notificationHour: Int = 8
    var notificationMinute: Int = 30
    var weakAreas: [String] = []
    var wordsLearned: Int = 0
    var listeningsDone: Int = 0
    var shadowingSentences: Int = 0
    var completedDay: Date?
    var completedTasks: [String] = []
    var activeDays: [Date] = []

    init() {}

    var level: CEFRLevel {
        get { CEFRLevel(rawValue: levelRaw) ?? .a1 }
        set { levelRaw = newValue.rawValue }
    }

    func isDone(_ task: DailyTask) -> Bool {
        guard let completedDay, Calendar.current.isDateInToday(completedDay) else { return false }
        return completedTasks.contains(task.rawValue)
    }

    var doneTodayCount: Int { DailyTask.allCases.filter { isDone($0) }.count }

    /// Segna un'attività come fatta oggi e fa avanzare il viaggio.
    func complete(_ task: DailyTask) {
        let calendar = Calendar.current
        if completedDay == nil || !calendar.isDateInToday(completedDay!) {
            completedTasks = []
            completedDay = .now
        }
        guard !completedTasks.contains(task.rawValue) else { return }
        completedTasks.append(task.rawValue)
        registerActivity()
        advance(by: 0.025)
    }

    func advance(by amount: Double) {
        progressInLevel = min(1, progressInLevel + amount)
        if progressInLevel >= 1, let next = level.next {
            level = next
            progressInLevel = 0
        }
    }

    /// Aggiorna la serie di giorni consecutivi.
    func registerActivity() {
        let calendar = Calendar.current
        if let last = lastActiveDay {
            if calendar.isDateInToday(last) { return }
            if calendar.isDateInYesterday(last) { streak += 1 } else { streak = 1 }
        } else {
            streak = 1
        }
        lastActiveDay = .now
        activeDays.append(.now)
        if activeDays.count > 60 { activeDays.removeFirst(activeDays.count - 60) }
    }

    func wasActive(on day: Date) -> Bool {
        activeDays.contains { Calendar.current.isDate($0, inSameDayAs: day) }
    }
}
