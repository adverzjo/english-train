"""Rimette in minuscolo i sottotitoli scritti TUTTI IN MAIUSCOLO, lasciando le sigle."""
import re

ACRONYMS = {"NASA", "ISS", "JPL", "ESA", "USA", "UK", "EU", "AI", "STEM", "CEO", "GPS", "TV", "DNA",
            "CO2", "PhD", "SLS", "JWST", "LEO", "HQ", "GSFC", "JSC", "MSFC", "KSC", "PR", "HR", "IOT",
            "API", "CPU", "GPU", "PC", "UAV", "UTM", "FAA", "NOAA", "SBIR", "STTR", "R&D", "ROI", "KPI"}


def is_shouting(text):
    letters = [c for c in text if c.isalpha()]
    return len(letters) > 8 and sum(c.isupper() for c in letters) / len(letters) > 0.8


def fix_case(text, starts_sentence=True):
    if not is_shouting(text):
        return text
    out = text.lower()
    out = re.sub(r"\bi\b", "I", out)
    out = re.sub(r"\bi'(m|ve|ll|d)\b", lambda m: "I'" + m.group(1), out)
    # maiuscola a inizio frase
    out = re.sub(r"(^|[.!?]\s+)([a-z])", lambda m: m.group(1) + m.group(2).upper(), out)
    if not starts_sentence and out:
        out = out[0].lower() + out[1:] if not out.startswith("I ") else out

    def restore(m):
        word = m.group(0)
        up = word.upper()
        return next((a for a in ACRONYMS if a.upper() == up), word)
    out = re.sub(r"[A-Za-z0-9&]+", restore, out)
    for day in ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "January", "February",
                "March", "April", "June", "July", "August", "September", "October", "November", "December",
                "Mars", "Earth", "Moon", "America", "American", "English", "Europe", "Houston", "Florida", "California",
                "Artemis", "Apollo", "Webb", "Hubble", "Perseverance", "Curiosity", "Ingenuity", "Orion", "Washington"):
        out = re.sub(rf"\b{day.lower()}\b", day, out)
    return out
