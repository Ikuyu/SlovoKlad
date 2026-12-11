#!/usr/bin/env python3
"""Assign compact/extended groups using reproducible word-frequency ranks."""

from __future__ import annotations

import argparse
import json
import re
import unicodedata
from importlib.metadata import version
from pathlib import Path
from typing import Callable

from wordfreq import zipf_frequency

LANGUAGES = ("en", "de", "ru")
WORD_FREQ_PACKAGE = "wordfreq"
SINGLE_WORD = re.compile(r"^[^\W\d_]+(?:-[^\W\d_]+)*$", re.UNICODE)
RUSSIAN_INFINITIVE = re.compile(r"^[А-Яа-яЁё]+(?:ться|тись|ть|ти|чь)$")
# Editorial exclusions: avoid a vulgar term and a highly uncommon/non-core verb homograph.
ENGLISH_COMPACT_EXCLUSIONS = {"cum", "doe"}


def frequency_lookup_form(word: str) -> str:
    """Remove Wiktionary's acute stress marker without stripping other diacritics."""
    return unicodedata.normalize("NFC", word.replace("\u0301", "")).strip()


def is_compact_lemma(lemma: str, language: str) -> bool:
    """Only rank single lexical tokens; Russian entries must be infinitives."""
    if not SINGLE_WORD.fullmatch(lemma):
        return False
    if language == "en":
        # Keep hyphenated compounds in the learner-focused extended list.
        # Also omit a small, documented set of unsuitable entries.
        if "-" in lemma or lemma.casefold() in ENGLISH_COMPACT_EXCLUSIONS:
            return False
    if language == "ru":
        return bool(RUSSIAN_INFINITIVE.fullmatch(lemma))
    return language in ("en", "de")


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
        normalized_lemma = frequency_lookup_form(lemma)
        if not lemma or not is_compact_lemma(normalized_lemma, language):
            continue
        if language == "en":
            forms = verb.get("forms", {})
            principal_forms = [
                str(forms.get("past_simple", "")).strip(),
                str(forms.get("past_participle", "")).strip(),
            ]
            if not all(principal_forms):
                continue
            frequencies = [
                float(frequency_fn(normalized_lemma, language)),
                *(float(frequency_fn(frequency_lookup_form(form), language)) for form in principal_forms),
            ]
            # wordfreq has no part-of-speech filter. Requiring attested frequency
            # for both principal forms helps avoid ranking noun/adjective homographs
            # such as "anything" as common verbs.
            if not all(score > 0 for score in frequencies):
                continue
            score = sum(frequencies) / len(frequencies)
        else:
            score = float(frequency_fn(normalized_lemma, language))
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
        "method": "Highest wordfreq Zipf frequency among eligible single-token verb lemmas; English uses the mean frequency of the lemma, past simple, and past participle",
        "frequency_source": "wordfreq",
        "frequency_source_version": version(WORD_FREQ_PACKAGE),
        "frequency_source_author": "Robyn Speer",
        "frequency_data_license": "CC BY-SA 4.0",
        "requested_compact_count": compact_count,
        "actual_compact_count": actual_compact_count,
        "zero_frequency_entries_remain_extended": True,
        "compact_lemma_filter": "Single lexical token; Russian must match an infinitive ending; English excludes hyphenated compounds and selected unsuitable entries, and requires positive frequency for the lemma and both principal forms",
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
    document = json.loads(Path(args.input).read_text(encoding="utf-8"))
    result = classify_document(document, args.language, args.compact_count)
    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"Classified {len(result['verbs'])} {args.language} verbs: "
        f"{result['selection']['actual_compact_count']} compact, "
        f"{len(result['verbs']) - result['selection']['actual_compact_count']} extended."
    )


if __name__ == "__main__":
    main()
