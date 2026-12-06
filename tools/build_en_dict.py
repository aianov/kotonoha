#!/usr/bin/env python3
"""Builds the English dictionary for the study layer.

Sources, all in data/raw/en:
  ruwikt-en.jsonl        English words of the Russian Wiktionary as extracted by kaikki.org (wiktextract),
                         CC BY-SA 4.0 and GFDL. Russian definitions, examples, British and American IPA, word forms.
  wikdict-en-ru.sqlite3  WikDict English to Russian translations (download.wikdict.com), CC BY-SA.
  ipa-en_US.txt          open-dict-data/ipa-dict en_US (from the CMU Pronouncing Dictionary), MIT.
Output: Opaline/Features/Study/Languages/English/Data/en.sqlite.

Tables
  entry(id, word, pos, pron, ru, rank)
    ru: one sense per line, "glosses<TAB>note"; the note is an example or the English sense description
    pron: "брит. [..]  амер. [..]" from the Wiktionary
    rank: how prominent the word is, used to order entries of one spelling
  form(text, entry, tag): lowercase lookup key; tag names the inflection ("" for the word itself)
  ipa(word, ipa): American pronunciation of any written form, inflected ones included
"""
import json
import os
import re
import sqlite3
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "data", "raw", "en")
OUT = os.path.join(ROOT, "Opaline", "Features", "Study", "Languages", "English", "Data", "en.sqlite")

POS_WIKDICT = {
    "Noun": "noun", "Verb": "verb", "Adjective": "adj", "Adverb": "adv", "Pronoun": "pron", "Preposition": "prep",
    "Conjunction": "conj", "Interjection": "intj", "Numeral": "num", "Number": "num", "Phrase": "phrase",
    "Idiom": "phrase", "Proverb": "phrase", "Article": "article", "Determiner": "pron", "Particle": "particle",
    "Contraction": "phrase", "Proper noun": "name", "ProperNoun": "name",
}
POS_RUWIKT = {"interj": "intj", "onomatopeia": "intj", "unknown": ""}

FORM_TAGS = [
    ({"third-person", "singular"}, "3sg"),
    ({"past", "participle"}, "pp"),
    ({"past"}, "past"),
    ({"gerund"}, "ing"),
    ({"present", "participle"}, "ing"),
    ({"plural"}, "pl"),
    ({"comparative"}, "cmp"),
    ({"superlative"}, "sup"),
]

WIKI_LINK = re.compile(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]")
SPACES = re.compile(r"\s+")
FORM_OF = re.compile(r"^(?:\S+\s+)?форма\s+(.+?)\s+(глагола|существительного|прилагательного|наречия|местоимения)\s+([A-Za-z' -]+?)\.?$")
FORM_OF_TAGS = [("причаст", "pp"), ("прошедш", "past"), ("множеств", "pl"), ("треть", "3sg"), ("сравнит", "cmp"),
                ("превосход", "sup"), ("герунд", "ing"), ("настоящ", "ing")]
FORM_OF_POS = {"глагола": "verb", "существительного": "noun", "прилагательного": "adj", "наречия": "adv", "местоимения": "pron"}
REDUCED = {"a", "the", "of", "to", "from", "an", "and", "as", "at", "for", "or", "than", "but", "was", "can"}
VOWELS = "aæɑɒɔəɛɝɚɪiʊuʌeo"


def strip_stress(s):
    return unicodedata.normalize("NFC", "".join(c for c in unicodedata.normalize("NFD", s) if c != "́"))


def clean(s):
    return SPACES.sub(" ", strip_stress(WIKI_LINK.sub(r"\1", s))).strip()


def form_tag(tags):
    tags = set(tags or [])
    for need, name in FORM_TAGS:
        if need <= tags:
            return name
    return None


def fix_ipa(word, ipa):
    """CMU based IPA writes stressed and unstressed AH alike; stressed is ʌ. Monosyllables need no stress mark."""
    nuclei = re.findall("[" + VOWELS + "]+", ipa)
    if len(nuclei) <= 1:
        ipa = ipa.replace("ˈ", "").replace("ˌ", "")
        return ipa if word in REDUCED else ipa.replace("ə", "ʌ")
    out, stressed = [], False
    for ch in ipa:
        if ch in "ˈ":
            stressed = True
        elif ch in "ˌ.":
            stressed = False
        if ch == "ə" and stressed:
            ch = "ʌ"
        out.append(ch)
    return "".join(out)


def form_of(gloss):
    m = FORM_OF.match(gloss)
    if not m:
        return None
    what, pos, lemma = m.group(1), FORM_OF_POS[m.group(2)], m.group(3).strip()
    for key, tag in FORM_OF_TAGS:
        if key in what:
            return lemma, tag, pos
    return lemma, "form", pos


def first_ipa(s):
    m = re.search(r"\[[^\]]+\]", s or "")
    return m.group(0) if m else ""


def pron_of(sounds):
    uk = us = plain = ""
    for snd in sounds or []:
        ipa = first_ipa(snd.get("ipa"))
        if not ipa or "plural" in (snd.get("tags") or []):
            continue
        raw = " ".join(snd.get("raw_tags") or [])
        if not uk and "брит" in raw:
            uk = ipa
        elif not us and ("амер" in raw or "США" in raw):
            us = ipa
        elif not plain and not raw.strip():
            plain = ipa
    if uk or us:
        return "  ".join(p for p in ["брит. " + uk if uk else "", "амер. " + us if us else ""] if p)
    return plain


