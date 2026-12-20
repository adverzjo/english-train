import SwiftUI

/// Una lezione sui modi di fare dei madrelingua: cosa dicono, cosa intendono davvero, come rispondere.
struct CultureLesson: Codable, Identifiable {
    struct Phrase: Codable, Hashable {
        let phrase: String
        let literal: String
        let meaning: String
    }

    struct Scenario: Codable {
        let situation: String
        let line: String?
        let question: String
        let options: [String]
        let correctIndex: Int
        let explanation: String

        var answer: String { options[correctIndex] }
    }

    let id: String
    let level: String
    let topic: String
    let title: String
    let intro: String
    let phrases: [Phrase]
    let scenarios: [Scenario]

    var cefr: CEFRLevel { CEFRLevel.allCases.first { $0.code == level } ?? .b1 }
}

struct CultureView: View {
    @Bindable var profile: UserProfile
    /// nil = la lezione del giorno; altrimenti una da ripassare.
    var lessonID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var store = LessonStore.shared
    @State private var lesson: CultureLesson?
    @State private var step = 0 // 0 = spiegazione, 1… = situazioni, oltre = fine
    @State private var selected: String?
    @State private var confirmed = false
    @State private var correct = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SessionHeader(progress: progress, counter: lesson.map { "\(min(step, $0.scenarios.count))/\($0.scenarios.count)" } ?? "") {
                dismiss()
            }
            if let lesson {
                if step == 0 {
                    explanation(lesson)
                } else if lesson.scenarios.indices.contains(step - 1) {
                    scenario(lesson.scenarios[step - 1], lesson: lesson)
                } else {
                    SessionSummary(title: "Modi di fare: fatto",
                                   detail: "\(correct) risposte giuste su \(lesson.scenarios.count)") { dismiss() }
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    if store.isRefreshing { ProgressView() }
                    Text(store.isRefreshing ? "Scarico le lezioni nuove…" : "Le lezioni sui modi di fare sono in preparazione.")
                        .font(.etTitle(18))
                        .multilineTextAlignment(.center)
                    Text("Ne arrivano di nuove ogni notte.")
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
            guard lesson == nil else { return }
            lesson = pick()
            if lesson == nil {
                await store.refresh(level: profile.level)
                lesson = pick()
            }
        }
    }

    private var progress: Double {
        guard let lesson else { return 0 }
        return Double(step) / Double(lesson.scenarios.count + 1)
    }

    private func pick() -> CultureLesson? {
        if let lessonID { return store.cultureLesson(id: lessonID) }
        return store.todayCulture(level: profile.level)
    }

    private func explanation(_ lesson: CultureLesson) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Chip(text: "MODI DI FARE · \(lesson.level)")
            Text(lesson.title).font(.etTitle(26)).foregroundStyle(Color.etNavy)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(lesson.intro)
                        .font(.system(size: 16))
                        .foregroundStyle(Color.etInk)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    ForEach(lesson.phrases, id: \.self) { phrase in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("“\(phrase.phrase)”").font(.etTitle(19)).foregroundStyle(Color.etNavy)
                            Text("Alla lettera: \(phrase.literal)")
                                .font(.system(size: 13)).foregroundStyle(Color.etMuted)
                            Text("Davvero vuol dire: \(phrase.meaning)")
                                .font(.system(size: 15, weight: .medium)).foregroundStyle(Color.etInk)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
            }
            Button("Mettiti alla prova") { step = 1 }
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
    }

    private func scenario(_ scenario: CultureLesson.Scenario, lesson: CultureLesson) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(scenario.situation)
                .font(.system(size: 15))
                .foregroundStyle(Color.etMuted)
            if let line = scenario.line {
                Text("“\(line)”")
                    .font(.etTitle(21))
                    .foregroundStyle(Color.etNavy)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            }
            Text(scenario.question).font(.etTitle(19)).foregroundStyle(Color.etInk)
            VStack(spacing: 8) {
                ForEach(scenario.options, id: \.self) { option in
                    OptionButton(text: option, state: look(option, scenario)) {
                        if !confirmed { selected = option }
                    }
                }
            }
            if confirmed {
                Text(scenario.explanation)
                    .font(.system(size: 14))
                    .foregroundStyle(selected == scenario.answer ? Color.etGreenDark : Color.etAmberDark)
            }
            Spacer(minLength: 0)
            Button(confirmed ? "Avanti" : "Conferma") { confirmOrNext(scenario, lesson: lesson) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selected == nil)
        }
    }

    private func look(_ option: String, _ scenario: CultureLesson.Scenario) -> OptionButton.Look {
        if confirmed {
            if option == scenario.answer { return .correct }
            if option == selected { return .wrong }
            return .dimmed
        }
        return option == selected ? .selected : .idle
    }

    private func confirmOrNext(_ scenario: CultureLesson.Scenario, lesson: CultureLesson) {
        if !confirmed {
            confirmed = true
            if selected == scenario.answer { correct += 1 }
            return
        }
        confirmed = false
        selected = nil
        step += 1
        if step > lesson.scenarios.count {
            store.markDone(lesson)
            profile.advance(by: 0.01)
        }
    }
}

/// Riquadro in "Oggi" che porta alla lezione sui modi di fare.
struct CultureCard: View {
    let profile: UserProfile
    let action: () -> Void
    @State private var store = LessonStore.shared

    var body: some View {
        let lesson = store.todayCulture(level: profile.level)
        let done = lesson.map { store.isDone($0) } ?? false
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "person.2.wave.2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Color.etNavy)
                    .background(Color.etNavyTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Modi di fare inglesi").font(.etTitle(17)).foregroundStyle(Color.etInk)
                    Text(lesson?.title ?? "Cosa dicono davvero i madrelingua e come rispondere")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.etMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(done ? Color.etGreen : Color.etMuted)
            }
            .padding(14)
            .card()
        }
        .buttonStyle(.plain)
    }
}
