import Foundation
import SwiftData

/// Vocabolario e test di partenza. Audio e video arrivano online (vedi ContentServices.swift).
enum SampleContent {

    struct WordSeed {
        let term, phonetic, pos, meaning, example, translation: String
        let level: CEFRLevel
        func make() -> Word {
            Word(term: term, phonetic: phonetic, partOfSpeech: pos, meaning: meaning,
                 example: example, exampleTranslation: translation, level: level)
        }
    }

    static let words: [WordSeed] = [
        // A1
        .init(term: "busy", phonetic: "/ˈbɪzi/", pos: "aggettivo", meaning: "occupato, impegnato",
              example: "I am busy today.", translation: "Oggi sono impegnato.", level: .a1),
        .init(term: "cheap", phonetic: "/tʃiːp/", pos: "aggettivo", meaning: "economico",
              example: "This shirt is very cheap.", translation: "Questa camicia è molto economica.", level: .a1),
        .init(term: "late", phonetic: "/leɪt/", pos: "aggettivo", meaning: "in ritardo, tardi",
              example: "Sorry, I am late.", translation: "Scusa, sono in ritardo.", level: .a1),
        .init(term: "kitchen", phonetic: "/ˈkɪtʃɪn/", pos: "sostantivo", meaning: "cucina",
              example: "The kitchen is small.", translation: "La cucina è piccola.", level: .a1),
        // A2
        .init(term: "borrow", phonetic: "/ˈbɒrəʊ/", pos: "verbo", meaning: "prendere in prestito",
              example: "Can I borrow your pen?", translation: "Posso prendere in prestito la tua penna?", level: .a2),
        .init(term: "journey", phonetic: "/ˈdʒɜːni/", pos: "sostantivo", meaning: "viaggio, tragitto",
              example: "The journey takes two hours.", translation: "Il viaggio dura due ore.", level: .a2),
        .init(term: "crowded", phonetic: "/ˈkraʊdɪd/", pos: "aggettivo", meaning: "affollato",
              example: "The train was very crowded.", translation: "Il treno era molto affollato.", level: .a2),
        .init(term: "luggage", phonetic: "/ˈlʌɡɪdʒ/", pos: "sostantivo", meaning: "bagagli",
              example: "Don't forget your luggage.", translation: "Non dimenticare i bagagli.", level: .a2),
        // B1
        .init(term: "thrive", phonetic: "/θraɪv/", pos: "verbo", meaning: "prosperare, crescere rigogliosi",
              example: "Plants thrive in sunlight.", translation: "Le piante crescono rigogliose alla luce del sole.", level: .b1),
        .init(term: "improve", phonetic: "/ɪmˈpruːv/", pos: "verbo", meaning: "migliorare",
              example: "I want to improve my English.", translation: "Voglio migliorare il mio inglese.", level: .b1),
        .init(term: "reliable", phonetic: "/rɪˈlaɪəbl/", pos: "aggettivo", meaning: "affidabile",
              example: "She is a reliable friend.", translation: "È un'amica affidabile.", level: .b1),
        .init(term: "achieve", phonetic: "/əˈtʃiːv/", pos: "verbo", meaning: "raggiungere, ottenere",
              example: "You can achieve your goals.", translation: "Puoi raggiungere i tuoi obiettivi.", level: .b1),
        // B2
        .init(term: "overwhelming", phonetic: "/ˌəʊvəˈwelmɪŋ/", pos: "aggettivo", meaning: "travolgente, schiacciante",
              example: "The response was overwhelming.", translation: "La risposta è stata travolgente.", level: .b2),
        .init(term: "thorough", phonetic: "/ˈθʌrə/", pos: "aggettivo", meaning: "accurato, minuzioso",
              example: "The doctor did a thorough check.", translation: "Il medico ha fatto un controllo accurato.", level: .b2),
        .init(term: "cope", phonetic: "/kəʊp/", pos: "verbo", meaning: "farcela, gestire",
              example: "She can cope with stress.", translation: "Riesce a gestire lo stress.", level: .b2),
        .init(term: "reluctant", phonetic: "/rɪˈlʌktənt/", pos: "aggettivo", meaning: "riluttante",
              example: "He was reluctant to leave.", translation: "Era riluttante ad andarsene.", level: .b2),
        // C1
        .init(term: "meticulous", phonetic: "/məˈtɪkjələs/", pos: "aggettivo", meaning: "meticoloso",
              example: "He is meticulous about details.", translation: "È meticoloso nei dettagli.", level: .c1),
        .init(term: "undermine", phonetic: "/ˌʌndəˈmaɪn/", pos: "verbo", meaning: "minare, indebolire",
              example: "Lies undermine trust.", translation: "Le bugie minano la fiducia.", level: .c1),
        .init(term: "pervasive", phonetic: "/pəˈveɪsɪv/", pos: "aggettivo", meaning: "pervasivo, diffuso ovunque",
              example: "Technology is pervasive in modern life.", translation: "La tecnologia è ovunque nella vita moderna.", level: .c1),
        .init(term: "daunting", phonetic: "/ˈdɔːntɪŋ/", pos: "aggettivo", meaning: "scoraggiante, impegnativo",
              example: "The task seemed daunting at first.", translation: "All'inizio il compito sembrava scoraggiante.", level: .c1),
        // C2
        .init(term: "ubiquitous", phonetic: "/juːˈbɪkwɪtəs/", pos: "aggettivo", meaning: "onnipresente",
              example: "Smartphones are ubiquitous today.", translation: "Oggi gli smartphone sono onnipresenti.", level: .c2),
        .init(term: "serendipity", phonetic: "/ˌserənˈdɪpəti/", pos: "sostantivo", meaning: "fortuna inaspettata",
              example: "Meeting her was pure serendipity.", translation: "Incontrarla è stata pura fortuna.", level: .c2),
        .init(term: "quintessential", phonetic: "/ˌkwɪntɪˈsenʃl/", pos: "aggettivo", meaning: "per eccellenza, tipico",
              example: "Tea is the quintessential British drink.", translation: "Il tè è la bevanda britannica per eccellenza.", level: .c2),
        .init(term: "obfuscate", phonetic: "/ˈɒbfʌskeɪt/", pos: "verbo", meaning: "offuscare, rendere poco chiaro",
              example: "Politicians often obfuscate the truth.", translation: "I politici spesso offuscano la verità.", level: .c2)
    ]

