#!/usr/bin/env python3
"""Raccoglie spezzoni di ascolto candidati da NASA, Wikimedia Commons e Internet Archive.

Per ogni video con sottotitoli in inglese:
  - scarica i sottotitoli (SRT/VTT) dalle API ufficiali,
  - li ricompone in frasi con il secondo di inizio e fine,
  - sceglie 1-2 spezzoni da 60-150 secondi con parlato continuo,
  - misura velocità (parole al minuto) e quota di parole rare, e stima il livello CEFR.

Il risultato si aggiunge a content/candidates/pool.json, senza ricontrollare i video già visti.
tools/generate_lessons.py trasforma poi i candidati in lezioni.

Uso: python3 tools/fetch_candidates.py --nasa-items 400
"""
import argparse
import datetime as dt
import json
import re
import sys
import time
import urllib.parse
import urllib.request

from textfix import fix_case

try:
    from wordfreq import zipf_frequency
except ImportError:  # il workflow installa wordfreq; senza, il livello resta approssimativo
    zipf_frequency = None

USER_AGENT = "EnglishTrainContentBot/0.1 (https://github.com/adverzjo/english-train)"

# Temi e parole di ricerca. Ogni notte si riparte da un punto diverso della lista.
NASA_QUERIES = {
    "tecnologia": ["engineers explain", "technology demonstration", "software", "robotics", "artificial intelligence",
                   "engineering", "computer", "data", "cybersecurity", "3D printing", "battery", "solar power",
                   "communications", "laser", "drone", "autonomous", "supercomputer", "innovation", "prototype",
                   "testing", "wind tunnel", "materials", "spacesuit", "rocket engine", "spacecraft design",
                   "electric aircraft", "air taxi", "sensor", "satellite technology", "navigation"],
    "scienza": ["scientist explains", "climate", "mars rover", "james webb", "earth science", "ocean", "hurricane",
                "sun", "moon", "asteroid", "planet", "galaxy", "black hole", "telescope", "weather", "ice",
                "wildfire", "volcano", "biology", "plants in space", "human body", "health", "sleep", "exercise",
                "food", "water", "air quality", "eclipse", "comet", "exoplanet", "sciencecast", "explained"],
    "business": ["commercial space", "business in space", "industry partnership", "small business", "economy",
                 "contract", "startup", "investment", "market", "commercial crew", "partnership", "budget",
                 "technology transfer", "spinoff", "entrepreneur", "industry day", "procurement", "manufacturing",
                 "supply chain", "commercialization"],
    "carriera": ["career", "interns", "astronaut interview", "STEM education", "women in STEM", "job", "team",
                 "leadership", "mentor", "student", "teacher", "classroom", "graduation", "hiring", "my job",
                 "day in the life", "advice", "interview", "employee", "workplace", "diversity", "volunteer"],
    "quotidiano": ["holiday", "family", "kids", "music", "art", "history", "anniversary", "museum", "sports",
                   "cooking", "travel", "city", "home", "message", "thank you", "celebration", "story"],
}
COMMONS_QUERIES = {
    "tecnologia": ["lecture technology", "open source software", "Wikimania talk", "computer science lecture",
                   "programming tutorial", "Wikipedia tutorial", "hackathon", "linux"],
    "scienza": ["science lecture", "explains science", "documentary English", "TEDx", "astronomy lecture", "biology lecture"],
    "business": ["interview entrepreneur", "conference talk business", "economics lecture", "keynote", "panel discussion"],
    "quotidiano": ["interview English", "tutorial English", "presentation English", "vlog", "oral history", "speech"],
}

ARCHIVE_QUERIES = {
    "business": ["business", "entrepreneurship", "marketing", "management", "small business", "startup", "sales"],
    "finanza": ["finance", "economics", "investing", "personal finance", "banking", "stock market", "money"],
    "tecnologia": ["technology", "computer", "programming", "software", "internet", "artificial intelligence",
                   "cybersecurity", "open source", "data science", "web development"],
    "carriera": ["career", "job interview", "leadership", "productivity", "public speaking"],
    "scienza": ["science lecture", "engineering", "physics", "biology", "climate"],
    "quotidiano": ["interview", "lecture", "tutorial", "documentary", "podcast", "conversation"],
}

