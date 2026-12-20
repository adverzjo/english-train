#!/usr/bin/env python3
"""Raccoglie spezzoni di ascolto candidati da NASA Image and Video Library e Wikimedia Commons.

Per ogni video con sottotitoli in inglese:
  - scarica i sottotitoli (SRT/VTT) dalle API ufficiali,
  - li ricompone in frasi con il secondo di inizio e fine,
  - sceglie 1-2 spezzoni da 60-150 secondi con parlato continuo,
  - misura velocità (parole al minuto) e quota di parole rare, e stima il livello CEFR.

Il risultato va in content/candidates/<data>.json. Nessun contenuto entra nell'app
finché non viene scritto a mano (con domande ed esercizi) in EnglishTrain/Content/clips.json.

Uso: python3 tools/fetch_candidates.py --per-query 6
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

# Temi e parole di ricerca. Modificali liberamente.
NASA_QUERIES = {
    "tecnologia": ["engineers explain", "technology demonstration", "software", "robotics", "artificial intelligence"],
    "scienza": ["scientist explains", "climate", "mars rover", "james webb", "earth science"],
    "business": ["commercial space", "business in space", "industry partnership", "small business", "economy"],
    "carriera": ["career", "interns", "astronaut interview", "STEM education", "women in STEM"],
}
COMMONS_QUERIES = {
    "tecnologia": ["lecture technology", "open source software", "Wikimania talk", "computer science lecture"],
    "scienza": ["science lecture", "explains science", "documentary English"],
    "business": ["interview entrepreneur", "conference talk business", "economics lecture"],
    "quotidiano": ["interview English", "tutorial English", "presentation English"],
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

def nasa_candidates(per_query):
    results = []
    for theme, queries in NASA_QUERIES.items():
        for q in queries:
            try:
                data = get_json("https://images-api.nasa.gov/search", {"q": q, "media_type": "video", "page_size": 40})
            except Exception as e:
                print(f"NASA search '{q}' failed: {e}", file=sys.stderr)
                continue
            taken = 0
            for item in data.get("collection", {}).get("items", []):
                if taken >= per_query:
                    break
                meta = (item.get("data") or [{}])[0]
                nasa_id = meta.get("nasa_id")
                if not nasa_id:
                    continue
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
                if found:
                    results += found
                    taken += 1
                time.sleep(0.3)
    return results


# ---------- Wikimedia Commons ----------

COMMONS_API = "https://commons.wikimedia.org/w/api.php"


def commons_candidates(per_query):
    results = []
    for theme, queries in COMMONS_QUERIES.items():
        for q in queries:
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
            taken = 0
            for page in data.get("query", {}).get("pages", []):
                if taken >= per_query:
                    break
                title = page.get("title", "")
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
                if found:
                    results += found
                    taken += 1
                time.sleep(0.3)
    return results


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--per-query", type=int, default=4)
    parser.add_argument("--out", default=f"content/candidates/{dt.date.today().isoformat()}.json")
    args = parser.parse_args()

    candidates = nasa_candidates(args.per_query) + commons_candidates(args.per_query)
    seen, unique = set(), []
    for c in candidates:
        if c["id"] not in seen:
            seen.add(c["id"])
            unique.append(c)
    import os
    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(unique, f, ensure_ascii=False, indent=1)

    by_level = {}
    for c in unique:
        by_level[c["estimated_level"]] = by_level.get(c["estimated_level"], 0) + 1
    print(f"Spezzoni candidati: {len(unique)} → {args.out}")
    print("Per livello stimato:", by_level)


if __name__ == "__main__":
    main()
