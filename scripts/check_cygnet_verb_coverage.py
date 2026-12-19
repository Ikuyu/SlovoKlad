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
          AND instr(f.form, ' ') = 0
        ORDER BY f.normalized_form, f.form
        """,
        (ARABIC_CODE,),
    ).fetchall()
    lemmas = [row[0] for row in rows if row[0]]
    return random.Random(seed + 1).sample(lemmas, min(limit, len(lemmas)))


LOOKUP_SQL = """
SELECT DISTINCT
    source_form.form AS source_lemma,
    synsets.rowid AS synset_rowid,
    synsets.ili AS synset_ili,
    target_form.form AS target_lemma,
    (SELECT d.definition
       FROM definitions d JOIN languages dl ON dl.rowid = d.language_rowid
      WHERE d.synset_rowid = synsets.rowid AND dl.code = 'en'
      ORDER BY d.rowid LIMIT 1) AS english_gloss,
    (SELECT d.definition
       FROM definitions d JOIN languages dl ON dl.rowid = d.language_rowid
      WHERE d.synset_rowid = synsets.rowid AND dl.code = ?
      ORDER BY d.rowid LIMIT 1) AS dutch_gloss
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


def source_verb_counts(connection: sqlite3.Connection, languages: list[str]) -> dict[str, int]:
    placeholders = ",".join("?" for _ in languages)
    rows = connection.execute(
        f"""
        SELECT l.code, COUNT(DISTINCT e.rowid)
        FROM entries e
        JOIN languages l ON l.rowid = e.language_rowid
        WHERE l.code IN ({placeholders}) AND e.pos = 'VERB'
        GROUP BY l.code
        """,
        languages,
    ).fetchall()
    return {language: count for language, count in rows}


def inspect_lemma(connection: sqlite3.Connection, language: str, target_language: str, lemma: str) -> dict:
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
            "target_language": target_language,
            "source_lemma": lemma,
            "source_match": "",
            "status": "source_verb_not_found",
            "target_verbs": "",
            "synsets": "",
            "synset_details": "",
        }

    rows = connection.execute(
        LOOKUP_SQL.format(source_form_condition=source_condition),
        (target_language, language, source_value, target_language),
    ).fetchall()
    targets = sorted({row[3] for row in rows if row[3]})
    synsets = sorted({row[2] for row in rows if row[2]})
    details: dict[str, dict] = {}
    for _source_form, synset_rowid, ili, target, english_gloss, dutch_gloss in rows:
        key_id = ili or f"rowid:{synset_rowid}"
        item = details.setdefault(key_id, {
            "english_gloss": english_gloss or "",
            "dutch_gloss": dutch_gloss or "",
            "target_verbs": [],
        })
        if target and target not in item["target_verbs"]:
            item["target_verbs"].append(target)
    for item in details.values():
        item["target_verbs"].sort()
    return {
        "source_language": language,
        "target_language": target_language,
        "source_lemma": lemma,
        "source_match": source_match,
        "status": "target_verb_found" if targets else "no_target_verb_in_shared_synset",
        "target_verbs": " | ".join(targets),
        "synsets": " | ".join(synsets),
        "synset_details": json.dumps(details, ensure_ascii=False, sort_keys=True),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--database", required=True)
    parser.add_argument("--output", default="tmp/cygnet-verb-coverage.csv")
    parser.add_argument("--limit", type=int, default=50)
    parser.add_argument("--seed", type=int, default=20261219)
    parser.add_argument("--targets", default="nl,fr", help="Comma-separated target language codes")
    args = parser.parse_args()
    if args.limit < 1:
        parser.error("--limit must be positive")

    target_languages = list(dict.fromkeys(code.strip() for code in args.targets.split(",") if code.strip()))
    if not target_languages:
        parser.error("--targets must contain at least one language code")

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
        database_verb_counts = source_verb_counts(connection, list(samples))
        rows = [
            inspect_lemma(connection, language, target_language, lemma)
            for target_language in target_languages
            for language, lemmas in samples.items()
            for lemma in lemmas
            if language != target_language
        ]
    finally:
        connection.close()

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    fields = ["source_language", "target_language", "source_lemma", "source_match", "status", "target_verbs", "synsets", "synset_details"]
    with output.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    print("| Doeltaal | Brontaal | Cygnet-werkwoordlemma's | Getest | Bronlemma/-vorm gevonden | Doelwerkwoord gevonden | Geen koppeling | Niet gevonden |")
    print("|---|---|---:|---:|---:|---:|---:|---:|")
    for target_language in target_languages:
        for language in samples:
            if language == target_language:
                continue
            subset = [row for row in rows if row["source_language"] == language and row["target_language"] == target_language]
            found = sum(row["status"] == "target_verb_found" for row in subset)
            missing = sum(row["status"] == "no_target_verb_in_shared_synset" for row in subset)
            matched = sum(row["status"] != "source_verb_not_found" for row in subset)
            absent = sum(row["status"] == "source_verb_not_found" for row in subset)
            print(f"| {target_language} | {language} | {database_verb_counts.get(language, 0)} | {len(subset)} | {matched} | {found} | {missing} | {absent} |")
        target_rows = [row for row in rows if row["target_language"] == target_language]
        found_total = sum(row["status"] == "target_verb_found" for row in target_rows)
        print(f"\n{target_language}: {found_total}/{len(target_rows)} source verbs have at least one target-language VERB in a shared verb synset.")
    print(f"CSV: {output}")


if __name__ == "__main__":
    main()
