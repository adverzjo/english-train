import Foundation

enum ContentError: LocalizedError {
    case missingKeys, noResults, badResponse
    /// Errore restituito da YouTube o Gemini, con il loro messaggio.
    case service(name: String, message: String)

    var errorDescription: String? {
        switch self {
        case .missingKeys: "Per i video servono le chiavi di YouTube e Gemini in Secrets.swift."
        case .noResults: "Non ho trovato contenuti adatti al tuo livello. Riprova tra poco."
        case .badResponse: "Il servizio ha risposto in modo inatteso. Riprova tra poco."
        case .service(let name, let message): "\(name) ha risposto: \(message)"
        }
    }
}

// MARK: - Pronuncia (Free Dictionary API → registrazioni reali da Wikimedia Commons)

struct Pronunciation {
    let url: URL
    let accent: String
    let license: String?

    var credit: String {
        let accentText = accent.isEmpty ? "" : "Accento \(accent) · "
        return "\(accentText)Registrazione reale da Wikimedia Commons\(license.map { " (\($0))" } ?? "")"
    }
}

@MainActor
enum PronunciationService {
    private struct Entry: Decodable { let phonetics: [Phonetic]? }
    private struct Phonetic: Decodable {
        let audio: String?
        let license: License?
    }
    private struct License: Decodable { let name: String? }

    private static var cache: [String: Pronunciation] = [:]

    /// Cerca la pronuncia di una parola, preferendo l'accento britannico.
    /// Prima il Free Dictionary API, poi direttamente Wikimedia Commons (file "En-uk-parola.ogg" in versione MP3).
    static func lookup(_ term: String) async -> Pronunciation? {
        let key = term.lowercased()
        if let cached = cache[key] { return cached }
        var found = await dictionaryLookup(key)
        if found == nil { found = await commonsLookup(key) }
        if let found { cache[key] = found }
        return found
    }

    private static func dictionaryLookup(_ key: String) async -> Pronunciation? {
        guard let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)"),
              let response = try? await URLSession.shared.data(from: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: response.0) else { return nil }

        let phonetics = entries.flatMap { $0.phonetics ?? [] }.filter { !($0.audio ?? "").isEmpty }
        guard let chosen = phonetics.first(where: { ($0.audio ?? "").contains("-uk") }) ?? phonetics.first,
              var link = chosen.audio else { return nil }
        if link.hasPrefix("//") { link = "https:" + link }
        guard let audioURL = URL(string: link) else { return nil }

        let accent = link.contains("-uk") ? "UK" : link.contains("-us") ? "US" : link.contains("-au") ? "AU" : ""
        return Pronunciation(url: audioURL, accent: accent, license: chosen.license?.name)
    }

    private struct CommonsResponse: Decodable {
        struct Query: Decodable { let pages: [Page] }
        struct Page: Decodable {
            let title: String
            let videoinfo: [Info]?
        }
        struct Info: Decodable { let derivatives: [Derivative]? }
        struct Derivative: Decodable {
            let src: String
            let type: String?
        }
        let query: Query?
    }

    private static func commonsLookup(_ key: String) async -> Pronunciation? {
        let accents = ["uk", "us", "au"]
        let titles = accents.map { "File:En-\($0)-\(key).ogg" }
        var components = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "prop", value: "videoinfo"),
            URLQueryItem(name: "viprop", value: "derivatives"),
            URLQueryItem(name: "titles", value: titles.joined(separator: "|"))
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("EnglishTrain/0.1 (iOS app; contatto tramite App Store)", forHTTPHeaderField: "User-Agent")
        guard let response = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(CommonsResponse.self, from: response.0),
              let pages = decoded.query?.pages else { return nil }
        for accent in accents {
            guard let page = pages.first(where: { $0.title.lowercased() == "file:en-\(accent)-\(key).ogg" }),
                  let derivatives = page.videoinfo?.first?.derivatives,
                  let mp3 = derivatives.first(where: { ($0.type ?? "").contains("mpeg") || $0.src.hasSuffix(".mp3") }),
                  let audioURL = URL(string: mp3.src) else { continue }
            return Pronunciation(url: audioURL, accent: accent.uppercased(), license: nil)
        }
        return nil
    }
}

