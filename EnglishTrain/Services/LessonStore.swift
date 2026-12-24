import Foundation
import Observation

/// Le lezioni di ascolto: quelle incluse nell'app più quelle che il workflow notturno
/// pubblica in content/lessons/ sul repo. Ogni lezione fatta non torna più come nuova.
@MainActor
@Observable
final class LessonStore {
    static let shared = LessonStore()

    private(set) var clips: [ListeningClip] = []
    private(set) var culture: [CultureLesson] = []
    private(set) var phrases: [PhraseItem] = []
    private(set) var phraseDoneIDs: [String]
    /// Phrasal verbs e modi di dire ritirati perché scritti male: vanno tolti anche dal ripasso.
    private(set) var withdrawnPhraseTerms: Set<String> = []
    private(set) var cultureDoneIDs: [String]
    private(set) var isRefreshing = false
    /// In ordine di completamento.
    private(set) var completedIDs: [String]

    private let base = URL(string: "https://raw.githubusercontent.com/adverzjo/english-train/main/content/lessons/")!
    private let defaults = UserDefaults.standard
    private let doneKey = "lessons.done"

    private var folder: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent("lessons", isDirectory: true)
    }

    private init() {
        completedIDs = defaults.stringArray(forKey: doneKey) ?? []
        cultureDoneIDs = defaults.stringArray(forKey: "culture.done") ?? []
        phraseDoneIDs = defaults.stringArray(forKey: "phrases.done") ?? []
        reload()
    }

    // MARK: Scelta delle lezioni

    func clip(id: String) -> ListeningClip? { clips.first { $0.id == id } }

    func isDone(_ clip: ListeningClip) -> Bool { completedIDs.contains(clip.id) }

    /// La lezione del giorno: resta la stessa fino a mezzanotte, anche dopo averla fatta.
    func today(level: CEFRLevel, date: Date = .now) -> ListeningClip? {
        let key = "lessons.today.\(level.code).\(Self.dayStamp(date))"
        if let id = defaults.string(forKey: key), let clip = clip(id: id) { return clip }
        guard let clip = nextNew(level: level) else { return nil }
        defaults.set(clip.id, forKey: key)
        return clip
    }

    /// Una lezione in più, mai fatta, diversa da quella del giorno; con un tema, solo di quel tema.
    func extra(level: CEFRLevel, theme: String? = nil) -> ListeningClip? {
        nextNew(level: level, excluding: today(level: level)?.id, theme: theme)
    }

    /// Lezioni nuove rimaste per il livello (esattamente quello, senza i vicini).
    func remainingNew(level: CEFRLevel, theme: String? = nil) -> Int {
        clips.filter { $0.cefr == level && !completedIDs.contains($0.id) && (theme == nil || $0.theme == theme) }.count
    }

    /// Un video già ascoltato (il più recente), per lo shadowing e "Completa il testo" sulle stesse frasi.
    /// Se non ne hai ancora fatto nessuno, quello del giorno.
    func practiceClip(level: CEFRLevel) -> ListeningClip? {
        if let heard = completed.first(where: { !$0.isPlaylist }) { return heard }
        if let today = today(level: level), !today.isPlaylist { return today }
        return clips.filter { !$0.isPlaylist }.min { abs($0.cefr.rawValue - level.rawValue) < abs($1.cefr.rawValue - level.rawValue) }
    }

    /// Le lezioni già fatte, dalla più recente: per il ripasso.
    var completed: [ListeningClip] {
        completedIDs.reversed().compactMap { clip(id: $0) }
    }

    func markDone(_ clip: ListeningClip) {
        guard !completedIDs.contains(clip.id) else { return }
        completedIDs.append(clip.id)
        defaults.set(completedIDs, forKey: doneKey)
    }

    private func nextNew(level: CEFRLevel, excluding: String? = nil, theme: String? = nil) -> ListeningClip? {
        let fresh = clips.filter { !completedIDs.contains($0.id) && $0.id != excluding && (theme == nil || $0.theme == theme) }
        // Prima il tuo livello, poi quello sopra, poi quello sotto, e così via.
        for distance in 0...5 {
            for candidate in [level.rawValue + distance, level.rawValue - distance] {
                if let found = fresh.first(where: { $0.cefr.rawValue == candidate }) { return found }
            }
        }
        return nil
    }

    private static func dayStamp(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    // MARK: Modi di fare

    func cultureLesson(id: String) -> CultureLesson? { culture.first { $0.id == id } }
    func isDone(_ lesson: CultureLesson) -> Bool { cultureDoneIDs.contains(lesson.id) }

    /// Una lezione mai vista, del tuo livello o di quelli vicini; quella del giorno resta fissa fino a mezzanotte.
    func todayCulture(level: CEFRLevel, date: Date = .now) -> CultureLesson? {
        let key = "culture.today.\(level.code).\(Self.dayStamp(date))"
        if let id = defaults.string(forKey: key), let lesson = cultureLesson(id: id) { return lesson }
        let fresh = culture.filter { !cultureDoneIDs.contains($0.id) }
        for distance in 0...5 {
            for candidate in [level.rawValue + distance, level.rawValue - distance] {
                if let found = fresh.first(where: { $0.cefr.rawValue == candidate }) {
                    defaults.set(found.id, forKey: key)
                    return found
                }
            }
        }
        return nil
    }

    func markDone(_ lesson: CultureLesson) {
        guard !cultureDoneIDs.contains(lesson.id) else { return }
        cultureDoneIDs.append(lesson.id)
        defaults.set(cultureDoneIDs, forKey: "culture.done")
    }

    var cultureCompleted: [CultureLesson] { cultureDoneIDs.reversed().compactMap { cultureLesson(id: $0) } }

    /// Una lezione sui modi di fare in più, mai vista, diversa da quella del giorno.
    func extraCulture(level: CEFRLevel) -> CultureLesson? {
        let todayID = todayCulture(level: level)?.id
        let fresh = culture.filter { !cultureDoneIDs.contains($0.id) && $0.id != todayID }
        return Self.nearest(fresh, level: level) { $0.cefr }
    }

    // MARK: Vocabolario: la parola del giorno

    /// Le parole del giorno da oggi per `days` giorni. Ogni parola viene assegnata a un giorno una volta sola
    /// e non torna più come parola del giorno (resta nel ripasso).
    func wordsOfDay(level: CEFRLevel, days: Int, from date: Date = .now) -> [PhraseItem] {
        var assigned = Set(defaults.stringArray(forKey: "words.assigned") ?? [])
        let calendar = Calendar.current
        var result: [PhraseItem] = []
        var changed = false
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let key = "words.day.\(level.code).\(Self.dayStamp(day))"
            if let id = defaults.string(forKey: key), let item = phrase(id: id) {
                result.append(item)
                continue
            }
            let fresh = phrases.filter { $0.kind == "word" && !assigned.contains($0.id) }
            guard let item = Self.nearest(fresh, level: level, cefr: { $0.cefr }) else { break }
            defaults.set(item.id, forKey: key)
            assigned.insert(item.id)
            changed = true
            result.append(item)
        }
        if changed { defaults.set(Array(assigned), forKey: "words.assigned") }
        return result
    }

    // MARK: Phrasal verbs e modi di dire

    func phrase(id: String) -> PhraseItem? { phrases.first { $0.id == id } }
    func isDone(_ item: PhraseItem) -> Bool { phraseDoneIDs.contains(item.id) }

    /// Il phrasal verb (o modo di dire) del giorno: fisso fino a mezzanotte.
    func todayPhrase(kind: String, level: CEFRLevel, date: Date = .now) -> PhraseItem? {
        let key = "phrases.today.\(kind).\(level.code).\(Self.dayStamp(date))"
        if let id = defaults.string(forKey: key), let item = phrase(id: id) { return item }
        guard let item = nextPhrase(kind: kind, level: level) else { return nil }
        defaults.set(item.id, forKey: key)
        return item
    }

    func nextPhrase(kind: String, level: CEFRLevel, theme: String? = nil, excluding: String? = nil) -> PhraseItem? {
        let fresh = phrases.filter {
            $0.kind == kind && !phraseDoneIDs.contains($0.id) && $0.id != excluding && (theme == nil || $0.theme == theme)
        }
        return Self.nearest(fresh, level: level) { $0.cefr }
    }

    func remainingPhrases(kind: String, level: CEFRLevel) -> Int {
        phrases.filter { $0.kind == kind && $0.cefr == level && !phraseDoneIDs.contains($0.id) }.count
    }

    /// Altre voci dello stesso tipo, per costruire le risposte sbagliate.
    func phrasePool(kind: String, excluding id: String) -> [PhraseItem] {
        phrases.filter { $0.kind == kind && $0.id != id }
    }

    func markDone(_ item: PhraseItem) {
        guard !phraseDoneIDs.contains(item.id) else { return }
        phraseDoneIDs.append(item.id)
        defaults.set(phraseDoneIDs, forKey: "phrases.done")
    }

    private static func nearest<T>(_ items: [T], level: CEFRLevel, cefr: (T) -> CEFRLevel) -> T? {
        for distance in 0...5 {
            for candidate in [level.rawValue + distance, level.rawValue - distance] {
                if let found = items.first(where: { cefr($0).rawValue == candidate }) { return found }
            }
        }
        return nil
    }

    // MARK: Scaricamento dal repo

    private struct WithdrawnList: Decodable { let ids: [String] }

    private struct Manifest: Decodable {
        let files: [String: [String]]
        let culture: [String: [String]]?
        let phrases: [String: [String]]?
        let withdrawn: [String]?
    }

    /// Scarica i file nuovi del tuo livello e di quelli vicini. I file non cambiano mai: ognuno si scarica una volta.
    func refresh(level: CEFRLevel) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var request = URLRequest(url: base.appendingPathComponent("manifest.json"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return }

        // Le voci ritirate stanno nel manifest e in withdrawn.json (che il generatore non tocca).
        var withdrawnRequest = URLRequest(url: base.appendingPathComponent("withdrawn.json"))
        withdrawnRequest.cachePolicy = .reloadIgnoringLocalCacheData
        let extra = (try? await URLSession.shared.data(for: withdrawnRequest))
            .flatMap { try? JSONDecoder().decode(WithdrawnList.self, from: $0.0) }?.ids ?? []
        let withdrawn = Array(Set((manifest.withdrawn ?? []) + extra)).sorted()
        if withdrawn != (defaults.stringArray(forKey: "lessons.withdrawn") ?? []) {
            defaults.set(withdrawn, forKey: "lessons.withdrawn")
            reload()
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let wanted = CEFRLevel.allCases.filter { abs($0.rawValue - level.rawValue) <= 1 }.map(\.code)
        var changed = false
        for code in wanted {
            for path in manifest.phrases?[code] ?? [] {
                let local = folder.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
                if FileManager.default.fileExists(atPath: local.path) { continue }
                guard let (fileData, response) = try? await URLSession.shared.data(from: base.appendingPathComponent(path)),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      (try? JSONDecoder().decode([PhraseItem].self, from: fileData)) != nil else { continue }
                try? fileData.write(to: local, options: .atomic)
                changed = true
            }
            for path in manifest.culture?[code] ?? [] {
                let local = folder.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
                if FileManager.default.fileExists(atPath: local.path) { continue }
                guard let (fileData, response) = try? await URLSession.shared.data(from: base.appendingPathComponent(path)),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      (try? JSONDecoder().decode([CultureLesson].self, from: fileData)) != nil else { continue }
                try? fileData.write(to: local, options: .atomic)
                changed = true
            }
            for path in manifest.files[code] ?? [] {
                let local = folder.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
                if FileManager.default.fileExists(atPath: local.path) { continue }
                guard let (fileData, response) = try? await URLSession.shared.data(from: base.appendingPathComponent(path)),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      (try? JSONDecoder().decode([ListeningClip].self, from: fileData)) != nil else { continue }
                try? fileData.write(to: local, options: .atomic)
                changed = true
            }
        }
        if changed { reload() }
    }

    private func reload() {
        var all: [ListeningClip] = []
        if let url = Bundle.main.url(forResource: "clips", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let bundled = try? JSONDecoder().decode([ListeningClip].self, from: data) {
            all += bundled
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let sorted = files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var cultureAll: [CultureLesson] = []
        for file in sorted where file.lastPathComponent.hasPrefix("culture_") {
            if let data = try? Data(contentsOf: file),
               let lessons = try? JSONDecoder().decode([CultureLesson].self, from: data) {
                cultureAll += lessons
            }
        }
        let withdrawnIDs = Set(defaults.stringArray(forKey: "lessons.withdrawn") ?? [])
        var seenCulture = Set<String>()
        culture = cultureAll.filter { seenCulture.insert($0.id).inserted && !withdrawnIDs.contains($0.id) }
        var phraseAll: [PhraseItem] = []
        for file in sorted where file.lastPathComponent.hasPrefix("phrases_") {
            if let data = try? Data(contentsOf: file),
               let items = try? JSONDecoder().decode([PhraseItem].self, from: data) {
                phraseAll += items
            }
        }
        var seenPhrase = Set<String>()
        phrases = phraseAll.filter { seenPhrase.insert($0.id).inserted && !withdrawnIDs.contains($0.id) }
        withdrawnPhraseTerms = Set(phraseAll.filter { withdrawnIDs.contains($0.id) }.map { $0.term.lowercased() })
        // I nomi contengono la data: in ordine di nome le lezioni arrivano dalla più vecchia.
        for file in sorted where !file.lastPathComponent.hasPrefix("culture_") && !file.lastPathComponent.hasPrefix("phrases_") {
            if let data = try? Data(contentsOf: file),
               let lessons = try? JSONDecoder().decode([ListeningClip].self, from: data) {
                all += lessons
            }
        }
        // Se una lezione è stata ripubblicata (file "-v2"), vale l'ultima versione, al posto della prima.
        var latest: [String: ListeningClip] = [:]
        for clip in all { latest[clip.id] = clip }
        var seen = Set<String>()
        // Le lezioni ritirate (per esempio per la licenza dell'audio) spariscono, anche se già scaricate.
        let withdrawn = Set(defaults.stringArray(forKey: "lessons.withdrawn") ?? [])
        clips = all.compactMap { seen.insert($0.id).inserted && !withdrawn.contains($0.id) ? latest[$0.id] : nil }
    }
}
