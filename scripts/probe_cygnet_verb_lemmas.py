#!/usr/bin/env python3
"""Measure conservative Cygnet verb-lemma coverage for packaged datasets."""
import gzip
import json
import shutil
import sqlite3
import urllib.request
from collections import Counter
from pathlib import Path

RELEASE = "2026.12.05"
BASE = f"https://github.com/omwn/cygnet/releases/download/{RELEASE}"
for name in ("cygnet.db", "provenance.db"):
    archive = Path(f"/tmp/{name}.gz")
    database = Path(f"/tmp/{name}")
    urllib.request.urlretrieve(f"{BASE}/{name}.gz", archive)
    with gzip.open(archive, "rb") as source, database.open("wb") as target:
        shutil.copyfileobj(source, target)

con = sqlite3.connect("/tmp/cygnet.db")
prov = sqlite3.connect("/tmp/provenance.db")

matches_query = """
SELECT e1.rowid, s1.rowid, f1.form, e2.rowid, s2.rowid, f2.form,
       sy.rowid, sy.ili
FROM forms f1
JOIN entries e1 ON f1.entry_rowid=e1.rowid
JOIN languages l1 ON e1.language_rowid=l1.rowid
JOIN senses s1 ON s1.entry_rowid=e1.rowid
JOIN synsets sy ON s1.synset_rowid=sy.rowid
JOIN senses s2 ON s2.synset_rowid=sy.rowid
JOIN entries e2 ON s2.entry_rowid=e2.rowid
JOIN languages l2 ON e2.language_rowid=l2.rowid
JOIN forms f2 ON f2.entry_rowid=e2.rowid
WHERE l1.code=? AND f1.normalized_form=? AND f1.rank=0
  AND e1.pos='VERB' AND sy.pos='VERB'
  AND l2.code=? AND e2.pos='VERB' AND f2.rank=0
"""
source_query = """
SELECT DISTINCT pr.code
FROM provenance p
JOIN prov_tables pt ON p.table_rowid=pt.rowid
JOIN prov_resources pr ON p.resource_rowid=pr.rowid
WHERE (pt.name='entries' AND p.item_rowid=?)
   OR (pt.name='senses' AND p.item_rowid=?)
"""
source_cache = {}

def verified_sources(entry_id, sense_id):
    key = (entry_id, sense_id)
    if key not in source_cache:
        source_cache[key] = {
            row[0] for row in prov.execute(source_query, key)
        }
    return source_cache[key]

def clean_lemma(value):
    return value.strip().casefold()

target = "nl"
root = Path("data/verb_tables/initial")
for path in sorted(root.glob("*.json")):
    document = json.loads(path.read_text(encoding="utf-8"))
    language = document.get("language", "").lower()
    if not language or language == target:
        continue

    total = matched = ambiguous = no_match = 0
    examples = []
    for record in document.get("verbs", []):
        lemma = str(record.get("infinitive", "")).strip()
        if not lemma:
            continue
        total += 1
        rows = con.execute(matches_query, (language, clean_lemma(lemma), target)).fetchall()
        counts = Counter()
        for source_entry, source_sense, source_form, target_entry, target_sense, target_form, synset, ili in rows:
            src = verified_sources(source_entry, source_sense)
            dst = verified_sources(target_entry, target_sense)
            if not src or not dst:
                continue
            if any("wiktionary" in code.casefold() for code in src | dst):
                continue
            counts[target_form] += 1

        if not counts:
            no_match += 1
            continue
        highest = max(counts.values())
        winners = sorted(word for word, count in counts.items() if count == highest)
        if len(winners) != 1:
            ambiguous += 1
            continue
        matched += 1
        if len(examples) < 8:
            examples.append((lemma, winners[0], highest, len(counts)))

    print(f"{language} -> {target}: total={total}, unique_dominant_lemma={matched}, ambiguous={ambiguous}, no_verified_match={no_match}")
    for source, meaning, support, candidate_count in examples:
        print(f"  {source} -> {meaning} (supporting verb synsets={support}, distinct target lemmas={candidate_count})")

con.close()
prov.close()
