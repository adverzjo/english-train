import SwiftUI
import SwiftData

/// Benvenuto → test di piazzamento → risultato → orario della notifica.
struct OnboardingFlow: View {
    @Bindable var profile: UserProfile
    @Query private var words: [Word]
    @State private var step: Step = .welcome
    @State private var engine = PlacementEngine()

    enum Step { case welcome, test, result, notifications }

    var body: some View {
        ZStack {
            Color.etCream.ignoresSafeArea()
            switch step {
            case .welcome:
                WelcomeStep { step = .test }
            case .test:
                PlacementTestView(engine: $engine) { step = .result }
            case .result:
                PlacementResultView(level: engine.estimatedLevel, weakAreas: engine.weakAreas) {
                    profile.level = engine.estimatedLevel
                    profile.weakAreas = engine.weakAreas
                    step = .notifications
                }
            case .notifications:
                NotificationSetupView(profile: profile) { granted in
                    profile.placementDone = true
                    profile.registerActivity()
                    if granted {
                        let upcoming = WordOfDay.upcoming(days: 14, words: words, level: profile.level)
                        Task {
                            await NotificationManager.shared.scheduleWordOfDay(
                                words: upcoming, hour: profile.notificationHour, minute: profile.notificationMinute)
                        }
                    }
                }
            }
        }
        .animation(.default, value: step)
    }
}

private struct WelcomeStep: View {
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image("AppIconPreview")
                .resizable()
                .scaledToFit()
                .frame(width: 140, height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                .shadow(color: .etNavy.opacity(0.25), radius: 16, y: 8)
                .accessibilityHidden(true)
            VStack(spacing: 10) {
                Text("English Train")
                    .font(.etTitle(36))
                    .foregroundStyle(Color.etNavy)
                Text("Dieci minuti al giorno per allenare il tuo inglese: parole, ascolto e shadowing.")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.etMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(spacing: 10) {
                Text("Prima facciamo un breve test: 12 domande, circa 3 minuti.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
                    .multilineTextAlignment(.center)
                Button("Inizia il test", action: onStart)
                    .buttonStyle(PrimaryButtonStyle(background: .etNavy))
            }
        }
        .padding(24)
    }
}

struct PlacementTestView: View {
    @Binding var engine: PlacementEngine
    let onFinish: () -> Void

    @State private var question: SampleContent.PlacementQuestion?
    @State private var options: [String] = []
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                ProgressView(value: engine.progress)
                    .tint(.etNavy)
                Text("\(min(engine.results.count + 1, engine.totalQuestions))/\(engine.totalQuestions)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.etMuted)
            }
            Chip(text: "TEST DI LIVELLO")
            if let question {
                Text(question.prompt)
                    .font(.etTitle(28))
                    .foregroundStyle(Color.etInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Scegli la risposta corretta.")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.etMuted)
                VStack(spacing: 10) {
                    ForEach(options, id: \.self) { option in
                        OptionButton(text: option, state: selected == option ? .selected : .idle) {
                            selected = option
                        }
                    }
                }
            }
            Spacer()
            Button("Avanti") { next() }
                .buttonStyle(PrimaryButtonStyle(background: selected == nil ? .etLine : .etInk,
                                                foreground: selected == nil ? .etMuted : .white))
                .disabled(selected == nil)
        }
        .padding(20)
        .onAppear(perform: load)
    }

    private func load() {
        question = engine.nextQuestion()
        options = question?.options.shuffled() ?? []
        selected = nil
    }

    private func next() {
        guard let question, let selected else { return }
        engine.answer(question, chosen: selected)
        if engine.isFinished { onFinish() } else { load() }
    }
}

struct PlacementResultView: View {
    let level: CEFRLevel
    let weakAreas: [String]
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Text("Il tuo treno parte da")
                .font(.system(size: 17))
                .foregroundStyle(Color.etMuted)
            VStack(alignment: .leading, spacing: 8) {
                Text(level.city)
                    .font(.etTitle(44))
                Text("Livello \(level.code) · \(level.name)")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.etNavySoft)
            }
            .foregroundStyle(.white)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(.etNavy, radius: 24)

            if !weakAreas.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Su cosa lavoreremo")
                        .font(.etTitle(18))
                    ForEach(weakAreas, id: \.self) { area in
                        Label(area, systemImage: "target")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.etMuted)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            Text("Il livello si aggiorna da solo man mano che ti alleni.")
                .font(.system(size: 14))
                .foregroundStyle(Color.etMuted)
            Spacer()
            Button("Continua", action: onContinue)
                .buttonStyle(PrimaryButtonStyle(background: .etNavy))
        }
        .padding(20)
    }
}

struct NotificationSetupView: View {
    @Bindable var profile: UserProfile
    let onDone: (Bool) -> Void
    @State private var time = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Image(systemName: "bell.badge")
                .font(.system(size: 44))
                .foregroundStyle(Color.etRed)
                .accessibilityHidden(true)
            Text("La parola del giorno")
                .font(.etTitle(30))
                .foregroundStyle(Color.etNavy)
            Text("Ogni giorno ti mandiamo una parola nuova del tuo livello, con esempio e pronuncia. Tieni premuta la notifica per ascoltarla o esercitarti.")
                .font(.system(size: 16))
                .foregroundStyle(Color.etMuted)
            DatePicker("A che ora?", selection: $time, displayedComponents: .hourAndMinute)
                .font(.system(size: 17, weight: .semibold))
                .padding(16)
                .card()
            Spacer()
            Button("Attiva le notifiche") {
                saveTime()
                Task {
                    let granted = await NotificationManager.shared.requestAuthorization()
                    onDone(granted)
                }
            }
            .buttonStyle(PrimaryButtonStyle(background: .etNavy))
            Button("Più tardi") {
                saveTime()
                onDone(false)
            }
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(20)
        .onAppear {
            time = Calendar.current.date(bySettingHour: profile.notificationHour,
                                         minute: profile.notificationMinute, second: 0, of: .now) ?? .now
        }
    }

    private func saveTime() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        profile.notificationHour = components.hour ?? 8
        profile.notificationMinute = components.minute ?? 30
    }
}