OK_LICENSES = ("public domain", "pd", "cc0", "cc by", "cc-by", "cc by-sa", "cc-by-sa")


def get_json(url, params=None):
    if params:
        url = url + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode("utf-8"))


def get_text(url, params=None):
    if params:
        url = url + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8", errors="replace")


# ---------- Sottotitoli ----------

TIME = re.compile(r"(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})")


def to_seconds(match):
    h, m, s, ms = match.groups()
    return int(h or 0) * 3600 + int(m) * 60 + int(s) + int(ms.ljust(3, "0")) / 1000


def parse_subtitles(text):
    """Accetta SRT o WebVTT. Restituisce [(inizio, fine, testo)]."""
    cues = []
    for block in re.split(r"\n\s*\n", text.replace("\r", "")):
        lines = [l.strip() for l in block.strip().split("\n") if l.strip()]
        idx = next((i for i, l in enumerate(lines) if "-->" in l), None)
        if idx is None:
            continue
        found = list(TIME.finditer(lines[idx]))
        if len(found) < 2:
            continue
        start, end = to_seconds(found[0]), to_seconds(found[1])
        body = " ".join(lines[idx + 1:])
        body = re.sub(r"<[^>]+>", "", body)          # tag VTT/HTML
        body = re.sub(r"\[[^\]]*\]|\([^)]*\)", "", body)  # [Music], (applause)
        body = re.sub(r"^[-–>\s]+", "", body).strip()
        body = re.sub(r"\s+", " ", body)
        if body:
            cues.append((start, end, body))
    return cues


def to_sentences(cues):
    """Unisce i sottotitoli in frasi complete, con inizio e fine approssimati."""
    sentences, buf, buf_start, last_end = [], [], None, 0
    for start, end, text in cues:
        for piece in re.split(r"(?<=[.!?])\s+", text):
            if not piece:
                continue
            if buf_start is None:
                buf_start = start
            buf.append(piece)
            last_end = end
            if re.search(r"[.!?][\"')\]]?$", piece):
                sentence = " ".join(buf).strip()
                if 3 <= len(sentence.split()) <= 40:
                    sentences.append({"text": fix_case(sentence), "start": round(buf_start, 2), "end": round(last_end, 2)})
                buf, buf_start = [], None
    return sentences


def pick_windows(sentences, min_len=60, max_len=150, max_windows=2):
    """Sceglie spezzoni continui ad alta densità di parlato, senza sovrapposizioni."""
    options = []
    for i in range(len(sentences)):
        for j in range(i + 3, len(sentences)):
            length = sentences[j]["end"] - sentences[i]["start"]
            if length > max_len:
                break
            if length >= min_len:
                words = sum(len(s["text"].split()) for s in sentences[i:j + 1])
                options.append((words / length, i, j))
                break
    options.sort(reverse=True)
    chosen = []
    for density, i, j in options:
        if all(j < a or i > b for _, a, b in chosen):
            chosen.append((density, i, j))
        if len(chosen) == max_windows:
            break
    return [sentences[i:j + 1] for _, i, j in sorted(chosen, key=lambda c: c[1])]


def measure(window):
    words = [w for s in window for w in re.findall(r"[A-Za-z']+", s["text"])]
    seconds = max(1, window[-1]["end"] - window[0]["start"])
    wpm = round(len(words) / seconds * 60)
    if zipf_frequency:
        rare = sum(1 for w in words if zipf_frequency(w.lower(), "en") < 3.5) / max(1, len(words))
    else:
        rare = sum(1 for w in words if len(w) >= 9) / max(1, len(words))
    # Stima semplice: velocità e parole rare spingono il livello verso l'alto.
    score = (wpm - 110) / 40 + rare * 12
    level = "B1" if score < 0.8 else "B2" if score < 1.8 else "C1" if score < 2.8 else "C2"
    return wpm, round(rare, 3), level


