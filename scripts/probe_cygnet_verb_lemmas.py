#!/usr/bin/env python3
"""Read-only diagnostic against Cygnet's published SQLite and provenance databases."""
import gzip
import shutil
import sqlite3
import urllib.request
from pathlib import Path

RELEASE = "2026.12.05"
BASE = f"https://github.com/omwn/cygnet/releases/download/{RELEASE}"
FILES = {
    "cygnet.db": f"{BASE}/cygnet.db.gz",
    "provenance.db": f"{BASE}/provenance.db.gz",
}
for name, url in FILES.items():
    archive = Path(f"/tmp/{name}.gz")
    database = Path(f"/tmp/{name}")
    print(f"Downloading {name}...")
    urllib.request.urlretrieve(url, archive)
    print(f"Downloaded {archive.stat().st_size:,} bytes")
    with gzip.open(archive, "rb") as source, database.open("wb") as target:
        shutil.copyfileobj(source, target)

con = sqlite3.connect("/tmp/cygnet.db")
con.row_factory = sqlite3.Row
prov = sqlite3.connect("/tmp/provenance.db")
prov.row_factory = sqlite3.Row

query = """
SELECT e1.rowid AS source_entry, s1.rowid AS source_sense,
       f1.form AS source_lemma, l1.code AS source_language,
       e2.rowid AS target_entry, s2.rowid AS target_sense,
       f2.form AS target_lemma, l2.code AS target_language,
       sy.rowid AS synset_rowid, sy.ili, sy.pos
FROM forms f1
JOIN entries e1 ON f1.entry_rowid = e1.rowid
JOIN languages l1 ON e1.language_rowid = l1.rowid
JOIN senses s1 ON s1.entry_rowid = e1.rowid
JOIN synsets sy ON s1.synset_rowid = sy.rowid
JOIN senses s2 ON s2.synset_rowid = sy.rowid
JOIN entries e2 ON s2.entry_rowid = e2.rowid
JOIN languages l2 ON e2.language_rowid = l2.rowid
JOIN forms f2 ON f2.entry_rowid = e2.rowid
WHERE l1.code = ? AND f1.normalized_form = ? AND f1.rank = 0
  AND e1.pos = 'VERB' AND sy.pos = 'VERB'
  AND l2.code = ? AND f2.normalized_form = ? AND f2.rank = 0
  AND e2.pos = 'VERB'
ORDER BY s1.sense_index, f2.form
"""
matches = []
for src_lang, src, tgt_lang, tgt in [
    ("en", "be", "nl", "zijn"),
    ("de", "sein", "nl", "zijn"),
    ("ru", "быть", "nl", "zijn"),
]:
    rows = con.execute(query, (src_lang, src, tgt_lang, tgt)).fetchall()
    print(f"\n=== {src_lang}:{src} -> {tgt_lang}:{tgt} ===")
    print(f"Verified shared VERB lemma synsets: {len(rows)}")
    for row in rows:
        item = dict(row)
        matches.append(item)
        print({key: item[key] for key in (
            "source_lemma", "source_language", "target_lemma",
            "target_language", "ili", "pos"
        )})

print("\n=== Provenance for the shared existence concept (ILI i34708) ===")
selected = con.execute("""
SELECT DISTINCT e.rowid AS entry_rowid, s.rowid AS sense_rowid,
       sy.rowid AS synset_rowid, f.form, l.code AS language, e.pos
FROM forms f
JOIN entries e ON f.entry_rowid=e.rowid
JOIN languages l ON e.language_rowid=l.rowid
JOIN senses s ON s.entry_rowid=e.rowid
JOIN synsets sy ON s.synset_rowid=sy.rowid
WHERE sy.ili='i34708' AND e.pos='VERB'
  AND ((l.code='en' AND f.normalized_form='be')
    OR (l.code='de' AND f.normalized_form='sein')
    OR (l.code='ru' AND f.normalized_form='быть')
    OR (l.code='nl' AND f.normalized_form='zijn'))
  AND f.rank=0
""").fetchall()

for item in selected:
    print(f"\n{item['language']}:{item['form']} (entry {item['entry_rowid']}, sense {item['sense_rowid']}, synset {item['synset_rowid']})")
    rows = prov.execute("""
    SELECT pt.name AS item_type, pr.code AS source, p.version, p.original_id
    FROM provenance p
    JOIN prov_tables pt ON p.table_rowid=pt.rowid
    JOIN prov_resources pr ON p.resource_rowid=pr.rowid
    WHERE (pt.name='entries' AND p.item_rowid=?)
       OR (pt.name='senses' AND p.item_rowid=?)
       OR (pt.name='synsets' AND p.item_rowid=?)
    ORDER BY pt.name, pr.code
    """, (item["entry_rowid"], item["sense_rowid"], item["synset_rowid"])).fetchall()
    for row in rows:
        print(dict(row))

print("\n=== Source metadata for relevant resources ===")
resource_codes = sorted({
    row["source"]
    for item in selected
    for row in prov.execute("""
      SELECT DISTINCT pr.code AS source
      FROM provenance p
      JOIN prov_resources pr ON p.resource_rowid=pr.rowid
      WHERE p.item_rowid IN (?, ?, ?)
    """, (item["entry_rowid"], item["sense_rowid"], item["synset_rowid"]))
})
for code in resource_codes:
    row = con.execute("""
    SELECT code, version, label, url, citation, licence
    FROM resources WHERE code=?
    """, (code,)).fetchone()
    print(dict(row) if row else {"code": code, "metadata": "not found"})

con.close()
prov.close()
