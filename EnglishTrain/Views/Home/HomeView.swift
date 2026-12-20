import SwiftUI
import SwiftData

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