def build_candidates(source, item_id, title, credit, license_name, page_url, media_url, theme, cues, accent):
    sentences = to_sentences(cues)
    out = []
    for n, window in enumerate(pick_windows(sentences), start=1):
        wpm, rare, level = measure(window)
        if wpm < 70:  # troppo poco parlato (musica, silenzi)
            continue
        out.append({
            "id": f"{source}-{re.sub(r'[^A-Za-z0-9]+', '-', item_id)[:60]}-{n}",
            "source": source,
            "title": title,
            "credit": credit,
            "license": license_name,
            "page_url": page_url,
            "media_url": media_url,
            "theme": theme,
            "accent": accent,
            "start": window[0]["start"],
            "end": window[-1]["end"],
            "wpm": wpm,
            "rare_share": rare,
            "estimated_level": level,
            "sentences": window,
        })
    return out


# ---------- NASA ----------

def rotated(queries, offset):
    flat = [(theme, q) for theme, qs in queries.items() for q in qs]
    k = offset % len(flat)
    return flat[k:] + flat[:k]


def nasa_candidates(seen, budget, offset, pages=3):
    results = []
    inspected = 0
    for theme, q in rotated(NASA_QUERIES, offset):
        for page in range(1, pages + 1):
            if inspected >= budget:
                return results
            try:
                data = get_json("https://images-api.nasa.gov/search", {"q": q, "media_type": "video", "page_size": 100, "page": page})
            except Exception as e:
                print(f"NASA search '{q}' p{page} failed: {e}", file=sys.stderr)
                break
            items = data.get("collection", {}).get("items", [])
            if not items:
                break
            for item in items:
                if inspected >= budget:
                    return results
                meta = (item.get("data") or [{}])[0]
                nasa_id = meta.get("nasa_id")
                if not nasa_id or f"nasa:{nasa_id}" in seen:
                    continue
                seen.add(f"nasa:{nasa_id}")
                inspected += 1
                desc = (meta.get("description") or "").lower()
                if "©" in desc or "copyright" in desc or "courtesy of" in desc:
                    continue  # probabile contenuto di terzi
                try:
                    caption_loc = get_json(f"https://images-api.nasa.gov/captions/{urllib.parse.quote(nasa_id)}").get("location")
                    if not caption_loc:
                        continue
                    captions = get_text(caption_loc.replace(" ", "%20"))
                    assets = get_json(f"https://images-api.nasa.gov/asset/{urllib.parse.quote(nasa_id)}")
                except Exception:
                    continue
                hrefs = [a.get("href", "") for a in assets.get("collection", {}).get("items", [])]
                mp4 = next((h for h in hrefs if h.endswith("~mobile.mp4")), None) \
                    or next((h for h in hrefs if h.endswith("~medium.mp4")), None) \
                    or next((h for h in hrefs if h.endswith(".mp4")), None)
                if not mp4:
                    continue
                mp4 = mp4.replace("http://", "https://").replace(" ", "%20")
                cues = parse_subtitles(captions)
                if len(cues) < 10:
                    continue
                found = build_candidates(
                    "nasa", nasa_id, meta.get("title", nasa_id), f"NASA ({meta.get('center', 'NASA')})",
                    "Public domain (NASA)", f"https://images.nasa.gov/details/{urllib.parse.quote(nasa_id)}",
                    mp4, theme, cues, "US")
                results += found
                time.sleep(0.2)
    return results


# ---------- Wikimedia Commons ----------

COMMONS_API = "https://commons.wikimedia.org/w/api.php"