// MARK: - Frasi per lo shadowing (Tatoeba: voci di persone reali + traduzione italiana)

@MainActor
enum TatoebaService {
    private struct Response: Decodable { let data: [Sentence] }

    private struct Audio: Decodable {
        let author: String?
        let licence: String?
        let downloadURL: String?

        enum CodingKeys: String, CodingKey {
            case author, licence
            case downloadURL = "download_url"
        }
    }

    private struct Sentence: Decodable {
        let text: String
        let lang: String?
        let audios: [Audio]
        let translations: [Sentence]

        enum CodingKeys: String, CodingKey { case text, lang, audios, translations }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = try container.decode(String.self, forKey: .text)
            lang = try? container.decode(String.self, forKey: .lang)
            audios = (try? container.decode([Audio].self, forKey: .audios)) ?? []
            // Le traduzioni possono arrivare raggruppate (array di array) o in un solo array.
            if let groups = try? container.decode([[Sentence]].self, forKey: .translations) {
                translations = groups.flatMap { $0 }
            } else {
                translations = (try? container.decode([Sentence].self, forKey: .translations)) ?? []
            }
        }
    }

    /// Lunghezza delle frasi (in parole) per ogni livello.
    private static func wordCount(for level: CEFRLevel) -> String {
        switch level {
        case .a1: "3-6"
        case .a2: "4-8"
        case .b1: "6-10"
        case .b2: "8-13"
        case .c1: "10-16"
        case .c2: "12-20"
        }
    }

    /// Prova prima con le parole che stai studiando, poi con frasi qualsiasi della lunghezza giusta.
    static func sentences(level: CEFRLevel, studying words: [String], count: Int = 5) async -> [SampleContent.ShadowingSentence] {
        var results: [SampleContent.ShadowingSentence] = []
        for term in words.shuffled().prefix(3) {
            results += await search(level: level, query: term, limit: 3)
            if results.count >= count { break }
        }
        if results.count < count {
            results += await search(level: level, query: nil, limit: count * 2)
        }
        var seen = Set<String>()
        return Array(results.filter { seen.insert($0.text).inserted }.prefix(count))
    }

    private static func search(level: CEFRLevel, query: String?, limit: Int) async -> [SampleContent.ShadowingSentence] {
        var components = URLComponents(string: "https://api.tatoeba.org/v1/sentences")!
        var items = [
            URLQueryItem(name: "lang", value: "eng"),
            URLQueryItem(name: "has_audio", value: "yes"),
            URLQueryItem(name: "word_count", value: wordCount(for: level)),
            URLQueryItem(name: "trans:lang", value: "ita"),
            URLQueryItem(name: "showtrans:lang", value: "ita"),
            URLQueryItem(name: "include", value: "audios"),
            URLQueryItem(name: "sort", value: "random"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let query { items.append(URLQueryItem(name: "q", value: query)) }
        components.queryItems = items
        guard let url = components.url,
              let response = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(Response.self, from: response.0) else { return [] }

        return decoded.data.compactMap { sentence in
            // Solo audio che l'autore permette di riusare fuori da Tatoeba.
            guard let audio = sentence.audios.first(where: { $0.downloadURL != nil }),
                  let link = audio.downloadURL, let audioURL = URL(string: link) else { return nil }
            let italian = sentence.translations.first { $0.lang == "ita" }?.text ?? sentence.translations.first?.text ?? ""
            let author = audio.author ?? "utente di Tatoeba"
            let licence = audio.licence.map { " · \($0)" } ?? ""
            return SampleContent.ShadowingSentence(text: sentence.text, translation: italian, level: level,
                                                   source: "Tatoeba", accent: "",
                                                   audioURL: audioURL, credit: "Voce di \(author)\(licence)")
        }
    }
}

// MARK: - Ascolto: video YouTube scelto e analizzato da Gemini

@MainActor
enum ListeningProvider {
    private struct DTO: Codable {
        var videoID: String
        var title: String
        var level: String
        var accent: String
        var topic: String
        var questions: [Question]
        var transcript: [Line]?

        struct Line: Codable {
            var text: String
            var start: Double
        }

        struct Question: Codable {
            var prompt: String
            var translation: String
            var options: [String]
            var correctIndex: Int
            var timestamp: Double
        }
    }

    private struct GeminiAnalysis: Decodable {
        var suitable: Bool { isSuitable ?? true }
        let isSuitable: Bool?
        enum CodingKeys: String, CodingKey {
            case isSuitable = "suitable"
            case level, accent, topic, title, questions, transcript
        }
        let level: String?
        let accent: String?
        let topic: String?
        let title: String?
        let questions: [DTO.Question]?
        let transcript: [DTO.Line]?
    }

    private static let usedKey = "listening-used-videos"

    /// Il video di oggi per il livello indicato (salvato in cache per tutta la giornata).
    static func todayItem(level: CEFRLevel) async throws -> SampleContent.ListeningItem {
        guard Secrets.hasListeningKeys else { throw ContentError.missingKeys }
        let cacheKey = "listening-\(dayStamp())-\(level.code)"
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode(DTO.self, from: data) {
            return item(from: cached, fallbackLevel: level)
        }

        let candidates = try await YouTubeSearch.videos(for: level)
        var used = Set(UserDefaults.standard.stringArray(forKey: usedKey) ?? [])
        var lastError: Error?
        for video in candidates.filter({ !used.contains($0.id) }).prefix(3) {
            let analysis: GeminiAnalysis
            do {
                analysis = try await analyze(videoID: video.id, level: level)
            } catch {
                lastError = error
                continue
            }
            guard analysis.suitable,
                  let questions = analysis.questions?.filter(isValid), questions.count >= 2 else { continue }
            let dto = DTO(videoID: video.id, title: analysis.title ?? video.title,
                          level: analysis.level ?? level.code, accent: analysis.accent ?? "",
                          topic: analysis.topic ?? "", questions: Array(questions.prefix(5)),
                          transcript: analysis.transcript?.filter { !$0.text.isEmpty && $0.start >= 0 })
            used.insert(video.id)
            UserDefaults.standard.set(Array(used), forKey: usedKey)
            if let data = try? JSONEncoder().encode(dto) { UserDefaults.standard.set(data, forKey: cacheKey) }
            return item(from: dto, fallbackLevel: level)
        }
        throw lastError ?? ContentError.noResults
    }

    private static func isValid(_ q: DTO.Question) -> Bool {
        q.options.count >= 2 && q.options.indices.contains(q.correctIndex) && q.timestamp >= 0 && !q.prompt.isEmpty
    }

    private static func item(from dto: DTO, fallbackLevel: CEFRLevel) -> SampleContent.ListeningItem {
        let level = CEFRLevel.allCases.first { $0.code == dto.level.uppercased() } ?? fallbackLevel
        return SampleContent.ListeningItem(
            title: dto.title, youtubeID: dto.videoID, level: level, accent: dto.accent, topic: dto.topic,
            questions: dto.questions.map {
                SampleContent.ListeningQuestion(prompt: $0.prompt, translation: $0.translation, options: $0.options,
                                                correctIndex: $0.correctIndex, timestamp: $0.timestamp)
            },
            transcript: (dto.transcript ?? []).prefix(8).map {
                ClozeLine(text: $0.text, audioURL: nil, start: $0.start, credit: nil)
            })
    }

    private static func dayStamp() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Gemini guarda il video da URL e prepara le domande con il secondo esatto della risposta.
    private static func analyze(videoID: String, level: CEFRLevel) async throws -> GeminiAnalysis {
        let prompt = """
        You are an English teacher for Italian learners. Watch this YouTube video and return ONLY JSON with this shape:
        {"suitable": true, "level": "B1", "accent": "UK", "topic": "short topic in Italian", "title": "short English title",
         "questions": [{"prompt": "question in English", "translation": "Italian translation of the question",
                        "options": ["option", "option", "option"], "correctIndex": 0, "timestamp": 84}],
         "transcript": [{"text": "exact words spoken in this sentence", "start": 31.5}]}
        Rules: write 3 to 5 multiple-choice comprehension questions that can only be answered by listening to the video.
        Each question has exactly 3 short options and one correct answer. "timestamp" is the second of the video where the answer is said.
        "transcript" is an exact, word-for-word transcription of one continuous 45 to 90 second part of the video,
        split into 4 to 8 items of one sentence each, with the second where each sentence starts. Do not paraphrase.
        "level" is the CEFR level of the spoken English (A1, A2, B1, B2, C1 or C2). "accent" is one of UK, US, AU, IE, CA, Other.
        Set "suitable" to false if the video has little spoken English, is not appropriate for learners,
        or its level is more than one step away from \(level.code).
        """
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(Secrets.geminiModel):generateContent")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Secrets.geminiAPIKey, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["fileData": ["fileUri": "https://www.youtube.com/watch?v=\(videoID)"]],
                    ["text": prompt]
                ]
            ]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.4]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 120

        let (data, _) = try await URLSession.shared.data(for: request)
        if let message = APIErrorMessage.parse(data) { throw ContentError.service(name: "Gemini", message: message) }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.compactMap({ $0["text"] as? String }).first,
              let json = text.data(using: .utf8) else { throw ContentError.badResponse }
        do {
            return try JSONDecoder().decode(GeminiAnalysis.self, from: json)
        } catch {
            throw ContentError.badResponse
        }
    }
}

