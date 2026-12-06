#!/usr/bin/env python3
"""Builds the «Частые слова» card decks of the study tab for languages other than Japanese.

English: the New General Service List 1.2 (Browne, Culligan, Phillips, CC BY-SA 4.0), data/raw/en/ngsl-stats.csv,
         in frequency order, with Russian meanings, IPA and examples from the English dictionary (en.sqlite).
Korean:  beginner and intermediate words of the NIKL Basic Korean Dictionary (ko.sqlite), beginner first.
Output:  Opaline/Features/Moji/Resources/WordDeck/moji-word-deck-<lang>.json in the Moji deck format.
"""
import csv
import json
import os
import re
import sqlite3

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STUDY = os.path.join(ROOT, "Opaline", "Features", "Study", "Languages")
OUT = os.path.join(ROOT, "Opaline", "Features", "Moji", "Resources", "WordDeck")
SECTION = 100
BAD = re.compile(r"[|\[\]()*]")

POS_EN = {"noun": "noun", "verb": "verb", "adj": "adj_i", "adv": "adverb", "pron": "pronoun", "conj": "conjunction",
          "intj": "interjection", "num": "number", "phrase": "expression"}
POS_KO = {"명사": "noun", "대명사": "pronoun", "수사": "number", "동사": "verb", "형용사": "adj_i", "부사": "adverb",
          "관형사": "adj_pn", "감탄사": "interjection", "조사": "particle", "의존 명사": "noun"}


def short(glosses, limit=2, chars=70):
    out = []
    for g in glosses:
        g = g.strip().rstrip(";,.")
        if g and g not in out:
            out.append(g)
        if len(out) >= limit:
            break
    text = "; ".join(out)
    return text if len(text) <= chars else text[:chars].rsplit(" ", 1)[0] + "…"


def example_tokens(sentence, forms):
    if BAD.search(sentence):
        return None
    pieces = re.split(r"(\s+)", sentence.strip())
    marked = False
    for i, p in enumerate(pieces):
        core = re.sub(r"[^\w']", "", p).lower()
        if not marked and core in forms:
            pieces[i] = "*" + p
            marked = True
    return "|".join(pieces) if marked else None


def english():
    db = sqlite3.connect(os.path.join(STUDY, "English", "Data", "en.sqlite"))
    words = []
    with open(os.path.join(ROOT, "data", "raw", "en", "ngsl-stats.csv"), encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            lemma = row["Lemma"].strip()
            if not lemma:
                continue
            rows = db.execute(
                "SELECT e.id, e.word, e.pos, e.ru, e.rank FROM form f JOIN entry e ON e.id = f.entry "
                "WHERE f.text = ? AND f.tag = '' ORDER BY e.rank DESC", (lemma.lower(),)).fetchall()
            rows = [r for r in rows if r[1] == lemma or r[1].lower() == lemma] or rows
            if not rows:
                continue
            senses, example, pos = [], None, None
            forms = {lemma.lower()} | {t for (t,) in db.execute("SELECT text FROM form WHERE entry = ?", (rows[0][0],))}
            for _, _, p, ru, _ in rows[:2]:
                pos = pos or POS_EN.get(p)
                for line in ru.split("\n"):
                    gloss, _, note = line.partition("\t")
                    senses.append(gloss)
                    if example is None and " " in note:
                        text, _, tr = note.partition(" ")
                        tokens = example_tokens(text, forms)
                        if tokens and len(text) <= 90:
                            example = {"ja": tokens, "ru": tr.strip(), "en": text.strip()}
            ru = short(senses)
            if not ru:
                continue
            ipa = db.execute("SELECT ipa FROM ipa WHERE word = ?", (lemma.lower(),)).fetchone()
            rank = len(words) + 1
            word = {"id": f"en{rank}", "w": lemma, "r": "[" + ipa[0] + "]" if ipa else lemma, "en": lemma, "ru": ru,
                    "rank": rank, "sec": (rank - 1) // SECTION + 1}
            if pos:
                word["pos"] = pos
            if example:
                word["ex"] = [example]
            words.append(word)
    credits = [{"en": "New General Service List 1.2, Browne, Culligan and Phillips, CC BY-SA 4.0",
                "ru": "New General Service List 1.2, Browne, Culligan и Phillips, CC BY-SA 4.0"},
               {"en": "Russian Wiktionary via kaikki.org and WikDict, CC BY-SA", "ru": "Русский Викисловарь через kaikki.org и WikDict, CC BY-SA"},
               {"en": "CMU Pronouncing Dictionary via ipa-dict", "ru": "CMU Pronouncing Dictionary через ipa-dict"}]
    return words, credits


def korean():
    db = sqlite3.connect(os.path.join(STUDY, "Korean", "Data", "ko.sqlite"))
    words = []
    seen = set()
    for wid, word, pos, level, ru, en in db.execute(
            "SELECT id, word, pos, level, ru, en FROM entry WHERE level IN (1, 2) ORDER BY level, length(word), id"):
        if word in seen or pos in ("어미", "접사"):
            continue
        lemmas = [line.split("\t")[0] for line in (ru or "").split("\n") if line.strip()]
        ru_text = short(lemmas)
        en_text = short((en or "").split("\n"))
        if not ru_text or not en_text:
            continue
        seen.add(word)
        rank = len(words) + 1
        item = {"id": f"ko{rank}", "w": word, "r": word, "en": en_text, "ru": ru_text, "rank": rank,
                "sec": (rank - 1) // SECTION + 1}
        if POS_KO.get(pos):
            item["pos"] = POS_KO[pos]
        words.append(item)
    credits = [{"en": "Basic Korean Dictionary of the National Institute of Korean Language, CC BY-SA 2.0 KR",
                "ru": "Базовый словарь корейского языка Национального института корейского языка, CC BY-SA 2.0 KR"}]
    return words, credits


def main():
    for lang, build in (("en", english), ("ko", korean)):
        words, credits = build()
        path = os.path.join(OUT, f"moji-word-deck-{lang}.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"version": 2, "credits": credits, "words": words}, f, ensure_ascii=False, separators=(",", ":"))
        print(lang, len(words), "words", sum(1 for w in words if "ex" in w), "with examples", os.path.getsize(path) // 1024, "KB")


if __name__ == "__main__":
    main()
