#!/usr/bin/env python3
"""Trasforma i candidati in lezioni di ascolto complete, con modelli AI gratuiti (Groq, Gemini).

- B1–C2: spezzoni NASA / Wikimedia Commons / Internet Archive da content/candidates/pool.json.
- A1–B1: gruppi di 8 frasi registrate da persone reali su Tatoeba, su un tema.

Per ogni lezione il modello scrive parole chiave, domande, traduzioni e sceglie le frasi
per i buchi e lo shadowing. Lo script controlla tutto e scarta le lezioni che non tornano.
Le lezioni già fatte sono in content/lessons/index.json e non vengono mai rigenerate.

Uscita: content/lessons/<LIVELLO>/<data>-<run>.json e content/lessons/manifest.json,
che l'app scarica da raw.githubusercontent.com.

Uso (in GitHub Actions, con le chiavi salvate nei segreti del repo):
  GROQ_API_KEY=... GEMINI_API_KEY=... python3 tools/generate_lessons.py --max 1000
"""
import argparse
import datetime as dt
import hashlib
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from textfix import fix_case

# Servizi gratuiti (senza carta), compatibili con l'API di OpenAI. Si usano quelli di cui c'è la chiave
# nei segreti del repo. Ogni modello ha la sua quota giornaliera: finita una, si passa al successivo.
# I nomi che non esistono (più) vengono saltati da soli.
PROVIDERS = [
    ("groq", "https://api.groq.com/openai/v1/chat/completions", "GROQ_API_KEY",
     ["openai/gpt-oss-120b", "qwen/qwen3-32b", "meta-llama/llama-4-maverick-17b-128e-instruct",
      "openai/gpt-oss-20b", "meta-llama/llama-4-scout-17b-16e-instruct"]),
    ("gemini", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "GEMINI_API_KEY",
     ["gemini-flash-latest", "gemini-flash-lite-latest"]),
]
LEVELS = ["A1", "A2", "B1", "B2", "C1", "C2"]
THEMES = ["tecnologia", "scienza", "business", "carriera", "quotidiano"]
USER_AGENT = "EnglishTrainContentBot/0.2 (https://github.com/adverzjo/english-train)"

# Temi per le lezioni di frasi (Tatoeba). La parola guida la ricerca, il tema va in app.
TATOEBA_TOPICS = {
    "quotidiano": ["family", "mother", "father", "brother", "friend", "house", "room", "kitchen", "breakfast", "dinner",
                   "food", "coffee", "tea", "water", "bread", "shop", "money", "price", "clothes", "shoes", "weather",
                   "rain", "snow", "cold", "hot", "morning", "night", "weekend", "birthday", "party", "music", "book",
                   "film", "television", "phone", "car", "bus", "train", "station", "airport", "hotel", "holiday",
                   "beach", "city", "street", "park", "dog", "cat", "garden", "doctor", "hospital", "tired", "happy",
                   "sad", "hungry", "sleep", "clean", "cook", "walk", "swim", "football", "game", "school", "teacher",
                   "student", "lesson", "homework", "English", "language", "letter", "question", "answer", "time",
                   "late", "early", "tomorrow", "yesterday", "help", "love", "wedding", "child", "baby", "neighbor"],
    "carriera": ["work", "job", "office", "boss", "meeting", "colleague", "salary", "interview", "company", "busy",
                 "project", "deadline", "email", "computer", "report", "career", "team"],
    "business": ["business", "customer", "sell", "buy", "market", "bank", "contract", "price", "order", "bill"],
    "tecnologia": ["computer", "internet", "phone", "program", "machine", "robot", "website", "password", "software"],
    "scienza": ["science", "earth", "sun", "moon", "star", "planet", "animal", "tree", "sea", "river", "mountain"],
}
TATOEBA_WORDS = {"A1": "3-6", "A2": "5-8", "B1": "7-11"}


# ---------- Utilità ----------

