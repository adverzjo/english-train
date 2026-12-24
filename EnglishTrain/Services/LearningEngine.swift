import Foundation

// MARK: Ripetizione dilazionata

enum ReviewGrade {
    case again, hard, good, easy

    var quality: Double {
        switch self {
        case .again: 1
        case .hard: 3
        case .good: 4
        case .easy: 5
        }
    }
}

/// Versione semplificata di SM-2: le parole sbagliate tornano presto, quelle facili sempre più tardi.
enum SpacedRepetition {
    static func apply(_ grade: ReviewGrade, to word: Word, now: Date = .now) {
        let q = grade.quality
        if q < 3 {
            word.repetitions = 0
            word.intervalDays = 1
        } else {
            word.repetitions += 1
            switch word.repetitions {
            case 1: word.intervalDays = 1
            case 2: word.intervalDays = 3
            default: word.intervalDays = max(1, Int((Double(word.intervalDays) * word.easeFactor).rounded()))
            }
        }
        word.easeFactor = max(1.3, word.easeFactor + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02)))
        word.dueDate = Calendar.current.date(byAdding: .day, value: word.intervalDays, to: now)
        if word.introducedAt == nil { word.introducedAt = now }
    }

    static func nextReviewText(for word: Word) -> String {
        switch word.intervalDays {
        case ...1: "La ripasserai domani."
        default: "La ripasserai tra \(word.intervalDays) giorni."
        }
    }
}

// MARK: Parola del giorno

enum WordOfDay {
    static func candidates(_ allWords: [Word], level: CEFRLevel) -> [Word] {
        let words = allWords.filter { $0.kindRaw == "word" }
        let sameLevel = words.filter { !$0.isKnown && $0.level == level }
        if !sameLevel.isEmpty { return sameLevel.sorted { $0.term < $1.term } }
        let higher = words.filter { !$0.isKnown && $0.level >= level }
        if !higher.isEmpty { return higher.sorted { $0.term < $1.term } }
        return words.sorted { $0.term < $1.term }
    }

    /// La parola del giorno: prima il vocabolario scaricato (mai ripetuto), poi le parole d'esempio dell'app.
    @MainActor
    static func word(for date: Date, words: [Word], level: CEFRLevel) -> Word? {
        let calendar = Calendar.current
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now),
                                             to: calendar.startOfDay(for: date)).day ?? 0
        if offset >= 0 {
            let items = LessonStore.shared.wordsOfDay(level: level, days: offset + 1)
            if items.count > offset,
               let found = words.first(where: { $0.term.lowercased() == items[offset].term.lowercased() }) {
                return found
            }
        }
        let list = candidates(words, level: level)
        guard !list.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return list[day % list.count]
    }

    /// Le parole dei prossimi giorni, da programmare come notifiche (indice = giorni da oggi).
    @MainActor
    static func upcoming(days: Int, words: [Word], level: CEFRLevel) -> [Word] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return (0..<days).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return word(for: date, words: words, level: level)
        }
    }
}

// MARK: Esercizi di lessico

struct FillBlankQuestion: Identifiable {
    let id = UUID()
    let word: Word
    let sentence: String
    let options: [String]
    /// La risposta giusta così come compare nella frase (per i phrasal verbs può essere "gave up").
    var answer: String { word.answerForm ?? word.term }
}

enum ExerciseFactory {
    /// Prima le parole da ripassare, poi quelle nuove del livello.
    static func sessionWords(from words: [Word], level: CEFRLevel, count: Int = 6) -> [Word] {
        let due = words.filter { $0.isDue && !$0.isKnown }.sorted { ($0.dueDate ?? .now) < ($1.dueDate ?? .now) }
        let fresh = words.filter { $0.introducedAt == nil && !$0.isKnown && $0.level == level }.shuffled()
        let others = words.filter { !$0.isKnown && $0.level <= level }.shuffled()
        var result: [Word] = []
        for word in due + fresh + others where !result.contains(where: { $0.term == word.term }) {
            result.append(word)
            if result.count == count { break }
        }
        return result
    }

    static func fillBlank(for word: Word, pool: [Word]) -> FillBlankQuestion {
        if let gapped = word.gapped, let answer = word.answerForm {
            let others = pool.filter { $0.kindRaw == word.kindRaw && $0.term != word.term }
                .shuffled().prefix(3).map { $0.answerForm ?? $0.term }
            return FillBlankQuestion(word: word, sentence: gapped, options: ([answer] + others).shuffled())
        }
        let sentence = word.example.replacingOccurrences(of: word.term, with: "_____", options: .caseInsensitive)
        var distractors = pool
            .filter { $0.term != word.term && $0.partOfSpeech == word.partOfSpeech && $0.kindRaw == "word" }
            .shuffled()
            .prefix(3)
            .map(\.term)
        if distractors.count < 3 {
            let extra = pool.filter { $0.term != word.term && $0.kindRaw == "word" && !distractors.contains($0.term) }
                .shuffled().map(\.term)
            distractors.append(contentsOf: extra.prefix(3 - distractors.count))
        }
        return FillBlankQuestion(word: word, sentence: sentence, options: ([word.term] + distractors).shuffled())
    }
}

