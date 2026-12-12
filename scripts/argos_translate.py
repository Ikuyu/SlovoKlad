#!/usr/bin/env python3
"""Small JSON bridge between SlovoKlad and local Argos Translate."""

import json
import sys

CORE_LANGUAGES = ("es", "fr", "it", "ru", "he", "nl")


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


def prepare_models(package_module, translate_module):
    package_module.update_package_index()
    available = package_module.get_available_packages()
    for language in CORE_LANGUAGES:
        if language != "en":
            install_route(package_module, translate_module, available, language, "en")
            install_route(package_module, translate_module, available, "en", language)


def translate_infinitive(translate, word, source, target):
    """Translate via English, rejecting an unchanged English pivot as a leak."""
    if source == "en":
        english_verb = word.strip()
    else:
        english_verb = translate.translate(word, source, "en").strip()

    if not english_verb:
        return ""

    # Remove an infinitive marker supplied by the source-to-English model.
    english_verb = english_verb[3:].strip() if english_verb.lower().startswith("to ") else english_verb
    if not english_verb:
        return ""

    if target == "en":
        return english_verb

    translated = translate.translate(english_verb, "en", target).strip()
    if not translated:
        return ""

    # If the target model returns the English pivot unchanged, do not store
    # that English word as though it were a translation. This is language
    # neutral; it deliberately prefers a missing meaning over a known leak.
    if translated.casefold() == english_verb.casefold():
        return ""

    return translated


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

    # Install only the model directions needed; Argos pivots through English automatically.
    available = argostranslate.package.get_available_packages()
    if source != "en":
        install_route(argostranslate.package, argostranslate.translate, available, source, "en")
    if target != "en":
        install_route(argostranslate.package, argostranslate.translate, available, "en", target)

    translations = {}
    for word in words:
        original = str(word).strip()
        if not original:
            continue
        translated = translate_infinitive(argostranslate.translate, original, source, target)
        if translated and translated.casefold() != original.casefold():
            translations[original] = translated
    print(json.dumps({"translations": translations}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