def commons_candidates(seen, budget, offset):
    results = []
    inspected = 0
    for theme, q in rotated(COMMONS_QUERIES, offset):
        if inspected >= budget:
            break
        if True:
            try:
                data = get_json(COMMONS_API, {
                    "action": "query", "format": "json", "formatversion": 2,
                    "generator": "search", "gsrnamespace": 6, "gsrlimit": 40,
                    "gsrsearch": f"filetype:video {q}",
                    "prop": "videoinfo|imageinfo",
                    "viprop": "url|derivatives|timedtext|mediatype",
                    "iiprop": "extmetadata",
                })
            except Exception as e:
                print(f"Commons search '{q}' failed: {e}", file=sys.stderr)
                continue
            for page in data.get("query", {}).get("pages", []):
                title = page.get("title", "")
                if f"commons:{title}" in seen:
                    continue
                seen.add(f"commons:{title}")
                inspected += 1
                vinfo = (page.get("videoinfo") or [{}])[0]
                tracks = vinfo.get("timedtext") or []
                if not any((t.get("srclang") or "").startswith("en") for t in tracks):
                    continue
                ext = ((page.get("imageinfo") or [{}])[0].get("extmetadata") or {})
                license_name = (ext.get("LicenseShortName") or {}).get("value", "")
                if not any(license_name.lower().startswith(l) for l in OK_LICENSES):
                    continue
                artist = re.sub(r"<[^>]+>", "", (ext.get("Artist") or {}).get("value", "")).strip() or "Wikimedia Commons"
                derivs = vinfo.get("derivatives") or []
                mp4 = next((d["src"] for d in derivs if "mp4" in (d.get("type") or "")), None)
                webm = next((d["src"] for d in derivs if "webm" in (d.get("type") or "") and "480" in d.get("src", "")), None)
                media = mp4 or webm or vinfo.get("url")
                if not media:
                    continue
                try:
                    captions = get_text(COMMONS_API, {"action": "timedtext", "title": title, "lang": "en", "trackformat": "srt"})
                except Exception:
                    continue
                cues = parse_subtitles(captions)
                if len(cues) < 10:
                    continue
                found = build_candidates(
                    "commons", title.replace("File:", ""), title.replace("File:", "").rsplit(".", 1)[0].replace("_", " "),
                    f"{artist} · Wikimedia Commons", license_name,
                    "https://commons.wikimedia.org/wiki/" + urllib.parse.quote(title.replace(" ", "_")),
                    media, theme, cues, None)
                results += found
                time.sleep(0.2)
    return results


# ---------- Internet Archive ----------

def archive_license_ok(url):
    url = (url or "").lower()
    if not url or "-nc" in url or "-nd" in url:
        return False
    return "publicdomain" in url or "/licenses/by/" in url or "/licenses/by-sa/" in url


def archive_candidates(seen, budget, offset):
    """Video con licenza libera e sottotitoli caricati da una persona (non quelli automatici .asr)."""
    results = []
    inspected = 0
    stats = {"trovati": 0, "licenza": 0, "lingua": 0, "senza_sottotitoli": 0}
    # Le barre "/" rompono la ricerca: filtro largo qui, quello preciso (niente NC/ND) dopo.
    licence_q = "(licenseurl:*publicdomain* OR licenseurl:*creativecommons*)"
    for theme, q in rotated(ARCHIVE_QUERIES, offset):
        if inspected >= budget:
            break
        for page in (1, 2):
            if inspected >= budget:
                break
            try:
                data = get_json("https://archive.org/advancedsearch.php", {
                    "q": f'mediatype:movies AND (subject:({q}) OR title:({q})) AND {licence_q}',
                    "fl[]": "identifier", "rows": 100, "page": page, "output": "json",
                })
            except Exception as e:
                print(f"Archive search '{q}' failed: {e}", file=sys.stderr)
                break
            docs = data.get("response", {}).get("docs", [])
            stats["trovati"] += len(docs)
            if not docs:
                break
            for doc in docs:
                if inspected >= budget:
                    break
                ident = doc.get("identifier")
                if not ident or f"archive:{ident}" in seen:
                    continue
                seen.add(f"archive:{ident}")
                inspected += 1
                try:
                    meta = get_json(f"https://archive.org/metadata/{urllib.parse.quote(ident)}")
                except Exception:
                    continue
                md = meta.get("metadata", {})
                if not archive_license_ok(md.get("licenseurl")):
                    stats["licenza"] += 1
                    continue
                lang = str(md.get("language", "eng")).lower()
                if lang and not lang.startswith(("eng", "en")):
                    stats["lingua"] += 1
                    continue
                files = [f.get("name", "") for f in meta.get("files", [])]
                subs = [f for f in files if f.lower().endswith((".srt", ".vtt")) and ".asr." not in f.lower()]
                subs = sorted(subs, key=lambda f: (not re.search(r"(^|[._-])en(g|glish)?[._-]", f.lower()), len(f)))
                mp4 = next((f for f in files if f.lower().endswith(".mp4") and "512kb" in f.lower()), None) \
                    or next((f for f in files if f.lower().endswith(".mp4")), None)
                if not subs or not mp4:
                    stats["senza_sottotitoli"] += 1
                    continue
                base = f"https://archive.org/download/{urllib.parse.quote(ident)}/"
                try:
                    captions = get_text(base + urllib.parse.quote(subs[0]))
                except Exception:
                    continue
                cues = parse_subtitles(captions)
                if len(cues) < 10:
                    continue
                creator = md.get("creator") or md.get("uploader") or "Internet Archive"
                if isinstance(creator, list):
                    creator = ", ".join(creator[:2])
                title = md.get("title") or ident
                if isinstance(title, list):
                    title = title[0]
                licence = "Public domain" if "publicdomain" in md["licenseurl"].lower() else \
                    "CC " + md["licenseurl"].rstrip("/").split("/licenses/")[-1].replace("/", " ").upper()
                results += build_candidates(
                    "archive", ident, title, f"{creator} · Internet Archive", licence,
                    f"https://archive.org/details/{urllib.parse.quote(ident)}", base + urllib.parse.quote(mp4),
                    "business" if theme == "finanza" else theme, cues, None)
                time.sleep(0.3)
    print(f"Internet Archive: controllati {inspected}, {stats}, spezzoni {len(results)}")
    return results


