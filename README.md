# English Train – MVP per iPhone

App SwiftUI per iOS 26 per imparare l'inglese: test di livello, parola del giorno con notifica, esercizi di lessico con ripetizione dilazionata, ascolto con video NASA e Wikimedia Commons e shadowing con il microfono.

## Come aprirla

1. Apri `EnglishTrain.xcodeproj` con **Xcode 26**.
2. Seleziona il target **EnglishTrain** → *Signing & Capabilities* → scegli il tuo Team.
3. Se vuoi, cambia il Bundle Identifier (`com.adverzjo.englishtrain`).
4. Avvia su un iPhone vero: microfono, riconoscimento vocale e notifiche funzionano meglio che nel simulatore.

Il progetto usa una cartella sincronizzata: ogni file che aggiungi dentro `EnglishTrain/` entra da solo nel target.

Se Xcode non apre il progetto, crea un nuovo progetto iOS “App” (SwiftUI, SwiftData disattivato) chiamato EnglishTrain e trascinaci dentro la cartella `EnglishTrain/`. Poi aggiungi nelle impostazioni del target le due voci di Info: *Privacy – Microphone Usage Description* e *Privacy – Speech Recognition Usage Description*.

## Da dove arrivano i contenuti

| Contenuto | Fonte | Chiavi? |
|---|---|---|
| Ascolto del giorno (video in 6 fasi) | NASA Image and Video Library e Wikimedia Commons, video con sottotitoli e licenza libera | No |
| Pronuncia delle parole | Free Dictionary API e Wikimedia Commons (registrazioni reali) | No |
| Shadowing e "Completa il testo" | Tatoeba: frasi registrate da persone reali, con traduzione italiana | No |

### Come si aggiungono gli ascolti

1. **Actions → Fetch listening candidates → Run workflow**: raccoglie gli spezzoni candidati (1–2,5 minuti) con trascrizione, velocità e livello stimato in `content/candidates/`.
2. Dagli spezzoni scelti si scrivono gli esercizi (parole chiave, domanda generale, domande di dettaglio, frasi da completare, frasi per lo shadowing) in `EnglishTrain/Content/clips.json`.
3. Alla build successiva entrano nell'app. Ogni giorno l'app propone lo spezzone del tuo livello, uguale per tutti gli utenti di quel livello.

## Licenze da mostrare

- Le registrazioni di Tatoeba e Wikimedia hanno licenze Creative Commons diverse: l'app mostra autore e licenza sotto ogni audio. Usa solo l'audio che l'autore permette di riutilizzare.
- I video NASA sono in genere di pubblico dominio; quelli di Wikimedia Commons hanno licenze libere (CC BY, CC BY-SA, CC0): l'app mostra autore e licenza in fondo alla trascrizione.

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


## Lezioni di ascolto automatiche

Ogni notte il workflow **Nightly lessons** (`.github/workflows/lessons-nightly.yml`):

1. cerca nuovi video con sottotitoli su NASA, Wikimedia Commons e Internet Archive (`tools/fetch_candidates.py`, pool in `content/candidates/pool.json`, i video già visti non si ricontrollano);
2. scrive le lezioni con modelli AI gratuiti (`tools/generate_lessons.py`): segreti `GROQ_API_KEY` (console.groq.com) e/o `GEMINI_API_KEY` (aistudio.google.com), che restano su GitHub. Per A1–B1 usa gruppi di frasi registrate su Tatoeba; una lezione su quattro è sui "modi di fare" dei madrelingua (cultura, modi di dire, significati nascosti);
3. salva le lezioni in `content/lessons/<LIVELLO>/` e aggiorna `content/lessons/manifest.json`.

L'app scarica il manifest da raw.githubusercontent.com, prende i file nuovi del tuo livello e di quelli vicini, e non ripropone mai come nuova una lezione già fatta (finisce in "Da ripassare").