    // MARK: Test di piazzamento

    struct PlacementQuestion: Identifiable {
        let id = UUID()
        let level: CEFRLevel
        let area: String
        let prompt: String
        let options: [String]
        let correctIndex: Int
    }

    static let placement: [PlacementQuestion] = [
        .init(level: .a1, area: "Grammatica di base", prompt: "She ___ a teacher.", options: ["is", "are", "am", "be"], correctIndex: 0),
        .init(level: .a1, area: "Presente semplice", prompt: "I ___ coffee every morning.", options: ["drink", "drinks", "drinking", "am drink"], correctIndex: 0),
        .init(level: .a1, area: "Grammatica di base", prompt: "Where ___ you from?", options: ["are", "is", "do", "does"], correctIndex: 0),
        .init(level: .a2, area: "Tempi passati", prompt: "Yesterday we ___ to the cinema.", options: ["went", "go", "gone", "going"], correctIndex: 0),
        .init(level: .a2, area: "Quantificatori", prompt: "There isn't ___ milk in the fridge.", options: ["any", "some", "many", "a"], correctIndex: 0),
        .init(level: .a2, area: "Comparativi", prompt: "This book is ___ than that one.", options: ["more interesting", "most interesting", "interestinger", "the more interesting"], correctIndex: 0),
        .init(level: .b1, area: "Periodo ipotetico", prompt: "If it rains tomorrow, we ___ at home.", options: ["will stay", "would stay", "stayed", "stay will"], correctIndex: 0),
        .init(level: .b1, area: "Preposizioni", prompt: "I've lived here ___ 2015.", options: ["since", "for", "from", "during"], correctIndex: 0),
        .init(level: .b1, area: "Phrasal verbs", prompt: "Can you ___ my cat while I'm away?", options: ["look after", "look for", "look up", "look into"], correctIndex: 0),
        .init(level: .b2, area: "Tempi passati", prompt: "By the time we arrived, the film ___.", options: ["had already started", "has already started", "already started", "was already starting"], correctIndex: 0),
        .init(level: .b2, area: "Gerundio e infinito", prompt: "She suggested ___ a taxi.", options: ["taking", "to take", "take", "that taking"], correctIndex: 0),
        .init(level: .b2, area: "Phrasal verbs", prompt: "The meeting was ___ because the manager was ill.", options: ["called off", "called up", "called in", "called out"], correctIndex: 0),
        .init(level: .c1, area: "Inversione", prompt: "Hardly ___ the house when it started to rain.", options: ["had I left", "I had left", "did I leave", "I left"], correctIndex: 0),
        .init(level: .c1, area: "Lessico avanzato", prompt: "His explanation was so ___ that nobody understood it.", options: ["convoluted", "concise", "candid", "coherent"], correctIndex: 0),
        .init(level: .c1, area: "Congiuntivo e would rather", prompt: "I'd rather you ___ smoke in here.", options: ["didn't", "don't", "won't", "not"], correctIndex: 0),
        .init(level: .c2, area: "Lessico avanzato", prompt: "The minister's speech was full of ___ promises that nobody believed.", options: ["hollow", "hallowed", "harrowed", "hollowed"], correctIndex: 0),
        .init(level: .c2, area: "Inversione", prompt: "Not until the results were published ___ the scale of the problem.", options: ["did we realise", "we realised", "had we realise", "we did realise"], correctIndex: 0),
        .init(level: .c2, area: "Lessico avanzato", prompt: "She has a ___ for languages: she picked up Japanese in a year.", options: ["flair", "flare", "flavour", "fluke"], correctIndex: 0),
        .init(level: .b2, area: "Congiuntivo e wish", prompt: "I wish I ___ more time to study.", options: ["had", "have", "would have", "having"], correctIndex: 0),
        .init(level: .b2, area: "Gerundio e infinito", prompt: "He denied ___ the window.", options: ["breaking", "to break", "break", "that broke"], correctIndex: 0),
        .init(level: .c1, area: "Periodo ipotetico", prompt: "Had I known about the delay, I ___ earlier.", options: ["would have left", "would leave", "had left", "will leave"], correctIndex: 0),
        .init(level: .c1, area: "Congiuntivo e would rather", prompt: "It's high time we ___ a decision.", options: ["made", "make", "will make", "have made"], correctIndex: 0),
        .init(level: .c2, area: "Lessico avanzato", prompt: "The negotiations reached an ___ and were suspended.", options: ["impasse", "impulse", "impetus", "implant"], correctIndex: 0),
        .init(level: .c2, area: "Inversione", prompt: "Scarcely ___ the stage when the lights went out.", options: ["had she stepped onto", "she had stepped onto", "did she stepped onto", "she stepped onto"], correctIndex: 0)
    ]

