import SwiftUI
import SwiftData

/// Un phrasal verb o un modo di dire, come lo pubblica il workflow notturno (content/lessons/phrases/).
struct PhraseItem: Codable, Identifiable, Hashable {
    let id: String
    let kind: String          // "phrasal" o "idiom"
    let term: String
    let level: String
    let theme: String
    let meaning: String
    let literal: String?
    let example: String
    let gapped: String
    let answer: String
    let exampleTranslation: String
    let note: String?
    let verb: String?
    let particle: String?
    /// Solo per le parole: categoria grammaticale (noun, verb, adjective…).
    let pos: String?

    var cefr: CEFRLevel { CEFRLevel.allCases.first { $0.code == level } ?? .b1 }
    var isPhrasal: Bool { kind == "phrasal" }
    var kindName: String {
        switch kind {
        case "phrasal": "Phrasal verb"
        case "word": "Parola"
        default: "Modo di dire"
        }
    }
}

/// Impara un phrasal verb o un modo di dire, poi 3 esercizi. Alla fine entra nel ripasso a intervalli.
struct PhraseSessionView: View {
    @Bindable var profile: UserProfile
    let kind: String
    /// nil = quello del giorno; altrimenti uno extra (da Coincidenze).
    var phraseID: String? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var words: [Word]
    @State private var store = LessonStore.shared

    @State private var item: PhraseItem?
    @State private var questions: [Question] = []
    @State private var step = 0 // 0 = scheda, poi le domande, poi la fine
    @State private var selected: String?
    @State private var confirmed = false
    @State private var correct = 0

    struct Question {
        let prompt: String
        let sentence: String?
        let options: [String]
        let answer: String
        let explanation: String
    }