def http_json(url, payload=None, headers=None, timeout=90):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(url, data=data, method="POST" if data is not None else "GET",
                                 headers={"User-Agent": USER_AGENT, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        body = r.read().decode("utf-8", "replace")
    try:
        return json.loads(body)
    except json.JSONDecodeError:
        raise json.JSONDecodeError(f"risposta HTTP non JSON: {body[:200]!r}", body, 0)


def load(path, default):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    return default


def save(path, data, compact=False):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        if compact:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        else:
            json.dump(data, f, ensure_ascii=False, indent=1)


def stable_shuffle(options, seed):
    rnd = random.Random(int(hashlib.sha1(seed.encode()).hexdigest()[:8], 16))
    out = options[:]
    rnd.shuffle(out)
    return out


def parse_json_object(text):
    """Accetta anche JSON dentro ```json ... ``` o con testo prima e dopo."""
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S).strip()
    text = re.sub(r"^```(?:json)?\s*|\s*```$", "", text)
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        a, b = text.find("{"), text.rfind("}")
        if a >= 0 and b > a:
            try:
                return json.loads(text[a:b + 1])
            except json.JSONDecodeError:
                return None
    return None


class OutOfQuota(Exception):
    pass


def list_models(endpoint, key):
    """Chiede al servizio quali modelli ci sono oggi (i nomi cambiano spesso)."""
    url = endpoint.rsplit("/chat/completions", 1)[0] + "/models"
    try:
        req = urllib.request.Request(url, headers={"Authorization": f"Bearer {key}", "User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=30) as r:
            data = json.loads(r.read().decode("utf-8"))
        return [str(m.get("id", "")).removeprefix("models/") for m in data.get("data", []) if m.get("id")]
    except Exception as e:
        print(f"Elenco modelli non disponibile ({url}): {e}", file=sys.stderr)
        return []


def usable_chat_model(model):
    m = model.lower()
    banned = ("whisper", "guard", "tts", "embed", "playai", "orpheus", "image", "vision", "live", "audio",
              "compound", "aqa", "imagen", "veo", "lyria", "robotics", "computer-use", "native", "distil")
    return not any(b in m for b in banned)


class Generator:
    def __init__(self):
        self.models = []  # (servizio, endpoint, chiave, modello)
        for name, endpoint, env, models in PROVIDERS:
            key = os.environ.get(env, "").strip()
            if key:
                available = list_models(endpoint, key)
                chosen = [m for m in models if not available or m in available]
                chosen += [m for m in available if m not in chosen and usable_chat_model(m)]
                print(f"{name}: modelli usati {chosen}")
                self.models += [(name, endpoint, key, m) for m in chosen]
        self.no_json_mode = set()
        self.no_reasoning_params = set()
        self.calls = 0
        self.last_model = None

    def ask(self, system, user):
        while self.models:
            provider, endpoint, key, model = self.models[0]
            payload = {
                "model": model, "temperature": 0.4, "max_tokens": 4000,
                "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
            }
            if model not in self.no_json_mode:
                payload["response_format"] = {"type": "json_object"}
            if model not in self.no_reasoning_params:
                if "gpt-oss" in model:
                    payload["reasoning_effort"] = "low"
                if model.startswith("qwen/"):
                    payload["reasoning_format"] = "hidden"
            try:
                res = http_json(endpoint, payload, {"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
                self.calls += 1
                self.last_model = model
                text = res["choices"][0]["message"].get("content") or ""
                parsed = parse_json_object(text)
                if parsed is None:
                    print(f"{model}: risposta non JSON: {text[:200]!r}", file=sys.stderr)
                return parsed
            except urllib.error.HTTPError as e:
                body = e.read().decode("utf-8", "replace")[:400]
                if e.code == 429:
                    wait = int(float(e.headers.get("retry-after") or 0))
                    if 0 < wait <= 90:  # limite al minuto: aspetto e riprovo
                        time.sleep(wait + 1)
                        continue
                    print(f"{provider} {model}: quota finita ({body[:160]})", file=sys.stderr)
                    self.models.pop(0)
                    continue
                if e.code == 400 and "response_format" in body and model not in self.no_json_mode:
                    self.no_json_mode.add(model)  # il modello non supporta la modalità JSON: riprovo senza
                    continue
                if e.code == 400 and "reasoning" in body and model not in self.no_reasoning_params:
                    self.no_reasoning_params.add(model)  # parametro non accettato: riprovo senza
                    continue
                if e.code in (400, 422) and "json_validate_failed" in body:
                    return None
                if e.code in (401, 403, 404) or (e.code == 400 and ("model" in body and ("not" in body or "decommissioned" in body))):
                    print(f"{provider} {model}: non disponibile ({e.code}): {body[:200]}", file=sys.stderr)
                    self.models.pop(0)
                    continue
                print(f"{provider} {model}: errore {e.code}: {body[:200]}", file=sys.stderr)
                time.sleep(5)
                return None
            except (json.JSONDecodeError, KeyError, IndexError, urllib.error.URLError, TimeoutError) as e:
                print(f"{provider} {model}: risposta non valida: {e}", file=sys.stderr)
                time.sleep(5)
                return None
        raise OutOfQuota()


SYSTEM = """You write listening exercises for an iPhone app that teaches English to Italian speakers.
You receive a numbered transcript of real spoken English and the learner's CEFR level.
Answer ONLY with a JSON object, with exactly these keys:
{
 "title": "short English title for the lesson (max 8 words)",
 "theme": one of "tecnologia", "scienza", "business", "carriera", "quotidiano",
 "level": the CEFR level that best fits the transcript ("A1".."C2"),
 "keywords": 6 objects {"term": a word, phrasal verb, idiom or collocation that appears in the transcript,
             "meaning": its meaning in Italian (short), "example": a NEW short English example sentence},
 "gist": {"prompt": a question in English about the main idea, "translation": the question in Italian,
          "correct": the right answer, "wrong": [2 plausible wrong answers]},
 "questions": 3 objects {"prompt", "translation", "correct", "wrong": [2], "lines": [first, last]}
              about specific details; "lines" are the transcript line numbers that contain the answer,
 "translations": [one natural Italian translation for every transcript line, same order, same count],
 "cloze": 3 or 4 line numbers good for a fill-in-the-gaps exercise,
 "shadowing": 2 or 3 line numbers of clear sentences with 5 to 16 words, good to repeat aloud
}
Rules: questions and answers must be answerable ONLY from the transcript; write them at the learner's level
(simple words for A1-A2); answers are short (max 14 words) and similar in length; never mention line numbers
in the text; prefer phrasal verbs and idioms as keywords when present; Italian must be natural."""


def ask_lesson(gen, lines, level, theme_hint, translations_given):
    numbered = "\n".join(f"{i}. {l['text']}" for i, l in enumerate(lines))
    extra = "\nItalian translations are already available: return \"translations\": []." if translations_given else ""
    user = f"Learner level: {level}\nSuggested theme: {theme_hint}\nTranscript:\n{numbered}{extra}"
    return gen.ask(SYSTEM, user)


def build_question(raw, lines, seed, whole=None):
    if not isinstance(raw, dict):
        return None
    correct = str(raw.get("correct", "")).strip()
    wrong = [str(w).strip() for w in (raw.get("wrong") or []) if str(w).strip()]
    prompt = str(raw.get("prompt", "")).strip()
    translation = str(raw.get("translation", "")).strip()
    if not (correct and prompt and translation) or len(wrong) < 2:
        return None
    options = [correct] + wrong[:2]
    if len({o.lower() for o in options}) < 3 or max(len(o.split()) for o in options) > 20:
        return None
    options = stable_shuffle(options, seed)
    if whole:
        start, end = whole
    else:
        span = raw.get("lines") or []
        try:
            a, b = int(span[0]), int(span[-1])
        except (ValueError, TypeError, IndexError):
            return None
        a, b = max(0, min(a, b)), min(len(lines) - 1, max(a, b))
        if a >= len(lines):
            return None
        start, end = lines[a]["start"], lines[b]["end"]
    return {"prompt": prompt, "translation": translation, "options": options,
            "correctIndex": options.index(correct), "start": start, "end": end}


def valid_indices(raw, n, lines, words=None):
    out = []
    for x in raw or []:
        try:
            i = int(x)
        except (ValueError, TypeError):
            continue
        if 0 <= i < n and i not in out:
            if words and not (words[0] <= len(lines[i]["text"].split()) <= words[1]):
                continue
            out.append(i)
    return out


def assemble(raw, cand, lines, level, translations):
    """Costruisce la lezione nel formato di ListeningClip (Swift) e la controlla."""
    if not isinstance(raw, dict):
        return None, "risposta vuota"
    n = len(lines)
    if translations is None:
        translations = [str(t).strip() for t in (raw.get("translations") or [])]
        if len(translations) != n or any(not t for t in translations):
            return None, f"traduzioni {len(translations)}/{n}"
    text_all = " ".join(l["text"] for l in lines).lower()
    keywords = []
    for k in raw.get("keywords") or []:
        if not isinstance(k, dict):
            continue
        term = str(k.get("term", "")).strip()
        meaning = str(k.get("meaning", "")).strip()
        stem = term.lower().split()[0][:5] if term else ""
        if term and meaning and stem and stem in text_all and term.lower() not in {x["term"].lower() for x in keywords}:
            keywords.append({"term": term, "meaning": meaning, "example": str(k.get("example", "")).strip() or None})
    if len(keywords) < 3:
        return None, "parole chiave"
    gist = build_question(raw.get("gist"), lines, cand["id"] + "g", whole=(lines[0]["start"], lines[-1]["end"]))
    questions = [q for q in (build_question(q, lines, cand["id"] + str(i)) for i, q in enumerate(raw.get("questions") or [])) if q]
    if not gist or len(questions) < 2:
        return None, "domande"
    cloze = valid_indices(raw.get("cloze"), n, lines, (4, 40))[:4] or [i for i in range(n) if len(lines[i]["text"].split()) >= 6][:3]
    shadow = valid_indices(raw.get("shadowing"), n, lines, (4, 18))[:3] or \
        [i for i in range(n) if 5 <= len(lines[i]["text"].split()) <= 16][:2]
    if not shadow:
        return None, "shadowing"
    model_level = str(raw.get("level", "")).upper()
    if model_level in LEVELS and abs(LEVELS.index(model_level) - LEVELS.index(level)) <= 1:
        level = model_level
    theme = raw.get("theme") if raw.get("theme") in THEMES else cand.get("theme", "quotidiano")
    transcript = []
    for line, tr in zip(lines, translations):
        item = {"text": fix_case(line["text"]), "translation": tr, "start": line["start"], "end": line["end"]}
        if line.get("audio"):
            item["audio"] = line["audio"]
        transcript.append(item)
    title = str(raw.get("title", "")).strip()[:70] or cand["title"]
    lesson = {
        "id": cand["id"], "source": cand["source"],
        "title": title,
        "credit": cand["credit"], "license": cand["license"], "pageURL": cand.get("page_url"),
        "mediaURL": cand["media_url"], "start": lines[0]["start"], "end": lines[-1]["end"],
        "level": level, "theme": theme, "accent": cand.get("accent"), "wpm": cand.get("wpm"),
        "keywords": keywords[:6], "gist": gist, "questions": questions[:4], "transcript": transcript,
        "clozeLines": cloze, "shadowingLines": shadow,
    }
    return lesson, None


# ---------- Modi di fare: cultura, modi di dire, sfumature ----------

CULTURE_TOPICS = [
    "British understatement (not bad, quite good, a bit of a problem)", "saying no politely without saying no",
    "indirect feedback: what 'interesting' and 'with the greatest respect' really mean",
    "small talk about the weather", "queuing and waiting your turn", "the many uses of 'sorry'",
    "please, thank you and cheers", "making polite requests (Would you mind..., I was wondering if...)",
    "disagreeing politely in a meeting", "email etiquette: greetings, tone and sign-offs",
    "first names, titles and how to address people", "personal space, kisses and handshakes",
    "punctuality: work, dinners and parties", "vague invitations ('we must have lunch sometime')",
    "pub etiquette: buying rounds", "tipping in the UK and in the US", "complaining politely in a shop or restaurant",
    "talking about money, salary and prices", "irony, sarcasm and dry humour", "self-deprecating humour",
    "giving and accepting compliments", "phone and video call etiquette", "job interview etiquette",
    "networking events and introducing yourself", "being a guest at someone's home",
    "office life: the kitchen, tea rounds and birthdays", "interrupting and taking turns in conversation",
    "giving bad news gently", "asking for help at work", "'How are you?' is not really a question",
    "British vs American habits and words", "friendly slang: mate, brilliant, cheers, awesome",
    "texting and chat abbreviations", "hedging and softening words (a bit, sort of, perhaps)",
    "topics to avoid with people you just met", "the long British goodbye", "negotiating politely",
    "giving and receiving feedback at work", "public transport etiquette", "making friends as an adult",
    "sport small talk (football, cricket, baseball)", "apologising for real vs politeness",
    "what Italians do that can surprise native speakers", "idioms used at work (touch base, ballpark figure)",
    "idioms from everyday life (piece of cake, under the weather)", "phrasal verbs people use all the time",
    "saying yes but meaning maybe", "showing interest: active listening phrases",
    "restaurant habits: ordering, splitting the bill", "celebrations: Christmas, Thanksgiving, bank holidays",
]
CULTURE_LEVELS = ["A2", "B1", "B2", "C1", "C2"]
CULTURE_VARIANTS = 3

CULTURE_SYSTEM = """You write short lessons for Italian speakers about how native English speakers really behave and talk:
culture, politeness, idioms, hidden meanings and differences with Italian habits.
Answer ONLY with a JSON object with exactly these keys:
{
 "title": "short Italian title (max 7 words)",
 "intro": "2-4 sentences in Italian explaining the point, with a concrete comparison to how Italians do it",
 "phrases": 4 objects {"phrase": an English phrase native speakers really use,
            "literal": its literal meaning in Italian, "meaning": what it really means or implies, in Italian},
 "scenarios": 3 objects {"situation": a short realistic situation in Italian,
              "line": what the native speaker says, in English (or "" if none),
              "question": the question in Italian (e.g. what do they really mean? what is the best reply?),
              "correct": the right answer, "wrong": [2 plausible wrong answers],
              "explanation": 1-2 sentences in Italian explaining why}
}
Rules: be accurate and not stereotyped (say when it is British, American or general); English must match the
learner's level; answers similar in length (max 16 words); replies the learner could say must be in English;
do not repeat phrases from the 'avoid' list."""


def culture_jobs(index):
    done = index.setdefault("culture_done", {})
    for variant in range(CULTURE_VARIANTS):
        for t, topic in enumerate(CULTURE_TOPICS):
            for level in CULTURE_LEVELS:
                key = f"{t}|{level}|{variant}"
                if key not in done:
                    yield key, topic, level


def make_culture(gen, index, key, topic, level):
    used = index.setdefault("culture_phrases", {}).setdefault(topic, [])
    user = (f"Learner level: {level}\nTopic: {topic}\n"
            f"Avoid these phrases (already taught): {', '.join(used[-40:]) or 'none'}")
    raw = gen.ask(CULTURE_SYSTEM, user)
    if not isinstance(raw, dict):
        return None, "risposta vuota"
    phrases = []
    for p in raw.get("phrases") or []:
        if isinstance(p, dict) and all(str(p.get(k, "")).strip() for k in ("phrase", "literal", "meaning")):
            if p["phrase"].strip().lower() not in {u.lower() for u in used}:
                phrases.append({k: str(p[k]).strip() for k in ("phrase", "literal", "meaning")})
    scenarios = []
    for i, sc in enumerate(raw.get("scenarios") or []):
        if not isinstance(sc, dict):
            continue
        q = build_question({"prompt": sc.get("question"), "translation": sc.get("situation"),
                            "correct": sc.get("correct"), "wrong": sc.get("wrong")}, [], key + str(i), whole=(0, 0))
        if q and str(sc.get("explanation", "")).strip():
            scenarios.append({"situation": str(sc.get("situation")).strip(), "line": str(sc.get("line") or "").strip() or None,
                              "question": q["prompt"], "options": q["options"], "correctIndex": q["correctIndex"],
                              "explanation": str(sc["explanation"]).strip()})
    title, intro = str(raw.get("title", "")).strip(), str(raw.get("intro", "")).strip()
    if len(phrases) < 2 or len(scenarios) < 2 or not title or not intro:
        return None, "contenuto incompleto"
    lesson_id = "culture-" + hashlib.sha1(key.encode()).hexdigest()[:10]
    used += [p["phrase"] for p in phrases]
    return {"id": lesson_id, "level": level, "topic": topic, "title": title[:60], "intro": intro,
            "phrases": phrases[:5], "scenarios": scenarios[:4]}, None


# ---------- Phrasal verbs e modi di dire ----------

PHRASE_LEVELS = ["A2", "B1", "B2", "C1", "C2"]
PHRASE_THEMES = {"quotidiano": "everyday life, feelings, family, home, free time",
                 "carriera": "work, office, meetings, careers, colleagues",
                 "business": "business, money, finance, sales, negotiations",
                 "tecnologia": "computers, software, the internet, technology"}
PHRASE_ROUNDS = 40
PARTICLES = {"up", "down", "in", "out", "on", "off", "over", "away", "back", "through", "around", "round", "about",
             "along", "across", "by", "after", "into", "for", "with", "forward", "ahead", "apart", "together",
             "behind", "under", "upon", "onto", "at", "to", "from", "of", "without"}

PHRASE_SYSTEM = """You prepare phrasal verbs and idioms for Italian speakers learning English.
Answer ONLY with a JSON object: {"items": [10 objects]}. Each object has exactly these keys:
 "term": the phrasal verb or idiom in its base form (e.g. "give up", "break the ice"),
 "meaning": what it means, in Italian (short),
 "literal": the word-by-word literal meaning, in Italian,
 "example": a natural English sentence that uses it (any tense),
 "answer": the exact words of the term as they appear in that sentence (e.g. "gave up"),
 "exampleTranslation": the sentence in Italian,
 "note": a short usage note in Italian (formal/informal, British/American, common mistakes), or ""
Rules: only expressions native speakers really use today; right for the given CEFR level and theme;
no expression from the 'avoid' list; the example must make the meaning clear."""


IT_WORDS = set("""il lo la gli le un una uno di da con su per tra fra e ed o ma che chi cui non è sono era
ho hai ha abbiamo avete hanno mi ti si ci vi del dello della dei degli delle al allo alla ai agli alle dal dalla dai
nel nella nei nelle sul sulla sui questo questa questi queste quello quella quelli mio mia miei tuo tua suo sua suoi
nostro nostra nostri nostre vostro loro anche più molto come quando perché se dove già ancora sempre mai poi dopo
prima ogni tutto tutti tutte dobbiamo devo deve devi voglio vuole vuoi posso può puoi fare fatto essere stato stata
siamo sei hanno ieri oggi domani bene male cosa niente qualcosa nessuno lui lei noi voi io tu""".split())
EN_WORDS = set("""the an to and or but is are was were be been am you he she it we they me him her us them my your his
its our their this that these those of on at for with from by about as if when what who how why not do does did
have has had will would can could should there here so just very all some any don't i'm it's we're they're""".split())
EN_WORDS.add("i")


def language_score(text):
    words = re.findall(r"[a-zàèéìòù']+", text.lower())
    return sum(w in EN_WORDS for w in words), sum(w in IT_WORDS for w in words)


def phrase_quality_ok(item):
    """Scarta gli errori tipici dei modelli deboli: esempio in italiano, traduzione in inglese, frasi mescolate."""
    # L'esempio, tolta l'espressione, deve essere inglese: almeno una parola inglese comune e nessuna italiana.
    rest = item["example"].lower().replace(item.get("answer", "").lower(), " ")
    en, it = language_score(rest)
    en_t, it_t = language_score(item["exampleTranslation"])
    term = item["term"].lower()
    if en < 1 or it > 0:
        return False
    if it_t < 1 or en_t >= it_t:                 # la traduzione deve essere italiana
        return False
    if term in item["exampleTranslation"].lower() or term in item["meaning"].lower():
        return False                             # l'espressione inglese non deve restare nella parte italiana
    if item["example"].strip().lower() == item["exampleTranslation"].strip().lower():
        return False
    return True


def phrase_jobs(index):
    done = index.setdefault("phrase_jobs", {})
    for rnd in range(PHRASE_ROUNDS):
        for kind in ("word", "phrasal", "idiom"):
            for level in PHRASE_LEVELS:
                for theme in PHRASE_THEMES:
                    key = f"{rnd}|{kind}|{level}|{theme}"
                    if key not in done:
                        yield key, kind, level, theme


def make_phrases(gen, index, key, kind, level, theme):
    known = index.setdefault("phrases", {})
    same = [t for t, v in known.items() if v == f"{kind}|{level}"]
    what = {"phrasal": "phrasal verbs", "idiom": "idioms and common fixed expressions",
            "word": "useful single words (nouns, verbs, adjectives, adverbs) — no phrasal verbs, no idioms; "
                    "add the key \"pos\" with the part of speech in English"}[kind]
    user = (f"Give 10 {what}.\nLevel: {level}\nTheme: {PHRASE_THEMES[theme]}\n"
            f"Avoid: {', '.join(same[-150:]) or 'none'}")
    raw = gen.ask(PHRASE_SYSTEM, user)
    items = raw.get("items") if isinstance(raw, dict) else None
    out = []
    for it in items or []:
        if not isinstance(it, dict):
            continue
        f = {k: str(it.get(k, "") or "").strip() for k in ("term", "meaning", "literal", "example", "answer",
                                                           "exampleTranslation", "note", "pos")}
        term = re.sub(r"\s+", " ", f["term"]).strip(" .")
        if term and not term.startswith("I "):
            term = term[0].lower() + term[1:]
        low = term.lower()
        if not term or low in known or not f["meaning"] or not f["exampleTranslation"]:
            continue
        if len(f["example"].split()) < 5 or not f["answer"] or f["answer"].lower() not in f["example"].lower():
            continue
        words = low.split()
        if kind == "phrasal" and (len(words) < 2 or len(words) > 4 or not any(w in PARTICLES for w in words[1:])):
            continue
        if kind == "word" and len(words) != 1:
            continue
        i = f["example"].lower().index(f["answer"].lower())
        gapped = f["example"][:i] + "___" + f["example"][i + len(f["answer"]):]
        item = {"id": "ph-" + hashlib.sha1(low.encode()).hexdigest()[:10], "kind": kind, "term": term,
                "level": level, "theme": theme, "meaning": f["meaning"], "literal": f["literal"] or None,
                "example": f["example"], "gapped": gapped, "answer": f["example"][i:i + len(f["answer"])],
                "exampleTranslation": f["exampleTranslation"], "note": f["note"] or None}
        if kind == "word":
            item["literal"] = None
            item["pos"] = f["pos"].lower() or None
        if kind == "phrasal":
            item["verb"] = words[0]
            item["particle"] = " ".join(w for w in words[1:] if w in PARTICLES) or None
        if not phrase_quality_ok(item):
            continue
        item["model"] = gen.last_model
        known[low] = f"{kind}|{level}"
        out.append(item)
    index.setdefault("phrase_jobs", {})[key] = len(out)
    return out


# ---------- Tatoeba ----------

def commercial_ok(license):
    lic = str(license or "").upper()
    return bool(lic) and "NC" not in lic and "ND" not in lic


TATOEBA_MISSES = {"count": 0}


def tatoeba_candidate(level, used_sentences, rnd, attempts=6):
    if TATOEBA_MISSES["count"] >= 3:  # con le licenze libere ci sono pochissime frasi: non insisto
        return None
    words = TATOEBA_WORDS[level]
    for _ in range(attempts):
        theme = rnd.choice(list(TATOEBA_TOPICS))
        topic = rnd.choice(TATOEBA_TOPICS[theme])
        params = {"lang": "eng", "has_audio": "yes", "word_count": words, "trans:lang": "ita",
                  "showtrans:lang": "ita", "include": "audios", "sort": "random", "limit": 100, "q": topic}
        try:
            data = http_json("https://api.tatoeba.org/v1/sentences?" + urllib.parse.urlencode(params))
        except Exception as e:
            print(f"Tatoeba '{topic}': {e}", file=sys.stderr)
            time.sleep(2)
            continue
        lines, authors, seen_text = [], set(), set()
        for s in data.get("data", []):
            sid = s.get("id")
            if sid in used_sentences or s["text"].lower() in seen_text:
                continue
            # Solo audio riusabile anche in un'app commerciale (niente NC / ND: esclude le voci di CK).
            audio = next((a for a in s.get("audios") or [] if a.get("download_url") and commercial_ok(a.get("license"))), None)
            if audio:  # il link dell'API risponde 404: si usa quello del sito
                audio = {**audio, "download_url": f"https://tatoeba.org/audio/download/{audio['id']}"}
            trans = s.get("translations") or []
            if trans and isinstance(trans[0], list):
                trans = [t for group in trans for t in group]
            italian = next((t["text"] for t in trans if t.get("lang") == "ita"), None)
            if not audio or not italian:
                continue
            i = len(lines)
            lines.append({"text": s["text"], "start": float(i), "end": float(i + 1), "audio": audio["download_url"],
                          "translation": italian, "sid": sid})
            authors.add(audio.get("author") or "Tatoeba")
            seen_text.add(s["text"].lower())
            if len(lines) == 8:
                break
        if len(lines) >= 6:
            key = hashlib.sha1(",".join(str(l["sid"]) for l in lines).encode()).hexdigest()[:10]
            return {
                "id": f"tatoeba-{level}-{topic.replace(' ', '-')}-{key}", "source": "tatoeba", "title": topic.capitalize(),
                "credit": "Frasi di Tatoeba · voci di " + ", ".join(sorted(authors)[:4]),
                "license": "CC BY 2.0 FR (frasi) · audio con licenza dell'autore",
                "page_url": f"https://tatoeba.org/en/sentences/search?query={urllib.parse.quote(topic)}&from=eng",
                "media_url": lines[0]["audio"], "theme": theme, "accent": None, "wpm": None,
                "estimated_level": level, "sentences": lines,
            }
        time.sleep(1)
    TATOEBA_MISSES["count"] += 1
    return None


# ---------- Principale ----------

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--max", type=int, default=1000, help="lezioni da generare in questo giro (si ferma prima se le quote finiscono)")
    parser.add_argument("--pool", default="content/candidates/pool.json")
    parser.add_argument("--out", default="content/lessons")
    parser.add_argument("--bundled", default="EnglishTrain/Content/clips.json")
    parser.add_argument("--target", type=int, default=1000, help="lezioni desiderate per livello")
    args = parser.parse_args()

    gen = Generator()
    if not gen.models:
        print("Nessuna chiave: aggiungi il segreto GROQ_API_KEY (console.groq.com, gratis) o GEMINI_API_KEY.")
        return

    index = load(os.path.join(args.out, "index.json"), {"done": {}, "rejected": [], "tatoeba_sentences": []})
    for clip in load(args.bundled, []):
        index["done"].setdefault(clip["id"], clip["level"])
    rejected = set(index["rejected"])
    used_sentences = set(index["tatoeba_sentences"])
    pool = load(args.pool, {"candidates": []})["candidates"]

    counts = {lv: 0 for lv in LEVELS}
    for lv in index["done"].values():
        counts[lv] = counts.get(lv, 0) + 1

    # Code di lavoro: video per B1–C2, frasi Tatoeba per A1–B1.
    video_queue = {lv: [] for lv in LEVELS}
    for c in pool:
        if c["id"] not in index["done"] and c["id"] not in rejected and c["estimated_level"] in video_queue:
            video_queue[c["estimated_level"]].append(c)

    rnd = random.Random(dt.date.today().toordinal())
    run_tag = f"{dt.date.today().isoformat()}-{os.environ.get('GITHUB_RUN_NUMBER', 'local')}"
    produced = {lv: [] for lv in LEVELS}
    culture_made = {lv: [] for lv in LEVELS}
    culture_queue = culture_jobs(index)
    phrases_made = {lv: [] for lv in LEVELS}
    phrase_queue = phrase_jobs(index)
    # Ogni 5 richieste: 2 ascolti, 2 lotti da 10 phrasal verbs / modi di dire, 1 modi di fare.
    cycle = ["listening", "phrases", "listening", "phrases", "culture"]
    step = 0
    made = failures = 0
    nonlocal_state = {"part": 1}

    def flush():
        manifest = load(os.path.join(args.out, "manifest.json"), {"version": 1, "files": {lv: [] for lv in LEVELS}})
        for lv, lessons in produced.items():
            if lessons:
                rel = f"{lv}/{run_tag}-{nonlocal_state['part']}.json"
                save(os.path.join(args.out, rel), lessons, compact=True)
                manifest["files"].setdefault(lv, []).append(rel)
        for lv, lessons in culture_made.items():
            if lessons:
                rel = f"culture/{lv}/{run_tag}-{nonlocal_state['part']}.json"
                save(os.path.join(args.out, rel), lessons, compact=True)
                manifest.setdefault("culture", {}).setdefault(lv, []).append(rel)
            lessons.clear()
        manifest["cultureCount"] = len(index.get("culture_done", {}))
        for lv, items in phrases_made.items():
            if items:
                rel = f"phrases/{lv}/{run_tag}-{nonlocal_state['part']}.json"
                save(os.path.join(args.out, rel), items, compact=True)
                manifest.setdefault("phrases", {}).setdefault(lv, []).append(rel)
            items.clear()
        phrases = index.get("phrases", {})
        manifest["phraseCount"] = {k: sum(1 for v in phrases.values() if v.startswith(k)) for k in ("word", "phrasal", "idiom")}
        manifest["updated"] = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
        manifest.setdefault("withdrawn", [])
        manifest["counts"] = {lv: sum(1 for v in index["done"].values() if v == lv) for lv in LEVELS}
        save(os.path.join(args.out, "manifest.json"), manifest)
        index["rejected"] = sorted(rejected)
        index["tatoeba_sentences"] = sorted(used_sentences)
        save(os.path.join(args.out, "index.json"), index, compact=True)
        for lv, lessons in produced.items():
            counts[lv] += len(lessons)
            lessons.clear()
        nonlocal_state["part"] += 1


    def next_job():
        # Il livello con meno lezioni che può ancora crescere.
        for lv in sorted(LEVELS, key=lambda l: counts[l] + len(produced[l])):
            if counts[lv] + len(produced[lv]) >= args.target:
                continue
            if video_queue[lv]:
                return lv, video_queue[lv].pop(0)
            if lv in TATOEBA_WORDS:
                cand = tatoeba_candidate(lv, used_sentences, rnd)
                if cand:
                    return lv, cand
        return None, None

    try:
        while made < args.max and failures < 25 and not (made == 0 and failures >= 6):
            kind_now = cycle[step % len(cycle)]
            step += 1
            if kind_now == "phrases":
                job = next(phrase_queue, None)
                if job:
                    key, pkind, plevel, ptheme = job
                    items = make_phrases(gen, index, key, pkind, plevel, ptheme)
                    if items:
                        phrases_made[plevel] += items
                        made += 1
                        print(f"[{made}] {len(items)} {pkind} {plevel} {ptheme}")
                    else:
                        failures += 1
                        print(f"scartato lotto {key}")
                    time.sleep(4)
                    continue
            if kind_now == "culture":
                job = next(culture_queue, None)
                if job:
                    key, topic, clevel = job
                    lesson, why = make_culture(gen, index, key, topic, clevel)
                    if lesson:
                        culture_made[clevel].append(lesson)
                        index["culture_done"][key] = lesson["id"]
                        made += 1
                        print(f"[{made}] modi di fare {clevel} {lesson['title']}")
                    else:
                        failures += 1
                        print(f"scartata cultura {key}: {why}")
                    time.sleep(4)
                    continue
            level, cand = next_job()
            if not cand:
                print("Niente altro da generare.")
                break
            lines = cand["sentences"]
            given = [l["translation"] for l in lines] if cand["source"] == "tatoeba" else None
            raw = ask_lesson(gen, lines, level, cand.get("theme", "quotidiano"), given is not None)
            lesson, why = assemble(raw, cand, lines, level, given)
            if not lesson:
                failures += 1
                print(f"scartata {cand['id']}: {why}")
                if cand["source"] != "tatoeba":
                    rejected.add(cand["id"])
                continue
            produced[lesson["level"]].append(lesson)
            index["done"][lesson["id"]] = lesson["level"]
            if cand["source"] == "tatoeba":
                used_sentences.update(l["sid"] for l in lines)
            made += 1
            print(f"[{made}] {lesson['level']} {lesson['id']}")
            time.sleep(4.5)  # resta sotto le 15 richieste al minuto
            if made % 50 == 0:
                flush()  # salva man mano: se il giro si interrompe, il lavoro fatto resta
    except OutOfQuota:
        print("Quote gratuite di oggi finite: riprendo domani.")

    flush()

    print(f"Lezioni nuove: {made} · richieste al modello: {gen.calls}")
    print("Totale per livello:", load(os.path.join(args.out, "manifest.json"), {}).get("counts"))


if __name__ == "__main__":
    main()
