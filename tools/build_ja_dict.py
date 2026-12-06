#!/usr/bin/env python3
"""Builds the Japanese dictionary (Opaline/Features/Study/Languages/Japanese/Data/dict.sqlite) from jmdict-simplified JSON (eng + rus) and kanjidic2-en."""
import glob
import json
import os
import sqlite3
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
raw = os.path.join(root, "data", "raw", "ja")
out = os.path.join(root, "Opaline", "Features", "Study", "Languages", "Japanese", "Data", "dict.sqlite")


def one(pattern):
    found = sorted(glob.glob(os.path.join(raw, pattern)))
    if not found:
        sys.exit(f"missing {pattern} in {raw}")
    return found[-1]


def senses(word):
    lines = []
    for s in word["sense"]:
        glosses = [g["text"] for g in s["gloss"]]
        if not glosses:
            continue
        tags = s["partOfSpeech"] + s["misc"]
        lines.append(" ".join(tags) + "\t" + "; ".join(glosses))
    return "\n".join(lines)


eng = json.load(open(one("jmdict-eng-*.json"), encoding="utf-8"))
rus = json.load(open(one("jmdict-rus-*.json"), encoding="utf-8"))
kanjidic = json.load(open(one("kanjidic2-en-*.json"), encoding="utf-8"))
ru_by_id = {w["id"]: senses(w) for w in rus["words"]}

if os.path.exists(out):
    os.remove(out)
db = sqlite3.connect(out)
db.executescript(
    """
    CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER, kanji TEXT, kana TEXT, pos TEXT, ru TEXT, en TEXT);
    CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, kana INTEGER NOT NULL, common INTEGER NOT NULL);
    CREATE TABLE kanji(ch TEXT PRIMARY KEY, onyomi TEXT, kunyomi TEXT, meaning TEXT, grade INTEGER, jlpt INTEGER, strokes INTEGER, freq INTEGER);
    """
)

seen = set()
rows, forms = [], []
for w in eng["words"]:
    wid = int(w["id"])
    seen.add(w["id"])
    common = int(any(k["common"] for k in w["kanji"]) or any(k["common"] for k in w["kana"]))
    pos = sorted({p for s in w["sense"] for p in s["partOfSpeech"]})
    rows.append((wid, common, "、".join(k["text"] for k in w["kanji"]), "、".join(k["text"] for k in w["kana"]),
                 " ".join(pos), ru_by_id.get(w["id"], ""), senses(w)))
    for k in w["kanji"]:
        forms.append((k["text"], wid, 0, int(k["common"])))
    for k in w["kana"]:
        forms.append((k["text"], wid, 1, int(k["common"])))
for w in rus["words"]:
    if w["id"] in seen:
        continue
    wid = int(w["id"])
    common = int(any(k["common"] for k in w["kanji"]) or any(k["common"] for k in w["kana"]))
    pos = sorted({p for s in w["sense"] for p in s["partOfSpeech"]})
    rows.append((wid, common, "、".join(k["text"] for k in w["kanji"]), "、".join(k["text"] for k in w["kana"]),
                 " ".join(pos), senses(w), ""))
    for k in w["kanji"]:
        forms.append((k["text"], wid, 0, int(k["common"])))
    for k in w["kana"]:
        forms.append((k["text"], wid, 1, int(k["common"])))

db.executemany("INSERT INTO entry VALUES (?,?,?,?,?,?,?)", rows)
db.executemany("INSERT INTO form VALUES (?,?,?,?)", forms)

krows = []
for c in kanjidic["characters"]:
    rm = c.get("readingMeaning") or {}
    on, kun, mean = [], [], []
    for g in rm.get("groups", []):
        for r in g.get("readings", []):
            if r["type"] == "ja_on":
                on.append(r["value"])
            elif r["type"] == "ja_kun":
                kun.append(r["value"])
        for m in g.get("meanings", []):
            if m["lang"] == "en":
                mean.append(m["value"])
    misc = c.get("misc") or {}
    strokes = (misc.get("strokeCounts") or [0])[0]
    krows.append((c["literal"], "、".join(on), "、".join(kun), "; ".join(mean), misc.get("grade"),
                  misc.get("jlptLevel"), strokes, misc.get("frequency")))
db.executemany("INSERT INTO kanji VALUES (?,?,?,?,?,?,?,?)", krows)

db.execute("CREATE INDEX form_text ON form(text)")
db.commit()
db.execute("VACUUM")
db.close()
print(f"{len(rows)} entries, {len(forms)} forms, {len(krows)} kanji, {os.path.getsize(out) // 1024 // 1024} MB")
