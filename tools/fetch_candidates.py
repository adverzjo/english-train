#!/usr/bin/env python3
"""Raccoglie spezzoni di ascolto candidati da NASA Image and Video Library e Wikimedia Commons.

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
                    sentences.append({"text": sentence, "start": round(buf_start, 2), "end": round(last_end, 2)})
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


def main():
    import os
    parser = argparse.ArgumentParser()
    parser.add_argument("--pool", default="content/candidates/pool.json")
    parser.add_argument("--nasa-items", type=int, default=400, help="video NASA nuovi da controllare")
    parser.add_argument("--commons-items", type=int, default=120)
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
        seen.add(("nasa:" if c["source"] == "nasa" else "commons:") + c["page_url"].rsplit("/", 1)[-1])

    offset = dt.date.today().toordinal()
    new = nasa_candidates(seen, args.nasa_items, offset) + commons_candidates(seen, args.commons_items, offset)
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
