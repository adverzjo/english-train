import Foundation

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
            case author
            case licence = "license"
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
            // Solo audio riusabile anche in un'app commerciale: niente licenze NC (non commerciale) o ND.
            guard let audio = sentence.audios.first(where: { $0.downloadURL != nil && TatoebaAudio.isCommercialOK($0.licence) }),
                  let link = audio.downloadURL, let audioURL = URL(string: TatoebaAudio.fixed(link)) else { return nil }
            let italian = sentence.translations.first { $0.lang == "ita" }?.text ?? sentence.translations.first?.text ?? ""
            let author = audio.author ?? "utente di Tatoeba"
            let licence = audio.licence.map { " · \($0)" } ?? ""
            return SampleContent.ShadowingSentence(text: sentence.text, translation: italian, level: level,
                                                   source: "Tatoeba", accent: "",
                                                   audioURL: audioURL, credit: "Voce di \(author)\(licence)")
        }
    }
}
