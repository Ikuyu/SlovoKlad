#!/usr/bin/env python3
"""Assign the compact/extended groups using reproducible lemma frequency ranks."""

from __future__ import annotations

import argparse
import json
import unicodedata
from importlib.metadata import version
from pathlib import Path
from typing import Callable

from wordfreq import zipf_frequency

LANGUAGES = ("en", "de", "ru")
WORD_FREQ_PACKAGE = "wordfreq"


def frequency_lookup_form(word: str) -> str:
    """Remove Wiktionary's acute stress marker without stripping umlauts."""
    return unicodedata.normalize("NFC", word.replace("\u0301", "")).strip()


def classify_verbs(
    verbs: list[dict],
    language: str,
    compact_count: int = 250,
    frequency_fn: Callable[[str, str], float] = zipf_frequency,
) -> tuple[list[dict], int]:
    if language not in LANGUAGES:
        raise ValueError(f"Unsupported language: {language}")
    if compact_count < 1:
        raise ValueError("compact_count must be at least 1")

    scored = []
    for index, verb in enumerate(verbs):
        lemma = str(verb.get("infinitive", "")).strip()
        if not lemma:
            continue
        score = float(frequency_fn(frequency_lookup_form(lemma), language))
        if score > 0:
            scored.append((score, lemma.casefold(), index))

    scored.sort(key=lambda item: (-item[0], item[1]))
    compact_indices = {index for _, _, index in scored[:compact_count]}

    classified = []
    for index, verb in enumerate(verbs):
        updated = dict(verb)
        updated["list_group"] = "compact" if index in compact_indices else "extended"
        classified.append(updated)

    return classified, len(compact_indices)


def classify_document(document: dict, language: str, compact_count: int = 250) -> dict:
    if document.get("language") != language:
        raise ValueError(
            f"Input language {document.get('language')!r} does not match {language!r}"
        )
    verbs = document.get("verbs")
    if not isinstance(verbs, list):
        raise ValueError("Input document must contain a verbs array")

    classified, actual_compact_count = classify_verbs(
        verbs, language, compact_count=compact_count
    )
    result = dict(document)
    result["verbs"] = classified
    result["selection"] = {
        "method": "Highest wordfreq Zipf frequency of the infinitive lemma",
        "frequency_source": "wordfreq",
        "frequency_source_version": version(WORD_FREQ_PACKAGE),
        "frequency_source_author": "Robyn Speer",
        "frequency_data_license": "CC BY-SA 4.0",
        "requested_compact_count": compact_count,
        "actual_compact_count": actual_compact_count,
        "zero_frequency_entries_remain_extended": True,
        "normalization": "Remove U+0301 acute stress marks; preserve other diacritics",
    }
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", required=True, help="Generated verb JSON from the first stage")
    parser.add_argument("--language", required=True, choices=LANGUAGES)
    parser.add_argument("--output", required=True)
    parser.add_argument("--compact-count", type=int, default=250)
    args = parser.parse_args()

    source_path = Path(args.input)
    output_path = Path(args.output)
    document = json.loads(source_path.read_text(encoding="utf-8"))
    result = classify_document(document, args.language, args.compact_count)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(
        f"Classified {len(result['verbs'])} {args.language} verbs: "
        f"{result['selection']['actual_compact_count']} compact, "
        f"{len(result['verbs']) - result['selection']['actual_compact_count']} extended."
    )


if __name__ == "__main__":
    main()
