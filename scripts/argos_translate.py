#!/usr/bin/env python3
"""Small JSON bridge between SlovoKlad and local Argos Translate."""

import json
import os
import re
import sys

CORE_LANGUAGES = ("es", "fr", "it", "ru", "he", "nl")
ENGLISH_FUNCTION_WORDS = {
    "a", "an", "the", "to", "of", "for", "at", "on", "in", "with", "by", "that", "up", "like",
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
    value = re.sub(r"\bget up\b", "stand up", value.casefold())
    value = re.sub(r"\bwake up\b", "awaken", value)
    value = re.sub(r"\bmoving forward\b", "move", value)
    tokens = re.findall(r"[a-z0-9]+(?:['’][a-z0-9]+)?", value)
    return [token for token in tokens if token not in ENGLISH_FUNCTION_WORDS]


# Small, language-neutral English equivalence groups help compare Argos' often
# paraphrased English pivot and back-translation. These are deliberately applied
# only after both translations have been routed through English; target-language
# grammar and vocabulary are never assumed here.
ENGLISH_EQUIVALENCE_GROUPS = (
    {"begin", "start", "commence", "starter"},
    {"perform", "execute", "do"},
    {"take", "taken"},
    {"give", "given"},
    {"eat", "food"},
    {"become", "be"},
    {"remain", "stay"},
    {"hold", "keep", "store", "preserve"},
    {"stand", "get"},
    {"lend", "borrow"},
    {"put", "set"},
    {"move", "progress"},
    {"sell", "sale"},
    {"carry", "wear"},
    {"pay", "payable"},
    {"lose", "loss"},
    {"win", "gain"},
    {"awaken", "wake"},
    {"exit", "quit"},
    {"switch", "disable"},
    {"sicken", "sick"},
    {"serve", "administer"},
    {"ask", "question", "inquire"},
    {"reply", "answer", "respond"},
    {"quit", "stop", "cease"},
    {"seek", "search", "look"},
    {"teach", "instruct"},
    {"travel", "journey"},
    {"receive", "get"},
    {"work", "labor"},
    {"live", "reside"},
    {"carry", "transport"},
    {"prepare", "ready"},
    {"die", "perish"},
    {"help", "assist"},
    {"buy", "purchase"},
    {"sell", "vend"},
    {"choose", "select"},
    {"find", "discover"},
    {"explain", "clarify"},
    {"send", "dispatch"},
    {"continue", "proceed"},
    {"remember", "recall"},
    {"forget", "neglect"},
    {"wash", "clean"},
    {"shave", "groom"},
    {"run", "sprint"},
)

ENGLISH_EQUIVALENTS = {}
for group in ENGLISH_EQUIVALENCE_GROUPS:
    for word in group:
        ENGLISH_EQUIVALENTS.setdefault(word, set()).update(group)


def english_lemma(token):
    """Normalize common English inflections without depending on target language."""
    irregular = {
        "taken": "take", "given": "give", "eaten": "eat", "written": "write",
        "spoken": "speak", "seen": "see", "gone": "go", "done": "do", "worn": "wear",
        "made": "make", "known": "know", "sales": "sale", "kept": "keep", "preparing": "prepare",
        "traveling": "travel", "travelling": "travel",
        "arriving": "arrive", "losing": "lose", "singing": "sing", "laughing": "laugh",
    }
    if token in irregular:
        return irregular[token]
    if len(token) > 5 and token.endswith("ies"):
        return token[:-3] + "y"
    if len(token) > 5 and token.endswith(("ing", "ed")):
        stem = token[:-3] if token.endswith("ing") else token[:-2]
        if len(stem) > 2 and stem[-1:] == stem[-2:-1] and not stem.endswith("ll"):
            stem = stem[:-1]
        if stem.endswith(("v", "ar", "at", "iz")):
            stem += "e"
        return stem
    if len(token) > 4 and token.endswith("es"):
        return token[:-2]
    if len(token) > 3 and token.endswith("s"):
        return token[:-1]
    return token


def normalize_english_pivot(value):
    """Collapse common Argos repetition artifacts in the English source pivot."""
    tokens = re.findall(r"[a-z0-9]+(?:['’][a-z0-9]+)?", value.casefold())
    if not tokens:
        return value.strip()

    # Models sometimes translate an infinitive as e.g. "Traveling to Travel".
    # If the first and last words are the same English lemma, keep one verb.
    if len(tokens) == 3 and tokens[1] in {"to", "a", "in", "for"}:
        if english_lemma(tokens[0]) == english_lemma(tokens[2]):
            return english_lemma(tokens[2])

    # Collapse duplicated beginnings such as "seem to seem to sound".
    if len(tokens) >= 5 and len(tokens) % 2 == 1:
        half = len(tokens) // 2
        if tokens[:half] == tokens[half:half * 2]:
            tokens = tokens[:half] + tokens[half * 2:]

    # A fully repeated pivot ("wait wait wait") is a model artifact, not
    # additional meaning. Keep its lexical cue once for the target model.
    if len(set(tokens)) == 1:
        tokens = tokens[:1]
    return " ".join(tokens)


def english_lemma_variants(token):
    """Return conservative English lemma candidates, including silent-e forms."""
    lemma = english_lemma(token)
    variants = {lemma}
    # English gerunds often drop a final silent e (baking -> bake,
    # driving -> drive). Keep the plain stem too, so forms such as
    # running -> run continue to work.
    if token.endswith("ing") and len(lemma) >= 3 and not lemma.endswith("e"):
        variants.add(lemma + "e")
    return variants


def english_equivalent(left, right):
    left_variants = english_lemma_variants(left)
    right_variants = english_lemma_variants(right)
    for left_lemma in left_variants:
        for right_lemma in right_variants:
            if left_lemma == right_lemma:
                return True
            if right_lemma in ENGLISH_EQUIVALENTS.get(left_lemma, {left_lemma}):
                return True
            if left_lemma in ENGLISH_EQUIVALENTS.get(right_lemma, {right_lemma}):
                return True
    return False


def has_repeated_token_artifact(value):
    """Catch obvious model loops without assuming anything about the target language."""
    tokens = re.findall(r"[^\W_]+", value.casefold(), flags=re.UNICODE)
    if not tokens:
        return False
    counts = {}
    for token in tokens:
        counts[token] = counts.get(token, 0) + 1
        if counts[token] >= 3:
            return True
    return False


def compact_debug_value(value, limit=180):
    """Keep debug logs readable even when a model emits a very long repetition."""
    tokens = re.findall(r"[^\W_]+|[^\w\s]", value, flags=re.UNICODE)
    compact = []
    index = 0
    while index < len(tokens):
        end = index + 1
        while end < len(tokens) and tokens[end].casefold() == tokens[index].casefold():
            end += 1
        count = end - index
        compact.append(tokens[index] + (f"×{count}" if count > 1 else ""))
        index = end
    rendered = " ".join(compact)
    if len(rendered) > limit:
        rendered = rendered[:limit - 1].rstrip() + "…"
    return rendered


def round_trip_matches(pivot, back_translation):
    """Compare English meanings flexibly while rejecting noisy round-trips."""
    expected = english_comparison_tokens(pivot)
    actual = english_comparison_tokens(back_translation)
    if not expected or not actual:
        return False

    # Repeated content words are a strong sign of a malformed phrase.
    if len(actual) != len(set(actual)):
        return False

    # The pivot itself is frequently noisy (e.g. "start start" or
    # "seem to seem to sound"). Treat it as a set of possible meaning cues.
    # Every meaningful word in the back-translation must be supported by the
    # pivot, either lexically, morphologically, or by a conservative synonym.
    return all(
        word in {"be", "am", "is", "are", "was", "were", "been", "being"}
        and len(actual) > 1
        or any(english_equivalent(word, cue) for cue in expected)
        for word in actual
    )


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
    english_verb = normalize_english_pivot(english_verb)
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
        if has_repeated_token_artifact(candidate):
            if debug:
                print(
                    f"REJECT {source}:{word} | repeated-token artifact | "
                    f"candidate={compact_debug_value(candidate)!r}",
                    file=sys.stderr,
                )
            continue
        if not round_trip_route:
            return candidate
        back_translation = translate.translate(candidate, target, "en").strip()
        matches = round_trip_matches(english_verb, back_translation)
        if debug and not matches:
            print(
                f"REJECT {source}:{word} | pivot={compact_debug_value(english_verb)!r} "
                f"| candidate={compact_debug_value(candidate)!r} "
                f"| back={compact_debug_value(back_translation)!r}",
                file=sys.stderr,
            )
        if matches:
            return candidate

    if debug and not candidates:
        print(
            f"REJECT {source}:{word} | pivot={compact_debug_value(english_verb)!r} "
            f"| no target candidate",
            file=sys.stderr,
        )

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