# ---------- University of Oxford (podcast "Open Education", licenza CC, trascritti con Whisper) ----------

OXFORD = "https://podcasts.ox.ac.uk"
# Le serie con queste parole vengono prima (business, tecnologia, carriera, scienza).
OXFORD_THEMES = [
    ("business", ("business", "econom", "entrepreneur", "finance", "management", "saids", "sbs", "market", "csae")),
    ("tecnologia", ("ai", "artificial", "internet", "oii", "digital", "data", "computer", "tech", "interface", "cyber")),
    ("carriera", ("career", "leadership", "education", "work", "academia", "power-and-privilege")),
    ("scienza", ("science", "health", "medicine", "immun", "neuro", "climate", "physics", "biology", "evidence")),
]


def oxford_series():
    """Tutte le serie della sezione Open Education (licenza Creative Commons), con un tema."""
    found = []
    for page in range(0, 12):
        html = get_text(f"{OXFORD}/open/all", {"page": page})
        slugs = sorted(set(re.findall(r'href="/series/([a-z0-9-]+)"', html)))
        if not slugs:
            break
        found += [s for s in slugs if s not in found]
    themed = []
    for slug in found:
        theme = next((t for t, keys in OXFORD_THEMES if any(k in slug.split("-") or k in slug for k in keys)), "quotidiano")
        themed.append((theme, slug))
    order = {t: i for i, (t, _) in enumerate(OXFORD_THEMES)}
    return sorted(themed, key=lambda x: order.get(x[0], 9))


