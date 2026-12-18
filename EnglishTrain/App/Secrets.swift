import Foundation

/// Chiavi per i contenuti dinamici dell'ascolto (video YouTube + domande generate da Gemini).
/// Pronuncia delle parole e frasi dello shadowing funzionano anche senza chiavi.
///
/// ATTENZIONE: per i test va bene tenerle qui, ma una chiave dentro l'app si può estrarre.
/// Prima di pubblicare sullo store spostale su un backend (o su Firebase AI Logic con App Check).
enum Secrets {
    /// Chiave Gemini: aistudio.google.com → Get API key.
    static let geminiAPIKey = ""
    /// Chiave YouTube Data API v3: console.cloud.google.com → API e servizi → Credenziali.
    /// Limitala al Bundle ID dell'app.
    static let youtubeAPIKey = ""
    /// Modello Gemini usato per analizzare i video.
    static let geminiModel = "gemini-3.5-flash"

    static var hasListeningKeys: Bool { !geminiAPIKey.isEmpty && !youtubeAPIKey.isEmpty }
}
