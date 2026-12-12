#!/usr/bin/env python3
"""Generate verified verb meanings from Cygnet's offline multilingual WordNet.

The script downloads pinned SQLite and provenance snapshots, then matches
source and target lemmas only through shared VERB synsets. Both forms must be
rank-0 citation lemmas and every contributing source is checked for provenance.
No machine translation or Wiktionary data is used.
"""
# Tied best-supported target lemmas are retained as explicit alternatives.
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import shutil
import sqlite3
import sys
import unicodedata
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

CYGNET_RELEASE = "2026.12.05"
CYGNET_RELEASE_URL = f"https://github.com/omwn/cygnet/releases/tag/{CYGNET_RELEASE}"
ASSETS = {
    "cygnet.db": {
        "url": f"https://github.com/omwn/cygnet/releases/download/{CYGNET_RELEASE}/cygnet.db.gz",
        "sha256": "badd703661de243a7e5024dccf6242038ab57e7f15af8f5b83795800abf1403e",
    },
    "provenance.db": {
        "url": f"https://github.com/omwn/cygnet/releases/download/{CYGNET_RELEASE}/provenance.db.gz",
        "sha256": "bc43763124e8911508ab849f67629bd41947b2e68a3e27ee01215e6f735e8b02",
    },
}


def normalize_form(value: str) -> str:
    decomposed = unicodedata.normalize("NFD", value.strip().casefold())
    return "".join(char for char in decomposed if unicodedata.category(char) != "Mn")


def choose_dominant_lemma(candidates: list[dict]) -> dict | None:
    """Choose a uniquely most-attested target lemma; ties remain unfilled."""
    by_lemma: dict[str, dict] = {}
    for candidate in candidates:
        lemma = unicodedata.normalize("NFC", candidate["target_lemma"].strip())
        key = normalize_form(lemma)
        if not key:
            continue
        group = by_lemma.setdefault(key, {
            "forms": Counter(),
            "synsets": set(),
            "source_codes": set(),
        })
        group["forms"][lemma] += 1
        group["synsets"].add(candidate["synset_rowid"])
        group["source_codes"].update(candidate["source_codes"])

    if not by_lemma:
        return None

    ranked = sorted(
        ((len(group["synsets"]), key, group) for key, group in by_lemma.items()),
        reverse=True,
    )
    support = ranked[0][0]
    winners = [item for item in ranked if item[0] == support]
    forms = [
        sorted(group["forms"].items(), key=lambda item: (-item[1], item[0]))[0][0]
        for _count, _key, group in winners
    ]
    source_codes = set().union(*(group["source_codes"] for _count, _key, group in winners))
    return {
        "meaning": "; ".join(sorted(forms, key=str.casefold)),
        "supporting_synsets": support,
        "source_codes": sorted(source_codes),
        "ambiguous": len(winners) > 1,
    }


def _download_snapshot(name: str, cache_dir: Path) -> Path:
    asset = ASSETS[name]
    database = cache_dir / name
    if database.is_file() and database.stat().st_size:
        return database

    cache_dir.mkdir(parents=True, exist_ok=True)
    archive = cache_dir / f"{name}.gz.part"
    temporary_database = cache_dir / f"{name}.part"
    digest = hashlib.sha256()

    print(f"Downloading Cygnet {name} ({CYGNET_RELEASE})...", flush=True)
    try:
        with urllib.request.urlopen(asset["url"], timeout=90) as response, archive.open("wb") as output:
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                output.write(chunk)
                digest.update(chunk)

        if digest.hexdigest() != asset["sha256"]:
            raise ValueError(f"SHA-256 mismatch for {name}; refusing unverified data.")

        with gzip.open(archive, "rb") as source, temporary_database.open("wb") as output:
            shutil.copyfileobj(source, output)

        temporary_database.replace(database)
    finally:
        archive.unlink(missing_ok=True)
        temporary_database.unlink(missing_ok=True)

    print(f"Cached {name}: {database.stat().st_size:,} bytes", flush=True)
    return database


def load_snapshots(cache_dir: Path) -> tuple[sqlite3.Connection, sqlite3.Connection]:
    main_path = _download_snapshot("cygnet.db", cache_dir)
    provenance_path = _download_snapshot("provenance.db", cache_dir)
    main = sqlite3.connect(main_path)
    provenance = sqlite3.connect(provenance_path)
    main.row_factory = sqlite3.Row
    provenance.row_factory = sqlite3.Row
    return main, provenance


def _resource_metadata(connection: sqlite3.Connection) -> dict[str, dict]:
    return {
        row["code"]: dict(row)
        for row in connection.execute(
            "SELECT code, version, label, url, citation, licence FROM resources"
        )
    }


