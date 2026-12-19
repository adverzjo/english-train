# English Train – MVP per iPhone

App SwiftUI per iOS 26 per imparare l'inglese: test di livello, parola del giorno con notifica, esercizi di lessico con ripetizione dilazionata, ascolto con video YouTube e shadowing con il microfono.

## Come aprirla

1. Apri `EnglishTrain.xcodeproj` con **Xcode 26**.
2. Seleziona il target **EnglishTrain** → *Signing & Capabilities* → scegli il tuo Team.
3. Se vuoi, cambia il Bundle Identifier (`com.adverzjo.englishtrain`).
4. Avvia su un iPhone vero: microfono, riconoscimento vocale e notifiche funzionano meglio che nel simulatore.

Il progetto usa una cartella sincronizzata: ogni file che aggiungi dentro `EnglishTrain/` entra da solo nel target.

Se Xcode non apre il progetto, crea un nuovo progetto iOS “App” (SwiftUI, SwiftData disattivato) chiamato EnglishTrain e trascinaci dentro la cartella `EnglishTrain/`. Poi aggiungi nelle impostazioni del target le due voci di Info: *Privacy – Microphone Usage Description* e *Privacy – Speech Recognition Usage Description*.

## Da dove arrivano i contenuti (in automatico)

| Contenuto | Fonte | Serve una chiave? |
|---|---|---|
| Pronuncia delle parole | Free Dictionary API → registrazioni reali da Wikimedia Commons, preferendo l'accento UK | No |
| Frasi dello shadowing | Tatoeba: frasi registrate da persone reali, con traduzione italiana, della lunghezza giusta per il livello e, se possibile, con le parole che stai studiando | No |
| Video dell'ascolto | YouTube Data API: video incorporabili, con sottotitoli, di durata media, cercati per livello | Sì |
| Domande sul video | Gemini guarda il video dall'URL e scrive 3–5 domande con il secondo esatto della risposta e il livello stimato; i video non adatti vengono scartati | Sì |

Il video del giorno e le sue domande restano in memoria per tutta la giornata, e un video già usato non torna. Se sei offline, lo shadowing usa alcune frasi di riserva senza audio.

## Le due chiavi per i video

Aggiungile come segreti del repository (`GEMINI_API_KEY` e `YOUTUBE_API_KEY`): il workflow le inserisce nell'app durante la build. Dove trovarle:

1. **Gemini**: su aistudio.google.com → *Get API key*.
2. **YouTube Data API v3**: su console.cloud.google.com crea un progetto, attiva *YouTube Data API v3*, poi *Credenziali → Crea chiave API*. Limitala alle app iOS con il tuo Bundle ID.

Per provare l'app vanno bene lì. Prima di pubblicarla sullo store spostale su un backend, oppure usa Firebase AI Logic con App Check, perché una chiave dentro l'app si può estrarre.

## Licenze da mostrare

- Le registrazioni di Tatoeba e Wikimedia hanno licenze Creative Commons diverse: l'app mostra autore e licenza sotto ogni audio. Usa solo l'audio che l'autore permette di riutilizzare.
- I video restano su YouTube e vengono riprodotti con il player ufficiale.
- L'origine del player YouTube in `YouTubePlayerView` è `https://englishtrain.app`: mettici il dominio del tuo sito quando ce l'hai.

## Correzione delle frasi scritte

Le schermate parlano con il protocollo `AIService` (`Services/AIService.swift`). Oggi usa `LocalFeedbackService`, che lavora sul telefono; per passare a Gemini imposta `AIConfig.backendURL` con un endpoint `POST /feedback` che risponde `{ "isCorrect": true, "message": "...", "suggestion": null }`.

## Icona

L'icona in `Assets.xcassets/AppIcon.appiconset` è l'immagine di riferimento, ritagliata e senza trasparenza. Prima di pubblicare sullo store va sostituita con la versione semplificata e vettoriale.

## TestFlight con GitHub Actions (come per Quieta)

1. Nel repository vai su **Settings → Secrets and variables → Actions** e aggiungi gli stessi segreti di quieta-ios:
   `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_API_KEY_P8`, `DISTRIBUTION_CERTIFICATE_P12`, `DISTRIBUTION_CERTIFICATE_PASSWORD`.
2. Vai su **Actions → Release to TestFlight → Run workflow**.
3. Dopo l'elaborazione di Apple, l'app compare nell'app TestFlight sull'iPhone.

Il profilo di distribuzione per `com.adverzjo.englishtrain` viene creato da solo. A ogni push parte anche **App build (simulator)**, un controllo che il codice compili.

Codemagic (`codemagic.yaml`) resta come alternativa.

## TestFlight (con l'Apple Developer Program)

1. Iscriviti all'Apple Developer Program su developer.apple.com.
2. Su developer.apple.com → Certificates, IDs & Profiles → Identifiers registra il Bundle ID `com.adverzjo.englishtrain`.
3. Su App Store Connect → App → **+ Nuova app**: nome English Train, Bundle ID `com.adverzjo.englishtrain`. In *Informazioni app* copia l'**Apple ID** numerico.
4. App Store Connect → Utenti e accessi → Integrazioni → App Store Connect API → **+**, accesso *App Manager*. Scarica il file .p8 (si scarica una volta sola) e annota Issuer ID e Key ID.
5. Codemagic → Team settings → Team integrations → Developer Portal → Manage keys → **Add key**: nome `English Train API key`, Issuer ID, Key ID e file .p8.
6. In `codemagic.yaml` l'Apple ID numerico dell'app è già impostato (6849572671).
7. Avvia il workflow **iOS – TestFlight**. A fine build l'app arriva su TestFlight; installa l'app TestFlight sull'iPhone e aprila da lì.
