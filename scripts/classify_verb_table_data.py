#!/usr/bin/env python3
"""Select learner-focused irregular verbs for the compact verb table."""

from __future__ import annotations

import argparse
import json
import unicodedata
from pathlib import Path

LANGUAGES = ("en", "de", "ru")

# Russian verbs whose conjugation or principal past forms cannot be reliably
# derived from the two productive conjugation patterns.
RUSSIAN_IRREGULAR_VERBS = {"бежать", "быть", "дать", "есть", "идти", "мочь", "хотеть", "чтить"}

# German auxiliaries and modal verbs are conventionally learned as a separate
# irregular group, including forms whose past/participle alone look weak.
GERMAN_AUXILIARY_AND_MODAL_VERBS = {
    "sein", "haben", "werden", "dürfen", "können", "mögen",
    "müssen", "sollen", "wollen",
}


def normalize_form(value: str) -> str:
    """Normalize Unicode and whitespace without discarding meaningful marks."""
    return unicodedata.normalize("NFC", str(value)).strip().casefold()


def english_regular_ed_forms(lemma: str) -> set[str]:
    """Return common spelling-rule outputs for a regular English -ed verb."""
    word = normalize_form(lemma)
    if not word or not word.isalpha():
        return set()

    candidates = {word + "ed"}
    if word.endswith("e"):
        candidates.add(word + "d")
    if len(word) > 1 and word.endswith("y") and word[-2] not in "aeiou":
        candidates.add(word[:-1] + "ied")

    # Final consonant doubling after a stressed short vowel. This deliberately
    # covers common one-syllable forms; uncertain cases remain for review.
    short_cvc = len(word) == 2 and word[-2] in "aeiou" and word[-1] not in "aeiouwxy"
    long_cvc = (
        len(word) >= 3
        and word[-1] not in "aeiou"
        and word[-2] in "aeiou"
        and word[-3] not in "aeiou"
        and word[-1] not in "wxy"
    )
    if short_cvc or long_cvc:
        candidates.add(word + word[-1] + "ed")
    if word.endswith("c"):
        candidates.add(word + "ked")
    return candidates


def is_irregular_english(verb: dict) -> bool:
    forms = verb.get("forms", {})
    past = normalize_form(forms.get("past_simple", ""))
    participle = normalize_form(forms.get("past_participle", ""))
    if not past or not participle:
        return False
    lemma = normalize_form(verb.get("infinitive", ""))
    # Multiword and hyphenated expressions belong in the extended list, not
    # among compact principal-part irregular verbs.
    if not lemma.isalpha():
        return False
    regular_forms = english_regular_ed_forms(lemma)
    return past not in regular_forms or participle not in regular_forms


def german_lemma_stem(lemma: str) -> str:
    word = normalize_form(lemma)
    if word.endswith("en"):
        return word[:-2]
    if word.endswith("n"):
        return word[:-1]
    return word


def is_irregular_german(verb: dict) -> bool:
    lemma = normalize_form(verb.get("infinitive", ""))
    forms = verb.get("forms", {})
    past = normalize_form(forms.get("praeteritum", ""))
    participle = normalize_form(forms.get("partizip_ii", ""))

    if lemma in GERMAN_AUXILIARY_AND_MODAL_VERBS:
        return True
    if not past or not participle:
        return False

    # In separable-prefix verbs, Wiktionary writes the preterite particle as
    # a separate final word (arbeitete ab; bog ab). Compare the verb base.
    past_parts = past.split()
    base_lemma = lemma
    base_past = past
    base_participle = participle
    if len(past_parts) > 1:
        particle = past_parts[-1]
        if lemma.startswith(particle) and len(lemma) > len(particle):
            base_lemma = lemma[len(particle):]
            base_past = " ".join(past_parts[:-1])
            if participle.startswith(particle + "ge"):
                base_participle = participle[len(particle):]

    # Strong verbs have a non -te preterite and an -en participle. Mixed verbs
    # retain weak endings but change the lexical stem (denken -> dachte).
    if not base_past.endswith("te") or base_participle.endswith("en"):
        return True

    if base_past.endswith("ete"):
        past_stem = base_past[:-3]
    else:
        past_stem = base_past[:-2]
    return past_stem != german_lemma_stem(base_lemma)


def is_irregular_russian(verb: dict) -> bool:
    return normalize_form(verb.get("infinitive", "")) in RUSSIAN_IRREGULAR_VERBS


def is_compact_verb(verb: dict, language: str) -> bool:
    if language == "en":
        return is_irregular_english(verb)
    if language == "de":
        return is_irregular_german(verb)
    if language == "ru":
        return is_irregular_russian(verb)
    raise ValueError(f"Unsupported language: {language}")


def classify_verbs(verbs: list[dict], language: str) -> tuple[list[dict], int]:
    if language not in LANGUAGES:
        raise ValueError(f"Unsupported language: {language}")

    classified = []
    compact_count = 0
    for verb in verbs:
        updated = dict(verb)
        compact = is_compact_verb(verb, language)
        updated["list_group"] = "compact" if compact else "extended"
        compact_count += int(compact)
        classified.append(updated)
    return classified, compact_count


def classify_document(document: dict, language: str) -> dict:
    if document.get("language") != language:
        raise ValueError(
            f"Input language {document.get('language')!r} does not match {language!r}"
        )
    verbs = document.get("verbs")
    if not isinstance(verbs, list):
        raise ValueError("Input document must contain a verbs array")
    classified, actual_compact_count = classify_verbs(verbs, language)
    result = dict(document)
    result["verbs"] = classified

    selection_methods = {
        "en": "Include verbs whose past simple or past participle differs from regular -ed spelling rules; require both principal forms.",
        "de": "Include strong verbs, mixed-stem verbs, and the conventional auxiliary/modal verb set; weak regular verbs remain extended.",
        "ru": "Curated core set of verbs with genuinely irregular or mixed conjugation/principal past forms; productive stem-change classes remain extended.",
    }
    result["selection"] = {
        "method": selection_methods[language],
        "classification": "rule-based and language-specific; no frequency ranking or fixed compact-list limit",
        "actual_compact_count": actual_compact_count,
        "reference_basis": {
            "en": [
                "https://learnenglish.britishcouncil.org/free-resources/grammar/english-grammar-reference/irregular-verbs",
                "https://dictionary.cambridge.org/grammar/british-grammar/irregular-verbs",
            ],
            "de": [
                "https://www.deutschplus.net/en/pages/Tabelle_starker_Verben",
                "https://sites.lsa.umich.edu/german-resources/grammatik/strong-weak-mixed/",
            ],
            "ru": [
                "https://theswissbay.ch/pdf/Books/Linguistics/Mega%20linguistics%20pack/Indo-European/Balto-Slavic/Russian%20Grammar%2C%20A%20Comprehensive%20%28Wade%29.pdf",
                "https://chamilanguerussepourtous.nethouse.ru/static/doc/0000/0000/0238/238082.st7fzxcuqu.pdf",
            ],
        }[language],
    }
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", required=True, help="Generated verb JSON from the first stage")
    parser.add_argument("--language", required=True, choices=LANGUAGES)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    document = json.loads(Path(args.input).read_text(encoding="utf-8"))
    result = classify_document(document, args.language)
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
