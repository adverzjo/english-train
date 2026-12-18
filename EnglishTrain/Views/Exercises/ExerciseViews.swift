import SwiftUI
import SwiftData

/// Esercizio "completa la frase" con ripetizione dilazionata.
struct FillBlankExerciseView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @Query private var words: [Word]

    @State private var questions: [FillBlankQuestion] = []
    @State private var index = 0
    @State private var selected: String?
    @State private var correctCount = 0
    @State private var finished = false

    private var current: FillBlankQuestion? { questions.indices.contains(index) ? questions[index] : nil }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.etCream.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                SessionHeader(progress: questions.isEmpty ? 0 : Double(index) / Double(questions.count),
                              counter: "\(min(index + 1, max(questions.count, 1)))/\(max(questions.count, 1))") { dismiss() }
                if finished {
                    SessionSummary(title: "Sessione completata", detail: "\(correctCount) risposte giuste su \(questions.count)") {
                        dismiss()
                    }
                } else if let q = current {
                    Chip(text: "COMPLETA LA FRASE")
                        .padding(.top, 12)
                    Text(q.sentence)
                        .font(.etTitle(28))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(q.word.exampleTranslation)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.etMuted)
                    VStack(spacing: 10) {
                        ForEach(q.options, id: \.self) { option in
                            OptionButton(text: option, state: look(for: option, in: q)) { choose(option, q) }
                                .disabled(selected != nil)
                        }
                    }
                    .padding(.top, 8)
                    Spacer()
                }
            }
            .padding(20)

            if let q = current, let selected, !finished {
                FeedbackSheet(correct: selected == q.word.term,
                              explanation: "**\(q.word.term.capitalized)** vuol dire *\(q.word.meaning)*.",
                              note: SpacedRepetition.nextReviewText(for: q.word),
                              buttonTitle: index + 1 < questions.count ? "Continua" : "Fine") {
                    next()
                }
            }
        }
        .onAppear(perform: build)
    }

    private func build() {
        guard questions.isEmpty else { return }
        let session = ExerciseFactory.sessionWords(from: words, level: profile.level)
        questions = session.map { ExerciseFactory.fillBlank(for: $0, pool: words) }
    }

    private func look(for option: String, in q: FillBlankQuestion) -> OptionButton.Look {
        guard let selected else { return .idle }
        if option == q.word.term { return .correct }
        if option == selected { return .wrong }
        return .dimmed
    }

    private func choose(_ option: String, _ q: FillBlankQuestion) {
        selected = option
        let correct = option == q.word.term
        if correct { correctCount += 1 }
        SpacedRepetition.apply(correct ? .good : .again, to: q.word)
    }

    private func next() {
        selected = nil
        if index + 1 < questions.count {
            index += 1
        } else {
            finished = true
            profile.complete(.fillBlank)
        }
    }
}

/// Esercizio "scrivi una frase" con correzione (locale oggi, Gemini domani).
struct WriteSentenceView: View {
    @Bindable var profile: UserProfile
    @Environment(\.dismiss) private var dismiss
    @Query private var words: [Word]
    @State private var text = ""
    @State private var feedback: SentenceFeedback?
    @State private var checking = false
    @FocusState private var focused: Bool

    private var word: Word? { WordOfDay.word(for: .now, words: words, level: profile.level) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SessionHeader(progress: feedback == nil ? 0.5 : 1, counter: "1/1") { dismiss() }
            if let word {
                Chip(text: "SCRIVI UNA FRASE")
                    .padding(.top, 12)
                Text("Usa **\(word.term)** in una frase tua.")
                    .font(.etTitle(26))
                Text("\(word.meaning) · esempio: “\(word.example)”")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.etMuted)
                TextField("Scrivi qui in inglese…", text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.system(size: 18))
                    .focused($focused)
                    .textInputAutocapitalization(.sentences)
                    .padding(16)
                    .card()
                if let feedback {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(feedback.isCorrect ? "Corretto!" : "Quasi", systemImage: feedback.isCorrect ? "checkmark.circle.fill" : "lightbulb.fill")
                            .font(.etTitle(20))
                            .foregroundStyle(feedback.isCorrect ? Color.etGreenDark : Color.etAmberDark)
                        Text(feedback.message)
                            .font(.system(size: 15))
                        if let suggestion = feedback.suggestion {
                            Text("Esempio: “\(suggestion)”")
                                .font(.system(size: 15).italic())
                                .foregroundStyle(Color.etMuted)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(feedback.isCorrect ? .etGreenTint : .etAmberTint)
                }
                Spacer()
                if feedback?.isCorrect == true {
                    Button("Fine") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button(checking ? "Controllo…" : "Controlla") { check(word) }
                        .buttonStyle(PrimaryButtonStyle(background: .etNavy))
                        .disabled(checking || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .onAppear { focused = true }
    }

    private func check(_ word: Word) {
        checking = true
        focused = false
        Task {
            let result = await AIConfig.service.feedback(sentence: text, word: word, level: profile.level)
            feedback = result
            checking = false
            if result.isCorrect {
                SpacedRepetition.apply(.good, to: word)
                profile.complete(.writeSentence)
            }
        }
    }
}

/// Pannello in basso con l'esito della risposta.
struct FeedbackSheet: View {
    let correct: Bool
    let explanation: LocalizedStringKey
    let note: String
    let buttonTitle: String
    let onContinue: () -> Void

    init(correct: Bool, explanation: String, note: String, buttonTitle: String, onContinue: @escaping () -> Void) {
        self.correct = correct
        self.explanation = LocalizedStringKey(explanation)
        self.note = note
        self.buttonTitle = buttonTitle
        self.onContinue = onContinue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(correct ? "Esatto!" : "Non proprio", systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.etTitle(22))
                .foregroundStyle(correct ? Color.etGreenDark : Color.etRedDark)
            Text(explanation)
                .font(.system(size: 15))
                .foregroundStyle(Color.etInk)
            Text(note)
                .font(.system(size: 13))
                .foregroundStyle(Color.etMuted)
            Button(buttonTitle, action: onContinue)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 12, y: -6)
        .transition(.move(edge: .bottom))
    }
}

/// Riepilogo a fine sessione.
struct SessionSummary: View {
    let title: String
    let detail: String
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "train.side.front.car")
                .font(.system(size: 56))
                .foregroundStyle(Color.etNavy)
                .accessibilityHidden(true)
            Text(title)
                .font(.etTitle(28))
            Text(detail)
                .font(.system(size: 17))
                .foregroundStyle(Color.etMuted)
            Text("Il tuo treno avanza verso la prossima tappa.")
                .font(.system(size: 15))
                .foregroundStyle(Color.etMuted)
            Spacer()
            Button("Torna a Oggi", action: onDone)
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
        .frame(maxWidth: .infinity)
    }
}