    private var isDaily: Bool { phraseID == nil }
    private var task: DailyTask { kind == "phrasal" ? .phrasal : .idiom }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SessionHeader(progress: Double(step) / Double(questions.count + 1),
                          counter: questions.isEmpty ? "" : "\(min(step, questions.count))/\(questions.count)") {
                dismiss()
            }
            if let item {
                if step == 0 {
                    card(item)
                } else if questions.indices.contains(step - 1) {
                    question(questions[step - 1])
                } else {
                    SessionSummary(title: "\(item.kindName): fatto",
                                   detail: "\(correct) risposte giuste su \(questions.count). “\(item.term)” è nel tuo ripasso.") {
                        dismiss()
                    }
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    if store.isRefreshing { ProgressView() }
                    Text(store.isRefreshing ? "Scarico le novità…" : "I \(kind == "phrasal" ? "phrasal verbs" : "modi di dire") del tuo livello sono in preparazione.")
                        .font(.etTitle(18))
                        .multilineTextAlignment(.center)
                    Text("Ne arrivano di nuovi ogni notte.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.etMuted)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task {
            guard item == nil else { return }
            if pick() == nil { await store.refresh(level: profile.level) }
            if let found = pick() {
                item = found
                questions = makeQuestions(found)
            }
        }
    }

    private func pick() -> PhraseItem? {
        if let phraseID { return store.phrase(id: phraseID) }
        return store.todayPhrase(kind: kind, level: profile.level)
    }

    // MARK: Scheda

    private func card(_ item: PhraseItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Chip(text: "\(item.kindName.uppercased()) · \(item.level)")
            HStack(alignment: .firstTextBaseline) {
                Text(item.term).font(.etTitle(32)).foregroundStyle(Color.etNavy)
                Spacer()
                Button { DeviceVoice.shared.speak(item.term) } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.etNavy, in: Circle())
                }
                .accessibilityLabel("Ascolta")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.meaning).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.etInk)
                        if let literal = item.literal, literal.lowercased() != item.meaning.lowercased() {
                            Text("Alla lettera: \(literal)").font(.system(size: 14)).foregroundStyle(Color.etMuted)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.example).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.etNavy)
                        Text(item.exampleTranslation).font(.system(size: 14)).foregroundStyle(Color.etMuted)
                        Button { DeviceVoice.shared.speak(item.example) } label: {
                            Label("Ascolta la frase", systemImage: "play.circle")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(Color.etNavy)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    if let note = item.note {
                        Label(note, systemImage: "lightbulb")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.etInk)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.etAmberTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text("Voce di iPhone (sintetica): serve solo per sentire come si pronuncia.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.etMuted)
                }
            }
            Button(questions.isEmpty ? "Aggiungi al ripasso" : "Mettiti alla prova") {
                if questions.isEmpty { finish(item) } else { step = 1 }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    // MARK: Domande

    private func question(_ q: Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(q.prompt).font(.etTitle(20)).foregroundStyle(Color.etInk)
            if let sentence = q.sentence {
                Text(sentence)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.etNavy)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            }
            VStack(spacing: 8) {
                ForEach(q.options, id: \.self) { option in
                    OptionButton(text: option, state: look(option, q)) {
                        if !confirmed { selected = option }
                    }
                }
            }
            if confirmed {
                Text(q.explanation)
                    .font(.system(size: 14))
                    .foregroundStyle(selected == q.answer ? Color.etGreenDark : Color.etAmberDark)
            }
            Spacer(minLength: 0)
            Button(confirmed ? "Avanti" : "Conferma") { confirmOrNext(q) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selected == nil)
        }
    }

    private func look(_ option: String, _ q: Question) -> OptionButton.Look {
        if confirmed {
            if option == q.answer { return .correct }
            if option == selected { return .wrong }
            return .dimmed
        }
        return option == selected ? .selected : .idle
    }

    private func confirmOrNext(_ q: Question) {
        if !confirmed {
            confirmed = true
            if selected == q.answer { correct += 1 }
            return
        }
        confirmed = false
        selected = nil
        step += 1
        if step > questions.count, let item { finish(item) }
    }

    private func makeQuestions(_ item: PhraseItem) -> [Question] {
        let pool = store.phrasePool(kind: item.kind, excluding: item.id).shuffled()
        guard pool.count >= 2 else { return [] }
        let others = Array(pool.prefix(2))
        var list: [Question] = []
        list.append(Question(prompt: "Cosa vuol dire “\(item.term)”?", sentence: nil,
                             options: ([item.meaning] + others.map(\.meaning)).shuffled(), answer: item.meaning,
                             explanation: "“\(item.term)” vuol dire \(item.meaning)."))
        list.append(Question(prompt: "Completa la frase", sentence: item.gapped,
                             options: ([item.answer] + others.map(\.answer)).shuffled(), answer: item.answer,
                             explanation: "\(item.example) — \(item.exampleTranslation)"))
        if item.isPhrasal, let verb = item.verb, let particle = item.particle {
            var particles = ["up", "down", "out", "off", "on", "in", "over", "away", "back", "through"]
                .filter { $0 != particle }.shuffled()
            particles = Array(particles.prefix(2))
            list.append(Question(prompt: "Quale particella manca per dire “\(item.meaning)”?", sentence: "\(verb) ___",
                                 options: ([particle] + particles).shuffled(), answer: particle,
                                 explanation: "Si dice “\(item.term)”."))
        } else {
            list.append(Question(prompt: "Quale frase traduce “\(item.exampleTranslation)”?", sentence: nil,
                                 options: ([item.example] + others.map(\.example)).shuffled(), answer: item.example,
                                 explanation: "“\(item.term)”: \(item.meaning)."))
        }
        return list
    }

    // MARK: Fine

    private func finish(_ item: PhraseItem) {
        step = questions.count + 1
        store.markDone(item)
        if !words.contains(where: { $0.term.lowercased() == item.term.lowercased() }) {
            let word = Word(term: item.term, phonetic: "", partOfSpeech: item.isPhrasal ? "phrasal verb" : "idiom",
                            meaning: item.meaning, example: item.example, exampleTranslation: item.exampleTranslation,
                            level: item.cefr)
            word.kindRaw = item.kind
            word.gapped = item.gapped
            word.answerForm = item.answer
            word.literal = item.literal
            word.note = item.note
            SpacedRepetition.apply(correct == questions.count ? .good : .again, to: word)
            context.insert(word)
            profile.wordsLearned += 1
        }
        if isDaily { profile.complete(task) }
    }
}
