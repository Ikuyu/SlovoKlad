#!/usr/bin/env python3
"""Read-only diagnostic against the published Cygnet SQLite database."""
import gzip
import shutil
import sqlite3
import urllib.request
from pathlib import Path

URL = "https://github.com/omwn/cygnet/releases/download/2026.12.05/cygnet.db.gz"
ARCHIVE = Path("/tmp/cygnet.db.gz")
DB = Path("/tmp/cygnet.db")

print("Downloading Cygnet 2026.12.05 database...")
urllib.request.urlretrieve(URL, ARCHIVE)
print(f"Downloaded {ARCHIVE.stat().st_size:,} bytes")
with gzip.open(ARCHIVE, "rb") as source, DB.open("wb") as target:
    shutil.copyfileobj(source, target)

con = sqlite3.connect(DB)
con.row_factory = sqlite3.Row
print("\nAvailable language codes:")
print(", ".join(row[0] for row in con.execute("SELECT code FROM languages ORDER BY code")))

query = """
SELECT f1.form AS source_lemma, l1.code AS source_language,
       f2.form AS target_lemma, l2.code AS target_language,
       s1.sense_index AS source_sense, s2.sense_index AS target_sense,
       sy.ili, sy.pos,
       GROUP_CONCAT(DISTINCT d.definition) AS definitions
FROM forms f1
JOIN entries e1 ON f1.entry_rowid = e1.rowid
JOIN languages l1 ON e1.language_rowid = l1.rowid
JOIN senses s1 ON s1.entry_rowid = e1.rowid
JOIN synsets sy ON s1.synset_rowid = sy.rowid
JOIN senses s2 ON s2.synset_rowid = sy.rowid
JOIN entries e2 ON s2.entry_rowid = e2.rowid
JOIN languages l2 ON e2.language_rowid = l2.rowid
JOIN forms f2 ON f2.entry_rowid = e2.rowid
LEFT JOIN definitions d ON d.synset_rowid = sy.rowid AND d.language_rowid = l1.rowid
WHERE l1.code = ? AND f1.normalized_form = ?
  AND f1.rank = 0 AND e1.pos = 'VERB' AND sy.pos = 'VERB'
  AND l2.code = ? AND f2.normalized_form = ?
  AND f2.rank = 0 AND e2.pos = 'VERB'
GROUP BY f1.form, l1.code, f2.form, l2.code, s1.sense_index,
         s2.sense_index, sy.ili, sy.pos
ORDER BY s1.sense_index, f2.form
"""
for src_lang, src, tgt_lang, tgt in [
    ("en", "be", "nl", "zijn"),
    ("de", "sein", "nl", "zijn"),
    ("ru", "быть", "nl", "zijn"),
]:
    rows = con.execute(query, (src_lang, src, tgt_lang, tgt)).fetchall()
    print(f"\n=== {src_lang}:{src} -> {tgt_lang}:{tgt} ===")
    print(f"Verified shared VERB synsets: {len(rows)}")
    for row in rows:
        print(dict(row))

print("\nCandidate Dutch verb lemmas for all English 'be' verb senses:")
rows = con.execute("""
SELECT DISTINCT f2.form, sy.ili, sy.pos, s1.sense_index
FROM forms f1
JOIN entries e1 ON f1.entry_rowid=e1.rowid
JOIN languages l1 ON e1.language_rowid=l1.rowid
JOIN senses s1 ON s1.entry_rowid=e1.rowid
JOIN synsets sy ON sy.rowid=s1.synset_rowid
JOIN senses s2 ON s2.synset_rowid=sy.rowid
JOIN entries e2 ON e2.rowid=s2.entry_rowid
JOIN languages l2 ON l2.rowid=e2.language_rowid
JOIN forms f2 ON f2.entry_rowid=e2.rowid
WHERE l1.code='en' AND f1.normalized_form='be' AND f1.rank=0
  AND e1.pos='VERB' AND sy.pos='VERB'
  AND l2.code='nl' AND e2.pos='VERB' AND f2.rank=0
ORDER BY s1.sense_index, f2.form
""").fetchall()
for row in rows:
    print(dict(row))
con.close()