    // MARK: Shadowing (frasi di riserva, se Tatoeba non risponde)

    struct ShadowingSentence: Identifiable {
        let id = UUID()
        let text: String
        let translation: String
        let level: CEFRLevel
        let source: String
        let accent: String
        /// Audio di una persona reale (Tatoeba). nil = frase di riserva senza audio, usata solo offline.
        let audioURL: URL?
        /// Autore e licenza dell'audio, da mostrare sotto la frase.
        let credit: String?
    }

    static let shadowing: [ShadowingSentence] = [
        .init(text: "I usually take the train to work.", translation: "Di solito prendo il treno per andare al lavoro.", level: .a1, source: "VOA", accent: "US", audioURL: nil, credit: nil),
        .init(text: "Could you tell me where the station is?", translation: "Potrebbe dirmi dov'è la stazione?", level: .a2, source: "Common Voice", accent: "UK", audioURL: nil, credit: nil),
        .init(text: "Small businesses can thrive in a busy city.", translation: "Le piccole imprese possono prosperare in una città vivace.", level: .b1, source: "VOA", accent: "US", audioURL: nil, credit: nil),
        .init(text: "The weather in London changes very quickly.", translation: "Il tempo a Londra cambia molto in fretta.", level: .b1, source: "Common Voice", accent: "UK", audioURL: nil, credit: nil),
        .init(text: "She has been learning English for three years.", translation: "Studia inglese da tre anni.", level: .b1, source: "VOA", accent: "US", audioURL: nil, credit: nil),
        .init(text: "It is not about winning, it is about taking part.", translation: "Non conta vincere, conta partecipare.", level: .b2, source: "Common Voice", accent: "UK", audioURL: nil, credit: nil),
        .init(text: "Despite the rain, the streets were surprisingly crowded.", translation: "Nonostante la pioggia, le strade erano sorprendentemente affollate.", level: .b2, source: "LibriVox", accent: "UK", audioURL: nil, credit: nil)
    ]

    // MARK: Ascolto (video YouTube, scelto e analizzato da ListeningProvider)

    struct ListeningQuestion: Identifiable {
        let id = UUID()
        let prompt: String
        let translation: String
        let options: [String]
        let correctIndex: Int
        /// Secondo del video in cui si trova la risposta.
        let timestamp: Double
    }

    struct ListeningItem: Identifiable {
        let id = UUID()
        let title: String
        let youtubeID: String
        let level: CEFRLevel
        let accent: String
        let topic: String
        let questions: [ListeningQuestion]
        /// Pezzo di trascrizione per l'esercizio "Completa il testo".
        var transcript: [ClozeLine] = []
    }
}

enum SeedData {
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        let wordCount = (try? context.fetchCount(FetchDescriptor<Word>())) ?? 0
        if wordCount == 0 {
            SampleContent.words.forEach { context.insert($0.make()) }
        }
        let profileCount = (try? context.fetchCount(FetchDescriptor<UserProfile>())) ?? 0
        if profileCount == 0 {
            context.insert(UserProfile())
        }
        try? context.save()
    }
}
