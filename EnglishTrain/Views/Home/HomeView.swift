import SwiftUI
import SwiftData

struct HomeView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @Query private var words: [Word]

    private var wordOfDay: Word? { WordOfDay.word(for: .now, words: words, level: profile.level) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let word = wordOfDay {
                        WordOfDayCard(word: word,
                                      onListen: { open(.word(word.term, autoplay: true)) },
                                      onPractice: { open(.writeSentence) })
                    }
                    planHeader
                    VStack(spacing: 6) {
                        ForEach(DailyTask.allCases) { task in
                            TaskRow(task: task,
                                    subtitle: task == .wordOfDay ? (wordOfDay?.term ?? "") + " · 1 min" : task.subtitle,
                                    done: profile.isDone(task)) {
                                start(task)
                            }
                        }
                    }
                    CultureCard(profile: profile) { open(.culture(nil)) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Color.etCream)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image("AppIconPreview")
                        .resizable()
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityHidden(true)
                    Text("English Train")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.etNavy)
                }
                Text(greeting)
                    .font(.etTitle(30))
                    .foregroundStyle(Color.etInk)
            }
            Spacer()
            HStack(spacing: 8) {
                Label("\(profile.streak) \(profile.streak == 1 ? "giorno" : "giorni")", systemImage: "flame.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(Color.etRedDark)
                    .background(Color.etRedTint, in: Capsule())
                Text(profile.level.code)
                    .font(.etTitle(14))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(.white)
                    .background(Color.etInk, in: Capsule())
            }
        }
        .padding(.top, 8)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning!"
        case 12..<18: return "Good afternoon!"
        default: return "Good evening!"
        }
    }

    private var planHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Piano di oggi")
                    .font(.etTitle(20))
                Spacer()
                Text("\(profile.doneTodayCount) di \(DailyTask.allCases.count)")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.etMuted)
            }
            ProgressView(value: Double(profile.doneTodayCount), total: Double(DailyTask.allCases.count))
                .tint(.etGreen)
        }
        .padding(.top, 6)
    }

    private func start(_ task: DailyTask) {
        switch task {
        case .wordOfDay:
            if let word = wordOfDay { open(.word(word.term, autoplay: false)) }
        case .fillBlank: open(.fillBlank)
        case .writeSentence: open(.writeSentence)
        case .listening: open(.listening(nil))
        case .shadowing: open(.shadowing)
        }
    }

    private func open(_ target: ActiveScreen) { screen = target }
}

struct WordOfDayCard: View {
    let word: Word
    let onListen: () -> Void
    let onPractice: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Capsule().fill(Color.etRed).frame(width: 18, height: 4)
                Text("PAROLA DEL GIORNO")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
            }
            .foregroundStyle(Color.etNavySoft)
            Text(word.term)
                .font(.etTitle(40))
            Text("\(word.phonetic) · \(word.partOfSpeech)")
                .font(.system(size: 14))
                .foregroundStyle(Color.etNavySoft)
            Text(word.meaning)
                .font(.system(size: 16, weight: .medium))
            Text("“\(word.example)”")
                .font(.system(size: 14).italic())
                .foregroundStyle(Color.etNavySoft)
            HStack(spacing: 8) {
                Button(action: onListen) {
                    Label("Ascolta", systemImage: "speaker.wave.2.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Button(action: onPractice) {
                    Text("Esercitati")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.etNavy)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.etNavy, radius: 24)
    }
}

private struct TaskRow: View {
    let task: DailyTask
    let subtitle: String
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: task.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(iconColor)
                    .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(done ? Color.etMuted : Color.etInk)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.etMuted)
                }
                Spacer()
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.etGreen)
                        .accessibilityLabel("Fatto")
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.etMuted)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .card()
        }
        .buttonStyle(.plain)
    }

    private var tint: Color {
        switch task {
        case .listening: .etRedTint
        case .shadowing: .etGreenTint
        default: .etNavyTint
        }
    }

    private var iconColor: Color {
        switch task {
        case .listening: .etRedDark
        case .shadowing: .etGreenDark
        default: .etNavy
        }
    }
}

/// Dettaglio di una parola: pronuncia, esempio e ripasso.
struct WordDetailView: View {
    let term: String
    @Bindable var profile: UserProfile
    var autoplay = false
    @Environment(\.dismiss) private var dismiss
    @Query private var words: [Word]
    @State private var audio = AudioPlayer()
    @State private var pronunciation: Pronunciation?
    @State private var lookupDone = false
    @State private var reviewed = false

    private var word: Word? { words.first { $0.term == term } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(.white, in: Circle())
                }
                .foregroundStyle(Color.etInk)
                .accessibilityLabel("Chiudi")
                Spacer()
            }
            if let word {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(word.term)
                                .font(.etTitle(40))
                                .foregroundStyle(Color.etNavy)
                            Text("\(word.phonetic) · \(word.partOfSpeech) · \(word.level.code)")
                                .font(.system(size: 15))
                                .foregroundStyle(Color.etMuted)
                        }
                        Spacer()
                        Button {
                            say(word.term)
                        } label: {
                            ZStack {
                                if audio.isLoading || !lookupDone {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 22))
                                }
                            }
                            .frame(width: 56, height: 56)
                            .foregroundStyle(.white)
                            .background(Color.etNavy, in: Circle())
                        }
                        .accessibilityLabel("Ascolta la pronuncia")
                        .disabled(!lookupDone)
                    }
                    Text(word.meaning)
                        .font(.system(size: 18, weight: .medium))
                    Divider()
                    Text("“\(word.example)”")
                        .font(.system(size: 17).italic())
                    Text(word.exampleTranslation)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.etMuted)
                }
                .padding(20)
                .card(radius: 22)

                if let pronunciation, !audio.failed {
                    Text(pronunciation.credit)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.etMuted)
                } else if lookupDone {
                    Text("Pronuncia con la voce inglese di iPhone: per questa parola non ho una registrazione reale.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.etMuted)
                }

                Text(reviewed ? SpacedRepetition.nextReviewText(for: word) : "Quanto la conoscevi?")
                    .font(.etTitle(18))
                if !reviewed {
                    HStack(spacing: 8) {
                        gradeButton("Non la sapevo", .again, word)
                        gradeButton("Più o meno", .good, word)
                        gradeButton("La so già", .easy, word)
                    }
                }
                Spacer()
                Button("Fatto") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(20)
        .background(Color.etCream.ignoresSafeArea())
        .task {
            pronunciation = await PronunciationService.lookup(term)
            lookupDone = true
            if autoplay { say(term) }
        }
        .onChange(of: audio.failed) { _, failed in
            // La registrazione non parte: la dice la voce di iPhone.
            if failed { DeviceVoice.shared.speak(term) }
        }
    }

    /// Prima la registrazione reale, se c'è; altrimenti la voce di iPhone.
    private func say(_ text: String) {
        if let url = pronunciation?.url, !audio.failed {
            audio.play(url: url)
        } else {
            DeviceVoice.shared.speak(text)
        }
    }

    private func gradeButton(_ title: String, _ grade: ReviewGrade, _ word: Word) -> some View {
        Button {
            SpacedRepetition.apply(grade, to: word)
            if grade == .easy {
                word.isKnown = true
                profile.wordsLearned += 1
            }
            profile.complete(.wordOfDay)
            reviewed = true
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(Color.etNavy)
                .card(.etNavyTint, radius: 14)
        }
        .buttonStyle(.plain)
    }
}