def main():
    entries = {}  # (lower word, pos) -> dict
    form_links = []  # (form, lemma, tag) from definitions like «форма прошедшего времени глагола leave»

    def entry(word, pos):
        key = (word.lower(), pos)
        e = entries.get(key)
        if e is None:
            e = {"word": word, "pos": pos, "pron": "", "ru": [], "wd": [], "forms": {}, "rank": 0.0, "wikt": False}
            entries[key] = e
        return e

    with open(os.path.join(RAW, "ruwikt-en.jsonl"), encoding="utf-8") as f:
        for line in f:
            w = json.loads(line)
            word = w["word"].strip()
            if not word or word.startswith("-") or word.endswith("-"):
                continue
            senses = []
            for s in w.get("senses", []):
                gloss = clean("; ".join(g for g in s.get("glosses", []) if g))
                if not gloss:
                    continue
                link = form_of(gloss)
                if link:
                    form_links.append((word.lower(),) + link)
                    continue
                note = ""
                for ex in s.get("examples", [])[:1]:
                    text = clean(ex.get("text", ""))
                    tr = clean(ex.get("translation", ""))
                    if text and len(text) <= 110:
                        note = text + (" " + tr if tr else "")
                senses.append((gloss, note))
            if not senses:
                continue
            pos = POS_RUWIKT.get(w.get("pos", ""), w.get("pos", ""))
            e = entry(word, pos)
            e["wikt"] = True
            e["ru"].extend(senses)
            e["pron"] = e["pron"] or pron_of(w.get("sounds"))
            for fm in w.get("forms", []) or []:
                text = (fm.get("form") or "").strip()
                tag = form_tag(fm.get("tags"))
                if text and tag and text.lower() != word.lower() and " " not in text:
                    e["forms"].setdefault(text.lower(), tag)

    by_word = {}
    for (lw, pos), e in entries.items():
        by_word.setdefault(lw, []).append(e)
    for form, lemma, tag, pos in form_links:
        for e in by_word.get(lemma.lower(), []):
            if e["ru"] and e["pos"] == pos and form != lemma.lower():
                e["forms"].setdefault(form, tag)

    db = sqlite3.connect(os.path.join(RAW, "wikdict-en-ru.sqlite3"))
    rows = db.execute("SELECT lexentry, written_rep, sense, trans_list, score, importance FROM translation WHERE is_good")
    for lexentry, word, sense, trans, score, importance in rows:
        word = (word or "").strip()
        parts = (lexentry or "").split("__")
        pos = POS_WIKDICT.get(parts[1] if len(parts) > 2 else "", "")
        if not word or pos == "name" and not word[:1].isupper():
            continue
        words = []
        for t in (trans or "").split(" | "):
            t = clean(t)
            if t and t not in words:
                words.append(t)
        if not words:
            continue
        e = entry(word, pos)
        e["wd"].append((importance or 0.0, score or 0.0, ", ".join(words), clean(sense or "")))
        e["rank"] = max(e["rank"], importance or 0.0)
    db.close()

    if os.path.exists(OUT):
        os.remove(OUT)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    out = sqlite3.connect(OUT)
    out.executescript(
        """
        CREATE TABLE entry(id INTEGER PRIMARY KEY, word TEXT, pos TEXT, pron TEXT, ru TEXT, rank INTEGER);
        CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, tag TEXT NOT NULL);
        CREATE TABLE ipa(word TEXT PRIMARY KEY, ipa TEXT NOT NULL) WITHOUT ROWID;
        """
    )
    erows, frows = [], []
    for i, e in enumerate(sorted(entries.values(), key=lambda e: (e["word"].lower(), e["pos"])), start=1):
        senses = list(e["ru"])
        known = " ".join(g for g, _ in senses)
        extra = sorted(e["wd"], key=lambda x: (-x[0], -x[1]))
        limit = 6 if senses else 12
        for _, _, words, desc in extra:
            if len([s for s in senses if s[1] == "" or not e["wikt"]]) >= limit + len(e["ru"]):
                break
            if e["wikt"] and all(w in known for w in words.split(", ")):
                continue
            senses.append((words, desc))
            known += " " + words
        if not senses:
            continue
        rank = int(e["rank"] * 100) + (1000 if e["wikt"] else 0) + min(len(e["ru"]), 20) * 10
        erows.append((i, e["word"], e["pos"], e["pron"], "\n".join(g + "\t" + n for g, n in senses), rank))
        frows.append((e["word"].lower(), i, ""))
        for text, tag in e["forms"].items():
            frows.append((text, i, tag))
    out.executemany("INSERT INTO entry VALUES (?,?,?,?,?,?)", erows)
    out.executemany("INSERT INTO form VALUES (?,?,?)", frows)

    irows = {}
    with open(os.path.join(RAW, "ipa-en_US.txt"), encoding="utf-8") as f:
        for line in f:
            word, _, ipa = line.rstrip("\n").partition("\t")
            ipa = fix_ipa(word.lower(), ipa.split(",")[0].strip().strip("/").replace("ɹ", "r").replace("ɫ", "l"))
            if word and ipa and word.lower() not in irows:
                irows[word.lower()] = ipa
    out.executemany("INSERT INTO ipa VALUES (?,?)", irows.items())

    out.execute("CREATE INDEX form_text ON form(text)")
    out.commit()
    out.execute("VACUUM")
    out.close()
    print(f"{len(erows)} entries, {len(frows)} forms, {len(irows)} pronunciations, {os.path.getsize(OUT) // 1024 // 1024} MB")


if __name__ == "__main__":
    main()
