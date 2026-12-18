import Foundation

/// Risultato della correzione di una frase scritta dall'utente.
struct SentenceFeedback: Codable {
    let isCorrect: Bool
    let message: String
    let suggestion: String?
}

/// Il punto in cui l'app parla con l'AI. Oggi c'è la versione locale;
/// domani basta passare a `ProxyAIService` senza toccare le schermate.
protocol AIService {
    func feedback(sentence: String, word: Word, level: CEFRLevel) async -> SentenceFeedback
}

enum AIConfig {
    /// Indirizzo del backend proxy che chiama Gemini. La chiave API non deve mai stare nell'app.
    static let backendURL: URL? = nil

    static var service: AIService {
        if let backendURL { return ProxyAIService(baseURL: backendURL) }
        return LocalFeedbackService()
    }
}

/// Correzione semplice fatta sul telefono, per provare l'app senza backend.
struct LocalFeedbackService: AIService {
    func feedback(sentence: String, word: Word, level: CEFRLevel) async -> SentenceFeedback {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split(whereSeparator: { $0.isWhitespace })
        let lower = text.lowercased()
        let usesWord = lower.contains(word.term.lowercased())

        guard !text.isEmpty else {
            return .init(isCorrect: false, message: "Scrivi una frase in inglese che contenga “\(word.term)”.", suggestion: nil)
        }
        guard usesWord else {
            return .init(isCorrect: false, message: "Nella frase manca la parola “\(word.term)”.",
                         suggestion: word.example)
        }
        guard words.count >= 4 else {
            return .init(isCorrect: false, message: "Prova con una frase un po' più lunga, almeno 4 parole.",
                         suggestion: word.example)
        }
        var notes: [String] = []
        if let first = text.first, !first.isUppercase { notes.append("inizia con la maiuscola") }
        if let last = text.last, !".!?".contains(last) { notes.append("chiudi con il punto") }
        if notes.isEmpty {
            return .init(isCorrect: true, message: "Ottimo! Hai usato “\(word.term)” in modo naturale.", suggestion: nil)
        }
        return .init(isCorrect: true,
                     message: "Bene! Un dettaglio: " + notes.joined(separator: " e ") + ".",
                     suggestion: nil)
    }
}

/// Versione che passa dal backend (Gemini). Il server risponde con un JSON `SentenceFeedback`.
struct ProxyAIService: AIService {
    let baseURL: URL

    private struct Body: Encodable {
        let sentence: String
        let word: String
        let meaning: String
        let level: String
    }

    func feedback(sentence: String, word: Word, level: CEFRLevel) async -> SentenceFeedback {
        var request = URLRequest(url: baseURL.appendingPathComponent("feedback"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(Body(sentence: sentence, word: word.term,
                                                          meaning: word.meaning, level: level.code))
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            return try JSONDecoder().decode(SentenceFeedback.self, from: data)
        } catch {
            return await LocalFeedbackService().feedback(sentence: sentence, word: word, level: level)
        }
    }
}