def _provenance_index(
    provenance: sqlite3.Connection,
    candidates: list[dict],
) -> dict[tuple[str, int], set[str]]:
    wanted = set()
    for item in candidates:
        wanted.update({
            ("entries", item["source_entry"]),
            ("senses", item["source_sense"]),
            ("entries", item["target_entry"]),
            ("senses", item["target_sense"]),
            ("synsets", item["synset_rowid"]),
        })

    provenance.execute(
        "CREATE TEMP TABLE IF NOT EXISTS wanted_provenance "
        "(table_name TEXT NOT NULL, item_rowid INTEGER NOT NULL, "
        "PRIMARY KEY(table_name, item_rowid))"
    )
    provenance.execute("DELETE FROM wanted_provenance")
    provenance.executemany(
        "INSERT OR IGNORE INTO wanted_provenance VALUES (?, ?)",
        sorted(wanted),
    )

    result: dict[tuple[str, int], set[str]] = defaultdict(set)
    rows = provenance.execute("""
        SELECT wanted.table_name, wanted.item_rowid, resource.code
        FROM wanted_provenance AS wanted
        JOIN prov_tables AS item_type ON item_type.name = wanted.table_name
        JOIN provenance AS p
          ON p.table_rowid = item_type.rowid
         AND p.item_rowid = wanted.item_rowid
        JOIN prov_resources AS resource ON resource.rowid = p.resource_rowid
    """)
    for row in rows:
        result[(row["table_name"], row["item_rowid"])].add(row["code"])
    return result


def _is_wiktionary_source(code: str, resources: dict[str, dict]) -> bool:
    metadata = resources.get(code, {})
    haystack = " ".join((
        code,
        str(metadata.get("label") or ""),
        str(metadata.get("url") or ""),
    )).casefold()
    return "wiktionary" in haystack or "kaikki" in haystack


def find_verified_candidates(
    main: sqlite3.Connection,
    provenance: sqlite3.Connection,
    terms: list[tuple[str, str]],
    target_language: str,
) -> dict[tuple[str, str], list[dict]]:
    """Return only direct shared-VERB-synset candidates with clean provenance."""
    if not main.execute("SELECT 1 FROM languages WHERE code = ? LIMIT 1", (target_language,)).fetchone():
        raise ValueError(f"Target language {target_language!r} is not present in the Cygnet snapshot.")

    main.execute(
        "CREATE TEMP TABLE IF NOT EXISTS lookup_terms "
        "(language TEXT NOT NULL, term TEXT NOT NULL, PRIMARY KEY(language, term))"
    )
    main.execute("DELETE FROM lookup_terms")
    normalized_terms = sorted({
        (language, normalize_form(term))
        for language, term in terms
        if language and normalize_form(term)
    })
    main.executemany("INSERT OR IGNORE INTO lookup_terms VALUES (?, ?)", normalized_terms)

    rows = main.execute("""
        SELECT lookup.language AS source_language, lookup.term AS source_term,
               source_entry.rowid AS source_entry, source_sense.rowid AS source_sense,
               source_form.form AS source_lemma,
               target_entry.rowid AS target_entry, target_sense.rowid AS target_sense,
               target_form.form AS target_lemma,
               synset.rowid AS synset_rowid, synset.ili
        FROM lookup_terms AS lookup
        JOIN languages AS source_language ON source_language.code = lookup.language
        JOIN forms AS source_form INDEXED BY idx_forms_normalized
          ON source_form.normalized_form = lookup.term AND source_form.rank = 0
        JOIN entries AS source_entry
          ON source_entry.rowid = source_form.entry_rowid
         AND source_entry.language_rowid = source_language.rowid
         AND source_entry.pos = 'VERB'
        JOIN senses AS source_sense ON source_sense.entry_rowid = source_entry.rowid
        JOIN synsets AS synset
          ON synset.rowid = source_sense.synset_rowid AND synset.pos = 'VERB'
        JOIN senses AS target_sense ON target_sense.synset_rowid = synset.rowid
        JOIN entries AS target_entry
          ON target_entry.rowid = target_sense.entry_rowid AND target_entry.pos = 'VERB'
        JOIN languages AS target_language
          ON target_language.rowid = target_entry.language_rowid
         AND target_language.code = ?
        JOIN forms AS target_form
          ON target_form.entry_rowid = target_entry.rowid AND target_form.rank = 0
        ORDER BY lookup.language, lookup.term, target_form.form
    """, (target_language,)).fetchall()

    candidates = []
    for row in rows:
        candidates.append(dict(row))

    provenance_by_item = _provenance_index(provenance, candidates)
    resources = _resource_metadata(main)
    result: dict[tuple[str, str], list[dict]] = defaultdict(list)

    for item in candidates:
        keys = (
            ("entries", item["source_entry"]),
            ("senses", item["source_sense"]),
            ("entries", item["target_entry"]),
            ("senses", item["target_sense"]),
            ("synsets", item["synset_rowid"]),
        )
        source_codes = set()
        missing_provenance = False
        for key in keys:
            codes = provenance_by_item.get(key, set())
            if not codes:
                missing_provenance = True
                break
            source_codes.update(codes)
        if missing_provenance:
            continue
        if any(_is_wiktionary_source(code, resources) for code in source_codes):
            continue
        if any(code not in resources for code in source_codes):
            continue

        item["source_codes"] = source_codes
        result[(item["source_language"], item["source_term"])].append(item)

    return result