def whisper_segment(audio_url, start, seconds, key):
    """Ritaglia l'audio con ffmpeg e lo trascrive con Whisper su Groq. Restituisce i segmenti con i tempi."""
    import subprocess, tempfile, os
    with tempfile.TemporaryDirectory() as tmp:
        clip = os.path.join(tmp, "clip.mp3")
        try:  # ffmpeg incluso nel pacchetto pip imageio-ffmpeg (sui server di GitHub non c'è)
            import imageio_ffmpeg
            ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
        except ImportError:
            ffmpeg = "ffmpeg"
        subprocess.run([ffmpeg, "-loglevel", "error", "-ss", str(start), "-t", str(seconds), "-i", audio_url,
                        "-ac", "1", "-ar", "16000", "-b:a", "32k", clip], check=True, timeout=180)
        boundary = "----englishtrain" + str(int(time.time() * 1000))
        fields = [("model", "whisper-large-v3"), ("response_format", "verbose_json"), ("language", "en"),
                  ("temperature", "0")]
        body = b""
        for name, value in fields:
            body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n").encode()
        with open(clip, "rb") as f:
            audio = f.read()
        body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"clip.mp3\"\r\n"
                 f"Content-Type: audio/mpeg\r\n\r\n").encode() + audio + f"\r\n--{boundary}--\r\n".encode()
        req = urllib.request.Request("https://api.groq.com/openai/v1/audio/transcriptions", data=body, method="POST",
                                     headers={"Authorization": f"Bearer {key}", "User-Agent": USER_AGENT,
                                              "Content-Type": f"multipart/form-data; boundary={boundary}"})
        with urllib.request.urlopen(req, timeout=180) as r:
            return json.loads(r.read().decode("utf-8")).get("segments", [])


def oxford_candidates(seen, budget, offset):
    import os
    key = os.environ.get("GROQ_API_KEY", "").strip()
    if not key:
        print("Oxford: manca GROQ_API_KEY, salto (serve Whisper per le trascrizioni).")
        return []
    results, transcribed = [], 0
    stats = {"serie": 0, "episodi": 0, "scartati_qualità": 0}
    series = oxford_series()
    print(f"Oxford: {len(series)} serie Open Education")
    k = offset % max(1, len(series))
    # Prima i temi di lavoro; dentro, si parte ogni notte da un punto diverso.
    series = sorted(series[k:] + series[:k], key=lambda x: [t for t, _ in OXFORD_THEMES].index(x[0])
                    if x[0] in [t for t, _ in OXFORD_THEMES] else 9)
    for theme, slug in series:
        if transcribed >= budget:
            break
        try:
            page = get_text(f"{OXFORD}/series/{slug}")
            feed_path = next(iter(re.findall(r'(/feeds/[0-9a-f-]+/audio\.xml)', page)), None)
            if not feed_path:
                continue
            feed = get_text(OXFORD + feed_path)
        except Exception as e:
            print(f"Oxford {slug}: {e}", file=sys.stderr)
            continue
        stats["serie"] += 1
        channel_title = html_unescape(next(iter(re.findall(r"<title>(.*?)</title>", feed)), slug))
        for item in re.findall(r"<item>(.*?)</item>", feed, re.S)[:6]:
            if transcribed >= budget:
                break
            enclosure = re.search(r'<enclosure url="([^"]+)"', item)
            guid = re.search(r"<guid[^>]*>(.*?)</guid>", item)
            title = html_unescape(next(iter(re.findall(r"<title>(.*?)</title>", item)), ""))
            link = next(iter(re.findall(r"<link>(.*?)</link>", item)), f"{OXFORD}/series/{slug}")
            duration = int(next(iter(re.findall(r"<itunes:duration>(\d+)</itunes:duration>", item)), "0") or 0)
            if not enclosure or not guid or duration < 300:
                continue
            ident = guid.group(1)
            if f"oxford2:{ident}" in seen:
                continue
            stats["episodi"] += 1
            start = int(duration * 0.3)  # dopo le presentazioni, nel vivo della conversazione
            try:
                segments = whisper_segment(enclosure.group(1), start, 160, key)
                transcribed += 1
                seen.add(f"oxford2:{ident}")
            except urllib.error.HTTPError as e:
                print(f"Whisper: errore {e.code} {e.read()[:200]!r}", file=sys.stderr)
                if e.code == 429:
                    print(f"Oxford: {stats}, spezzoni {len(results)} (quota Whisper finita)")
                    return results
                continue
            except Exception as e:
                print(f"Oxford audio {ident}: {e}", file=sys.stderr)
                errors = stats.get("errori", 0) + 1
                stats["errori"] = errors
                if errors >= 5:  # qualcosa non va (ffmpeg, rete): non ha senso continuare
                    print(f"Oxford: troppi errori, mi fermo. {stats}")
                    return results
                continue
            good = [s for s in segments if s.get("avg_logprob", -1) > -0.7 and s.get("no_speech_prob", 1) < 0.5]
            if len(good) < max(6, len(segments) * 0.8):
                stats["scartati_qualità"] += 1
                continue
            cues = split_segments(good, start)
            safe_id = re.sub(r"[^A-Za-z0-9]+", "-", ident)[-60:]
            results += build_candidates(
                "oxford", safe_id, title or channel_title, f"{channel_title} · University of Oxford",
                "CC BY-NC-SA (University of Oxford, uso non commerciale)", link, enclosure.group(1), theme, cues, None)
            time.sleep(3)
    print(f"Oxford: {stats}, spezzoni {len(results)}")
    return results


