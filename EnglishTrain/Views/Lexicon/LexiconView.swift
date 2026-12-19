import SwiftUI
import SwiftData

/// Le parole incontrate: da ripassare, in studio, già imparate.
struct LexiconView: View {
    @Bindable var profile: UserProfile
    @Binding var screen: ActiveScreen?
    @Query(sort: \Word.term) private var words: [Word]

    private var due: [Word] { words.filter { $0.isDue && !$0.isKnown } }
    private var learning: [Word] { words.filter { $0.introducedAt != nil && !$0.isDue && !$0.isKnown } }
    private var known: [Word] { words.filter(\.isKnown) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        screen = .fillBlank
                    } label: {
                        Label(due.isEmpty ? "Allenati con le parole del tuo livello" : "Ripassa \(due.count) parole adesso",
                              systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.etNavy)
                    }
                    .listRowBackground(Color.white)
                }
                wordSection("Da ripassare oggi", due, empty: "Nessuna parola da ripassare: ottimo!")
                wordSection("In studio", learning, empty: "Le parole che incontri negli esercizi finiscono qui.")
                wordSection("Imparate", known, empty: "Ancora nessuna: segna “La so già” quando una parola è tua.")
            }
            .scrollContentBackground(.hidden)
            .background(Color.etCream)
            .navigationTitle("Lessico")
        }
    }

    @ViewBuilder
    private func wordSection(_ title: String, _ list: [Word], empty: String) -> some View {
        Section(title) {
            if list.isEmpty {
                Text(empty)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.etMuted)
                    .listRowBackground(Color.white)
            } else {
                ForEach(list) { word in
                    Button {
                        screen = .word(word.term, autoplay: false)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(word.term)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Color.etInk)
                                Text(word.meaning)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.etMuted)
                            }
                            Spacer()
                            Chip(text: word.level.code)
                        }
                    }
                    .listRowBackground(Color.white)
                }
            }
        }
    }
}