/// Ricerca dei video con la YouTube Data API v3: solo video incorporabili, con sottotitoli, di durata media.
@MainActor
enum YouTubeSearch {
    struct Video {
        let id: String
        let title: String
    }

    private struct Response: Decodable {
        struct Item: Decodable {
            struct ID: Decodable { let videoId: String? }
            struct Snippet: Decodable { let title: String }
            let id: ID
            let snippet: Snippet
        }
        let items: [Item]?
    }

    private static func queries(for level: CEFRLevel) -> [String] {
        switch level {
        case .a1, .a2:
            ["easy English listening practice slow", "English for beginners daily conversation", "learn English simple dialogue"]
        case .b1:
            ["English listening practice intermediate", "English conversation everyday life", "BBC Learning English"]
        case .b2:
            ["6 Minute English BBC Learning English", "English listening upper intermediate", "British English conversation"]
        case .c1, .c2:
            ["English podcast native speakers interview", "advanced English listening real conversation", "British documentary short English"]
        }
    }

    static func videos(for level: CEFRLevel) async throws -> [Video] {
        var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        components.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "q", value: queries(for: level).randomElement()),
            URLQueryItem(name: "videoEmbeddable", value: "true"),
            URLQueryItem(name: "videoCaption", value: "closedCaption"),
            URLQueryItem(name: "videoDuration", value: "medium"),
            URLQueryItem(name: "relevanceLanguage", value: "en"),
            URLQueryItem(name: "safeSearch", value: "strict"),
            URLQueryItem(name: "maxResults", value: "15"),
            URLQueryItem(name: "key", value: Secrets.youtubeAPIKey)
        ]
        var request = URLRequest(url: components.url!)
        if let bundleID = Bundle.main.bundleIdentifier {
            // Serve se la chiave è limitata alle app iOS.
            request.setValue(bundleID, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        }
        let (data, _) = try await URLSession.shared.data(for: request)
        if let message = APIErrorMessage.parse(data) { throw ContentError.service(name: "YouTube", message: message) }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw ContentError.badResponse }
        let videos = (response.items ?? []).compactMap { item in
            item.id.videoId.map { Video(id: $0, title: item.snippet.title) }
        }
        guard !videos.isEmpty else { throw ContentError.noResults }
        return videos.shuffled()
    }
}

/// Legge il messaggio d'errore standard delle API Google: {"error": {"message": "..."}}.
enum APIErrorMessage {
    static func parse(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = root["error"] as? [String: Any] else { return nil }
        return (error["message"] as? String) ?? "errore sconosciuto"
    }
}