def split_segments(segments, offset):
    """Un segmento di Whisper può contenere più frasi: divido il suo tempo in proporzione alle parole,
    così ogni frase ha il suo inizio e la sua fine (niente frasi sovrapposte)."""
    cues = []
    for seg in segments:
        text = seg["text"].strip()
        if not text:
            continue
        a, b = offset + float(seg["start"]), offset + float(seg["end"])
        parts = [p.strip() for p in re.split(r"(?<=[.!?])\s+", text) if p.strip()]
        total = sum(len(p.split()) for p in parts) or 1
        t = a
        for p in parts:
            d = (b - a) * len(p.split()) / total
            cues.append((round(t, 2), round(t + d, 2), p))
            t += d
    return cues


def html_unescape(text):
    import html
    text = re.sub(r"<!\[CDATA\[(.*?)\]\]>", r"\1", text, flags=re.S)
    return html.unescape(text).strip()


def main():
    import os
    parser = argparse.ArgumentParser()
    parser.add_argument("--pool", default="content/candidates/pool.json")
    parser.add_argument("--nasa-items", type=int, default=400, help="video NASA nuovi da controllare")
    parser.add_argument("--commons-items", type=int, default=120)
    parser.add_argument("--archive-items", type=int, default=400)
    parser.add_argument("--oxford-items", type=int, default=120, help="spezzoni Oxford da trascrivere con Whisper")
    args = parser.parse_args()

    pool = {"seen": [], "candidates": []}
    if os.path.exists(args.pool):
        pool = json.load(open(args.pool, encoding="utf-8"))
    else:  # primo giro: importa i vecchi file per data
        import glob
        for path in sorted(glob.glob(os.path.join(os.path.dirname(args.pool), "20*.json"))):
            pool["candidates"] += json.load(open(path, encoding="utf-8"))
    seen = set(pool["seen"])
    known = {c["id"] for c in pool["candidates"]}
    for c in pool["candidates"]:  # i video dei candidati importati sono già visti
        seen.add(c["source"] + ":" + urllib.parse.unquote(c["page_url"].rsplit("/", 1)[-1]))

    offset = dt.date.today().toordinal()
    new = nasa_candidates(seen, args.nasa_items, offset) + commons_candidates(seen, args.commons_items, offset)
    try:
        new += oxford_candidates(seen, args.oxford_items, offset)
    except Exception as e:
        print(f"Oxford non disponibile: {e}", file=sys.stderr)
    try:
        new += archive_candidates(seen, args.archive_items, offset)
    except Exception as e:  # un problema con l'Archive non deve fermare il resto
        print(f"Internet Archive non disponibile: {e}", file=sys.stderr)
    added = [c for c in new if c["id"] not in known]
    pool["candidates"] += added
    pool["seen"] = sorted(seen)
    os.makedirs(os.path.dirname(args.pool) or ".", exist_ok=True)
    with open(args.pool, "w", encoding="utf-8") as f:
        json.dump(pool, f, ensure_ascii=False, separators=(",", ":"))

    by_level = {}
    for c in pool["candidates"]:
        by_level[c["estimated_level"]] = by_level.get(c["estimated_level"], 0) + 1
    print(f"Nuovi spezzoni: {len(added)} · totale nel pool: {len(pool['candidates'])}")
    print("Pool per livello stimato:", by_level)


if __name__ == "__main__":
    main()