def _source_record(code: str, metadata: dict) -> dict:
    version = str(metadata.get("version") or "")
    record = {
        "id": f"cygnet-{code}",
        "name": metadata.get("label") or code,
        "version": version,
        "url": metadata.get("url") or CYGNET_RELEASE_URL,
        "license": metadata.get("licence") or "See upstream resource metadata",
        "citation": metadata.get("citation") or f"{metadata.get('label') or code}; Cygnet {CYGNET_RELEASE}.",
    }
    return record


def enrich_dataset(
    document: dict,
    candidates: dict[tuple[str, str], list[dict]],
    resources: dict[str, dict],
    target_language: str,
) -> tuple[dict, dict]:
    source_language = str(document.get("language") or "").strip().lower()
    if not source_language or source_language == target_language:
        return document, {"total": 0, "matched": 0, "ambiguous": 0, "empty": 0}

    old_meaning_language = str(document.get("meaning_language") or "nl").strip().lower()
    source_records = {
        item.get("id"): item
        for item in document.get("sources", [])
        if isinstance(item, dict) and isinstance(item.get("id"), str)
    }
    generated_sources = {}
    stats = {"total": 0, "matched": 0, "ambiguous": 0, "empty": 0}

    for record in document.get("verbs", []):
        lemma = str(record.get("infinitive") or "").strip()
        if not lemma:
            continue
        stats["total"] += 1

        meanings = record.get("meanings")
        if not isinstance(meanings, dict):
            meanings = {}
        legacy_meaning = record.get("meaning")
        if isinstance(legacy_meaning, str) and legacy_meaning.strip() and old_meaning_language != target_language:
            meanings.setdefault(old_meaning_language, legacy_meaning)

        options = candidates.get((source_language, normalize_form(lemma)), [])
        selected = choose_dominant_lemma(options)
        if selected:
            meaning = selected["meaning"]
            if selected["ambiguous"]:
                stats["ambiguous"] += 1
            else:
                stats["matched"] += 1
            for code in selected["source_codes"]:
                source = _source_record(code, resources[code])
                generated_sources[source["id"]] = source
            new_source_ids = list(record.get("source_ids") or [])
            new_source_ids.extend(f"cygnet-{code}" for code in selected["source_codes"])
            record["source_ids"] = list(dict.fromkeys(new_source_ids))
        else:
            meaning = ""
            if options:
                stats["ambiguous"] += 1
            else:
                stats["empty"] += 1

        meanings[target_language] = meaning
        record["meanings"] = meanings
        record["meaning"] = meaning

    merged_sources = list(document.get("sources") or [])
    existing_ids = {
        item.get("id") for item in merged_sources if isinstance(item, dict)
    }
    for source_id, source in sorted(generated_sources.items()):
        if source_id not in existing_ids:
            merged_sources.append(source)
    document["sources"] = merged_sources
    document["meaning_language"] = target_language
    document["meaning_lookup"] = {
        "provider": "Cygnet",
        "release": CYGNET_RELEASE,
        "url": CYGNET_RELEASE_URL,
        "method": "shared VERB synset; both entries VERB; rank-0 lemma forms; Wiktionary/Kaikki provenance rejected; unique most-supported target lemma",
    }
    return document, stats


def generate(
    data_dir: Path,
    cache_dir: Path,
    target_language: str,
    write: bool,
) -> dict[str, dict]:
    paths = sorted(data_dir.glob("*.json"))
    documents = [(path, json.loads(path.read_text(encoding="utf-8"))) for path in paths]
    terms = [
        (str(document.get("language") or "").lower(), str(record.get("infinitive") or ""))
        for _path, document in documents
        for record in document.get("verbs", [])
    ]
    main, provenance = load_snapshots(cache_dir)
    try:
        candidates = find_verified_candidates(main, provenance, terms, target_language)
        resources = _resource_metadata(main)
        report = {}
        for path, document in documents:
            updated, stats = enrich_dataset(document, candidates, resources, target_language)
            if stats["total"]:
                report[str(document.get("language"))] = stats
                if write:
                    path.write_text(
                        json.dumps(updated, ensure_ascii=False, indent=2) + "\n",
                        encoding="utf-8",
                    )
        return report
    finally:
        main.close()
        provenance.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target-language", default="nl", help="Target ISO language code (default: nl)")
    parser.add_argument(
        "--data-dir",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "data" / "verb_tables" / "initial",
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=Path.home() / ".cache" / "slovoklad" / "cygnet",
    )
    parser.add_argument("--write", action="store_true", help="Write verified meanings into the local JSON datasets")
    args = parser.parse_args()

    target = args.target_language.strip().lower()
    if not target.isalpha() or not 2 <= len(target) <= 3:
        parser.error("--target-language must be a 2- or 3-letter ISO code")

    report = generate(args.data_dir, args.cache_dir, target, args.write)
    print(f"Target language: {target}")
    print("Mode: write" if args.write else "dry run (no files changed)")
    print("\n| Source | Total | Verified | Ambiguous | Empty |")
    print("|---|---:|---:|---:|---:|")
    for language, stats in sorted(report.items()):
        print(
            f"| {language} | {stats['total']} | {stats['matched'] + stats['ambiguous']} | "
            f"{stats['ambiguous']} | {stats['empty']} |"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
