#!/usr/bin/env python3
"""Measure Cygnet's strict verb-to-verb coverage for SlovoKlad source lists."""

from __future__ import annotations

import argparse
import csv
import json
import random
import re
import sqlite3
import unicodedata
from pathlib import Path

SOURCE_FILES = {
    "en": "data/verb_tables/initial/en.json",
    "fr": "data/verb_tables/initial/fr.json",
    "de": "data/verb_tables/initial/de.json",
    "es": "data/verb_tables/initial/es.json",
    "it": "data/verb_tables/initial/it.json",
    "ru": "data/verb_tables/initial/ru.json",
    "he": "data/verb_tables/initial/he.json",
}
ARABIC_CODE = "arb"  # Cygnet uses the ISO 639-3 code for Arabic.
TARGET_LANGUAGE = "nl"


def normalized_form(value: str) -> str:
    value = unicodedata.normalize("NFKD", value).casefold()
    return "".join(char for char in value if not unicodedata.combining(char))


def sample_source_lists(limit: int, seed: int) -> dict[str, list[str]]:
    rng = random.Random(seed)
    samples: dict[str, list[str]] = {}
    for language, filename in SOURCE_FILES.items():
        data = json.loads(Path(filename).read_text(encoding="utf-8"))
        lemmas = list(dict.fromkeys(
            item["infinitive"].strip()
            for item in data["verbs"]
            if item.get("infinitive", "").strip()
        ))
        samples[language] = rng.sample(lemmas, min(limit, len(lemmas)))
    return samples


def sample_arabic_from_cygnet(connection: sqlite3.Connection, limit: int, seed: int) -> list[str]:
    rows = connection.execute(
        """
        SELECT DISTINCT f.form
        FROM forms f
        JOIN entries e ON e.rowid = f.entry_rowid
        JOIN languages l ON l.rowid = e.language_rowid
        WHERE l.code = ? AND e.pos = 'VERB' AND f.rank = 0
        ORDER BY f.normalized_form, f.form
        """,
        (ARABIC_CODE,),
    ).fetchall()
    lemmas = [row[0] for row in rows if row[0]]
    return random.Random(seed + 1).sample(lemmas, min(limit, len(lemmas)))


LOOKUP_SQL = """
SELECT DISTINCT
    source_form.form AS source_lemma,
    synsets.ili AS synset_ili,
    target_form.form AS target_lemma
FROM forms AS source_form
JOIN entries AS source_entry
    ON source_entry.rowid = source_form.entry_rowid
JOIN languages AS source_language
    ON source_language.rowid = source_entry.language_rowid
JOIN senses AS source_sense
    ON source_sense.entry_rowid = source_entry.rowid
JOIN synsets
    ON synsets.rowid = source_sense.synset_rowid
JOIN senses AS target_sense
    ON target_sense.synset_rowid = synsets.rowid
JOIN entries AS target_entry
    ON target_entry.rowid = target_sense.entry_rowid
JOIN languages AS target_language
    ON target_language.rowid = target_entry.language_rowid
JOIN forms AS target_form
    ON target_form.entry_rowid = target_entry.rowid
WHERE source_language.code = ?
  AND {source_form_condition}
  AND source_entry.pos = 'VERB'
  AND synsets.pos = 'VERB'
  AND target_language.code = ?
  AND target_entry.pos = 'VERB'
  AND target_form.rank = 0
ORDER BY synsets.ili, target_form.form
"""


def inspect_lemma(connection: sqlite3.Connection, language: str, lemma: str) -> dict:
    key = normalized_form(lemma)
    match_options = [
        ("f.form = ?", lemma, "lemma", "f.rank = 0"),
        ("f.normalized_form = ?", key, "lemma", "f.rank = 0"),
        ("f.form = ?", lemma, "inflected_or_variant_form", "1 = 1"),
        ("f.normalized_form = ?", key, "inflected_or_variant_form", "1 = 1"),
    ]
    source_rows = []
    source_match = ""
    source_condition = ""
    source_value = ""
    for condition, value, match_type, rank_condition in match_options:
        source_rows = connection.execute(
            f"""
            SELECT DISTINCT e.rowid, f.rank
            FROM forms f
            JOIN entries e ON e.rowid = f.entry_rowid
            JOIN languages l ON l.rowid = e.language_rowid
            WHERE l.code = ? AND {condition}
              AND {rank_condition} AND e.pos = 'VERB'
            """,
            (language, value),
        ).fetchall()
        if source_rows:
            source_match = match_type
            source_condition = condition.replace("f.", "source_form.")
            source_value = value
            break

    if not source_rows:
        return {
            "source_language": language,
            "source_lemma": lemma,
            "source_match": "",
            "status": "source_verb_not_found",
            "dutch_verbs": "",
            "synsets": "",
        }

    rows = connection.execute(
        LOOKUP_SQL.format(source_form_condition=source_condition),
        (language, source_value, TARGET_LANGUAGE),
    ).fetchall()
    targets = sorted({row[2] for row in rows if row[2]})
    synsets = sorted({row[1] for row in rows if row[1]})
    return {
        "source_language": language,
        "source_lemma": lemma,
        "source_match": source_match,
        "status": "dutch_verb_found" if targets else "no_dutch_verb_in_shared_synset",
        "dutch_verbs": " | ".join(targets),
        "synsets": " | ".join(synsets),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--database", required=True)
    parser.add_argument("--output", default="tmp/cygnet-verb-coverage.csv")
    parser.add_argument("--limit", type=int, default=50)
    parser.add_argument("--seed", type=int, default=20261219)
    args = parser.parse_args()
    if args.limit < 1:
        parser.error("--limit must be positive")

    connection = sqlite3.connect(args.database)
    try:
        # The release database is optimized for normalized lookups. Add a temporary
        # exact-form index too, so scripts/wordlists with null normalized_form values
        # do not cause repeated full scans.
        connection.execute(
            "CREATE INDEX IF NOT EXISTS idx_cygnet_probe_form_entry "
            "ON forms(form, entry_rowid, rank)"
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS idx_cygnet_probe_normalized_entry "
            "ON forms(normalized_form, entry_rowid, rank)"
        )
        samples = sample_source_lists(args.limit, args.seed)
        samples[ARABIC_CODE] = sample_arabic_from_cygnet(connection, args.limit, args.seed)
        rows = [
            inspect_lemma(connection, language, lemma)
            for language, lemmas in samples.items()
            for lemma in lemmas
        ]
    finally:
        connection.close()

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    fields = ["source_language", "source_lemma", "source_match", "status", "dutch_verbs", "synsets"]
    with output.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    print("| Brontaal | Getest | Bronlemma/-vorm gevonden | Nederlandse werkwoordvertaling | Geen koppeling | Niet gevonden |")
    print("|---|---:|---:|---:|---:|---:|")
    for language in samples:
        subset = [row for row in rows if row["source_language"] == language]
        found = sum(row["status"] == "dutch_verb_found" for row in subset)
        missing = sum(row["status"] == "no_dutch_verb_in_shared_synset" for row in subset)
        matched = sum(row["status"] != "source_verb_not_found" for row in subset)
        absent = sum(row["status"] == "source_verb_not_found" for row in subset)
        print(f"| {language} | {len(subset)} | {matched} | {found} | {missing} | {absent} |")
    found_total = sum(row["status"] == "dutch_verb_found" for row in rows)
    print(f"\nTotal: {found_total}/{len(rows)} source verbs have at least one Dutch VERB in a shared verb synset.")
    print(f"CSV: {output}")


if __name__ == "__main__":
    main()
