#!/usr/bin/env python3
"""Builds the Korean dictionary for the study layer from the NIKL Basic Korean Dictionary (krdict) XML.

Source: https://krdict.korean.go.kr via github.com/spellcheck-ko/korean-dict-nikl-krdict, CC BY-SA 2.0 KR.
Input: data/raw/ko/*.xml. Output: Opaline/Features/Study/Languages/Korean/Data/ko.sqlite.

Tables
  entry(id, word, homonym, pos, level, origin, pron, ru, en, ja)
    ru: one sense per line, "lemma<TAB>definition"; en and ja: one lemma per line
    level: 1 beginner, 2 intermediate, 3 advanced, 0 unrated
  form(text, entry): lookup key, the written form without the affix hyphen
"""
import glob
import io
import os
import re
import sqlite3
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "data", "raw", "ko")
OUT = os.path.join(ROOT, "Opaline", "Features", "Study", "Languages", "Korean", "Data", "ko.sqlite")
LEVEL = {"초급": 1, "중급": 2, "고급": 3}


ATTR = re.compile(r'val="([^"]*)"')
BARE_AMP = re.compile(r'&(?!(?:[a-zA-Z]+|#[0-9]+|#x[0-9a-fA-F]+);)')


def sanitized(path):
    """Some source attributes hold raw < and & characters; escape them so the XML parses."""
    text = open(path, encoding="utf-8").read()

    def fix(m):
        v = BARE_AMP.sub("&amp;", m.group(1)).replace("<", "&lt;").replace(">", "&gt;")
        return 'val="' + v + '"'
    return io.BytesIO(ATTR.sub(fix, text).encode("utf-8"))


def feats(el):
    return {f.get("att"): f.get("val") for f in el.findall("feat")}


def main():
    files = sorted(glob.glob(os.path.join(RAW, "*.xml")), key=lambda p: int(os.path.basename(p).split(".")[0]))
    if not files:
        sys.exit("no XML in " + RAW)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    if os.path.exists(OUT):
        os.remove(OUT)
    db = sqlite3.connect(OUT)
    db.execute("CREATE TABLE entry(id INTEGER PRIMARY KEY, word TEXT, homonym INTEGER, pos TEXT, level INTEGER,"
               " origin TEXT, pron TEXT, ru TEXT, en TEXT, ja TEXT)")
    db.execute("CREATE TABLE form(text TEXT, entry INTEGER)")
    count = 0
    for path in files:
        for _, el in ET.iterparse(sanitized(path), events=("end",)):
            if el.tag != "LexicalEntry":
                continue
            top = feats(el)
            if top.get("lexicalUnit") != "단어":
                el.clear()
                continue
            lemma = feats(el.find("Lemma")) if el.find("Lemma") is not None else {}
            word = (lemma.get("writtenForm") or "").strip()
            if not word:
                el.clear()
                continue
            pron = ""
            for wf in el.findall("WordForm"):
                f = feats(wf)
                if f.get("type") == "발음" and f.get("pronunciation"):
                    pron = f["pronunciation"]
                    break
            ru, en, ja = [], [], []
            for sense in el.findall("Sense"):
                for eq in sense.findall("Equivalent"):
                    f = feats(eq)
                    lang, lem, definition = f.get("language"), (f.get("lemma") or "").strip(), (f.get("definition") or "").strip()
                    if not lem and not definition:
                        continue
                    if lang == "러시아어":
                        ru.append(lem.replace("\t", " ") + "\t" + definition.replace("\t", " "))
                    elif lang == "영어" and lem:
                        en.append(lem)
                    elif lang == "일본어" and lem:
                        ja.append(lem)
            if not ru and not en:
                el.clear()
                continue
            eid = int(el.get("val"))
            db.execute("INSERT OR REPLACE INTO entry VALUES(?,?,?,?,?,?,?,?,?,?)", (
                eid, word, int(top.get("homonym_number") or 0), top.get("partOfSpeech") or "",
                LEVEL.get(top.get("vocabularyLevel"), 0), top.get("origin") or "", pron,
                "\n".join(ru), "\n".join(en), "\n".join(ja)))
            key = word.strip("-").replace("^", "").replace(" ", "")
            if key:
                db.execute("INSERT INTO form VALUES(?,?)", (key, eid))
            count += 1
            el.clear()
        print(os.path.basename(path), count, flush=True)
    db.execute("CREATE INDEX form_text ON form(text)")
    db.commit()
    db.execute("VACUUM")
    db.close()
    print("entries", count, "size", os.path.getsize(OUT) // 1024, "KB")


if __name__ == "__main__":
    main()
