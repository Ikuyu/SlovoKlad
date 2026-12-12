#!/usr/bin/env python3
"""Small JSON bridge between SlovoKlad and local Argos Translate."""

import json
import os
import re
import sys

CORE_LANGUAGES = ("es", "fr", "it", "ru", "he", "nl")
ENGLISH_FUNCTION_WORDS = {
    "a", "an", "the", "to", "of", "for", "at", "on", "in", "with", "by",
}


def installed_languages_by_code(translate):
    return {language.code: language for language in translate.get_installed_languages()}


def install_route(package_module, translate_module, available, source, target):
    languages = installed_languages_by_code(translate_module)
    source_language = languages.get(source)
    target_language = languages.get(target)
    if source_language and target_language and source_language.get_translation(target_language):
        return
    package = next((item for item in available if item.from_code == source and item.to_code == target), None)
    if package is None:
        package_module.update_package_index()
        available = package_module.get_available_packages()
        package = next((item for item in available if item.from_code == source and item.to_code == target), None)
    if package is None:
        raise RuntimeError(f"No Argos model is available for {source} -> {target}.")
    package_module.install_from_path(package.download())


def install_optional_route(package_module, translate_module, available, source, target):
    """Install a direct model when Argos publishes one; absence is not an error."""
    languages = installed_languages_by_code(translate_module)
    source_language = languages.get(source)
    target_language = languages.get(target)
    if source_language and target_language and source_language.get_translation(target_language):
        return True

    package = next((item for item in available if item.from_code == source and item.to_code == target), None)
    if package is None:
        return False

    package_module.install_from_path(package.download())
    return True


def prepare_models(package_module, translate_module):
    package_module.update_package_index()
    available = package_module.get_available_packages()
    for language in CORE_LANGUAGES:
        if language != "en":
            install_route(package_module, translate_module, available, language, "en")
            install_route(package_module, translate_module, available, "en", language)


def english_comparison_tokens(value):
    tokens = re.findall(r"[a-z0-9]+(?:['’][a-z0-9]+)?", value.casefold())
    return [token for token in tokens if token not in ENGLISH_FUNCTION_WORDS]


def round_trip_matches(pivot, back_translation):
    """Accept only a clean English round-trip to the original verb pivot."""
    expected = english_comparison_tokens(pivot)
    actual = english_comparison_tokens(back_translation)
    if not expected or not actual:
        return False
    # Repeated words and extra content words often signal phrase/noise output.
    if len(actual) != len(set(actual)):
        return False
    return actual == expected


def translate_infinitive(translate, word, source, target, direct_route=False, round_trip_route=False, debug=False):
    """Translate via English and reject results that fail an available round-trip check."""
    if source == "en":
        english_verb = word.strip()
    else:
        english_verb = translate.translate(word, source, "en").strip()

    if not english_verb:
        if debug:
            print(f"REJECT {source}:{word} | no English pivot", file=sys.stderr)
        return ""

    # Remove an infinitive marker supplied by the source-to-English model.
    english_verb = english_verb[3:].strip() if english_verb.lower().startswith("to ") else english_verb
    if not english_verb:
        if debug:
            print(f"REJECT {source}:{word} | empty English pivot after normalization", file=sys.stderr)
        return ""

    if target == "en":
        return english_verb

    candidates = []
    if direct_route:
        direct = translate.translate(word, source, target).strip()
        if direct and direct.casefold() not in {word.casefold(), english_verb.casefold()}:
            candidates.append(direct)

    translated = translate.translate(f"to {english_verb}", "en", target).strip()
    if translated and translated.casefold() != english_verb.casefold():
        candidates.append(translated)

    for candidate in candidates:
        if not round_trip_route:
            return candidate
        back_translation = translate.translate(candidate, target, "en").strip()
        matches = round_trip_matches(english_verb, back_translation)
        if debug and not matches:
            print(f"REJECT {source}:{word} | pivot={english_verb!r} | candidate={candidate!r} | back={back_translation!r}", file=sys.stderr)
        if matches:
            return candidate

    if debug and not candidates:
        print(f"REJECT {source}:{word} | pivot={english_verb!r} | no target candidate", file=sys.stderr)

    # An empty meaning is safer than a misleading noun, inflected phrase, or
    # an English pivot accidentally stored as the target-language translation.
    return ""


def main():
    import argostranslate.package
    import argostranslate.translate

    if len(sys.argv) > 1 and sys.argv[1] == "--prepare":
        prepare_models(argostranslate.package, argostranslate.translate)
        print(json.dumps({"prepared": True}))
        return
    if len(sys.argv) > 1 and sys.argv[1] == "--smoke-test":
        samples = {"es": "hablar", "fr": "être", "it": "essere", "ru": "быть", "he": "להיות"}
        for source, word in samples.items():
            translated = argostranslate.translate.translate(word, source, "nl").strip()
            print(f"{source}: {word} -> {translated}")
        return

    request = json.load(sys.stdin)
    source = str(request.get("source", "")).strip().lower()
    target = str(request.get("target", "")).strip().lower()
    words = request.get("words", [])
    if not source or not target or not isinstance(words, list):
        raise ValueError("A source language, target language, and word list are required.")

    # Ensure pivot models exist. Direct and reverse models are optional safeguards.
    available = argostranslate.package.get_available_packages()
    if source != "en":
        install_route(argostranslate.package, argostranslate.translate, available, source, "en")
    if target != "en":
        install_route(argostranslate.package, argostranslate.translate, available, "en", target)
    direct_route = source != target and source != "en" and target != "en"
    if direct_route:
        direct_route = install_optional_route(
            argostranslate.package, argostranslate.translate, available, source, target
        )
    round_trip_route = target != "en" and install_optional_route(
        argostranslate.package, argostranslate.translate, available, target, "en"
    )

    translations = {}
    debug = os.environ.get("ARGOS_TRANSLATE_DEBUG", "").strip() == "1"
    for word in words:
        original = str(word).strip()
        if not original:
            continue
        translated = translate_infinitive(
            argostranslate.translate, original, source, target,
            direct_route=direct_route, round_trip_route=round_trip_route, debug=debug
        )
        if translated and translated.casefold() != original.casefold():
            translations[original] = translated
    print(json.dumps({"translations": translations}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