// MARK: Test di piazzamento adattivo

/// Parte da B1: se rispondi bene sale di livello, se sbagli scende.
struct PlacementEngine {
    let totalQuestions = 15
    private(set) var currentLevel: CEFRLevel = .b1
    private(set) var asked: [UUID] = []
    struct Result {
        let level: CEFRLevel
        let correct: Bool
        let area: String
    }
    private(set) var results: [Result] = []

    var isFinished: Bool { results.count >= totalQuestions || nextQuestion() == nil }
    var progress: Double { Double(results.count) / Double(totalQuestions) }

    func nextQuestion() -> SampleContent.PlacementQuestion? {
        let remaining = SampleContent.placement.filter { !asked.contains($0.id) }
        guard !remaining.isEmpty else { return nil }
        if let exact = remaining.first(where: { $0.level == currentLevel }) { return exact }
        return remaining.min { abs($0.level.rawValue - currentLevel.rawValue) < abs($1.level.rawValue - currentLevel.rawValue) }
    }

    mutating func answer(_ question: SampleContent.PlacementQuestion, chosen: String) {
        let correct = chosen == question.options[question.correctIndex]
        asked.append(question.id)
        results.append(Result(level: question.level, correct: correct, area: question.area))
        if correct {
            currentLevel = question.level.next ?? question.level
        } else {
            currentLevel = question.level.previous ?? question.level
        }
    }

    /// Sali livello per livello: un livello conta come superato con almeno 2 risposte e 2/3 giuste.
    /// Ti fermi al primo livello non superato, così una risposta indovinata in alto non basta.
    var estimatedLevel: CEFRLevel {
        var best: CEFRLevel = .a1
        let lowestAsked = results.map(\.level).min() ?? .a1
        for level in CEFRLevel.allCases {
            let answers = results.filter { $0.level == level }
            if answers.isEmpty {
                // Livelli sotto il punto di partenza: superati se il test non è mai sceso fin lì.
                if level < lowestAsked { best = level; continue }
                break
            }
            let correct = answers.filter { $0.correct }.count
            let passed = answers.count >= 2 && Double(correct) / Double(answers.count) >= 0.66
            if passed { best = level } else { break }
        }
        return best
    }

    var weakAreas: [String] {
        Array(Set(results.filter { !$0.correct }.map { $0.area })).sorted()
    }
}

// MARK: Confronto per lo shadowing

struct ShadowingScore {
    struct Token: Identifiable {
        let id = UUID()
        let text: String
        let matched: Bool
    }

    let tokens: [Token]
    let ratio: Double

    var missedWords: [String] { tokens.filter { !$0.matched }.map(\.text) }

    /// Allinea le parole dette con quelle della frase (sottosequenza comune più lunga).
    static func compare(target: String, spoken: String) -> ShadowingScore {
        let targetWords = target.split(separator: " ").map(String.init)
        let t = targetWords.map(normalize)
        let s = spoken.split(separator: " ").map { normalize(String($0)) }.filter { !$0.isEmpty }
        let n = t.count, m = s.count
        guard n > 0 else { return ShadowingScore(tokens: [], ratio: 0) }

        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = t[i] == s[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var matched = Array(repeating: false, count: n)
        var i = 0, j = 0
        while i < n && j < m {
            if t[i] == s[j] {
                matched[i] = true
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        let tokens = zip(targetWords, matched).map { Token(text: $0, matched: $1) }
        let ratio = Double(matched.filter { $0 }.count) / Double(n)
        return ShadowingScore(tokens: tokens, ratio: ratio)
    }

    static func normalize(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }
    }

    /// Consigli di pronuncia per gli errori tipici degli italiani.
    var tip: String? {
        let missed = missedWords.map { ShadowingScore.normalize($0) }
        if missed.contains(where: { $0.contains("th") }) {
            return "Per il suono “th” metti la punta della lingua tra i denti e soffia piano."
        }
        if missed.contains(where: { $0.hasPrefix("h") }) {
            return "In inglese la “h” iniziale si sente: è un piccolo soffio, come quando appanni un vetro."
        }
        if missed.contains(where: { $0.hasSuffix("ed") }) {
            return "Fai sentire la fine dei verbi al passato (-ed), anche se è breve."
        }
        if ratio < 0.6 && !missed.isEmpty {
            return "Prova a rallentare l’audio a 0.75× e ripeti la frase a pezzi."
        }
        return nil
    }
}
