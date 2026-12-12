import unittest

from scripts.argos_translate import (
    compact_debug_value,
    english_equivalent,
    has_repeated_token_artifact,
    normalize_english_pivot,
    round_trip_matches,
    translate_infinitive,
)


class FakeTranslator:
    def __init__(self):
        self.calls = []

    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("es", "en"):
            return {"hacer": "do", "hablar": "speak"}.get(text, "speak")
        if (source, target) == ("fr", "en"):
            return "to be"
        if (source, target) == ("en", "nl"):
            return {"to speak": "spreken", "to be": "zijn"}.get(text, text)
        if (source, target) == ("nl", "en"):
            return {"spreken": "speak", "zijn": "be"}.get(text, text)
        return text


class DirectModelTranslator(FakeTranslator):
    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("es", "fr"):
            return "parler"
        if (source, target) == ("es", "en"):
            return "speak"
        if (source, target) == ("fr", "en"):
            return "speak"
        return text


class QualityCheckTranslator(FakeTranslator):
    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("it", "en"):
            return {
                "aspettare": "wait",
                "ascoltare": "listen",
                "amare": "love",
                "rimanere": "remain",
                "pagare": "pay",
                "vincere": "win",
            }[text]
        if (source, target) == ("en", "nl"):
            return {
                "to wait": "wacht wacht wacht …",
                "to listen": "luisteren naar luisteren",
                "to love": "liefde tot liefde",
                "to remain": "blijf hier",
                "to pay": "loon",
                "to win": "win overwinning",
            }[text]
        if (source, target) == ("nl", "en"):
            return {
                "wacht wacht wacht …": "wait wait wait",
                "luisteren naar luisteren": "listen to listen",
                "liefde tot liefde": "love to love",
                "blijf hier": "stay here",
                "loon": "wage",
                "win overwinning": "win victory",
            }[text]
        return text


class GermanToTurkishTranslator(FakeTranslator):
    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("de", "en"):
            return "baking"
        if (source, target) == ("en", "tr"):
            return "fırınlamak için"
        if (source, target) == ("tr", "en"):
            return "to bake"
        return text


class ArgosInfinitiveTranslationTest(unittest.TestCase):
    def test_adds_english_infinitive_context_before_target_translation(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "nl", round_trip_route=True)
        self.assertEqual("spreken", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("to speak", "en", "nl"), ("spreken", "nl", "en")],
            translator.calls,
        )

    def test_preserves_verb_form_when_translating_french_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "nl", round_trip_route=True)
        self.assertEqual("zijn", result)
        self.assertEqual(
            [("être", "fr", "en"), ("to be", "en", "nl"), ("zijn", "nl", "en")],
            translator.calls,
        )

    def test_removes_existing_english_to_prefix(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "en")
        self.assertEqual("be", result)
        self.assertEqual([("être", "fr", "en")], translator.calls)

    def test_does_not_return_english_pivot_unchanged_for_non_english_target(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hacer", "es", "nl", direct_route=True)
        self.assertEqual("", result)
        self.assertEqual(
            [("hacer", "es", "en"), ("hacer", "es", "nl"), ("to do", "en", "nl")],
            translator.calls,
        )

    def test_english_pivot_leak_check_is_not_hardcoded_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "fr", direct_route=True)
        self.assertEqual("", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("hablar", "es", "fr"), ("to speak", "en", "fr")],
            translator.calls,
        )

    def test_uses_direct_language_model_when_it_produces_a_translation(self):
        translator = DirectModelTranslator()
        result = translate_infinitive(
            translator, "hablar", "es", "fr", direct_route=True, round_trip_route=True
        )
        self.assertEqual("parler", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("hablar", "es", "fr"), ("parler", "fr", "en")],
            translator.calls,
        )

    def test_normalizes_repeated_english_pivot_artifacts(self):
        self.assertEqual("travel", normalize_english_pivot("Traveling to Travel"))
        self.assertEqual("decide", normalize_english_pivot("Decide to Decide"))
        self.assertEqual("become", normalize_english_pivot("Become a Become"))
        self.assertEqual("participate", normalize_english_pivot("Participate in participating"))
        self.assertEqual("seem to sound", normalize_english_pivot("seem to seem to sound"))
        self.assertEqual("wait", normalize_english_pivot("wait wait wait wait"))

    def test_detects_repeated_target_tokens_without_language_specific_rules(self):
        self.assertTrue(has_repeated_token_artifact("bulundu found found found found"))
        self.assertTrue(has_repeated_token_artifact("Uçan Uçan Uçan"))
        self.assertFalse(has_repeated_token_artifact("kaçmak için"))
        self.assertFalse(has_repeated_token_artifact("to keep"))

    def test_compacts_and_truncates_long_debug_values(self):
        self.assertEqual("found×5", compact_debug_value("found found found found found"))
        rendered = compact_debug_value(" ".join(["found"] * 100), limit=40)
        self.assertLessEqual(len(rendered), 40)
        self.assertTrue(rendered.endswith("…"))

    def test_english_gerunds_match_silent_e_infinitives(self):
        self.assertTrue(english_equivalent("baking", "bake"))
        self.assertTrue(english_equivalent("driving", "drive"))
        self.assertTrue(english_equivalent("running", "run"))

    def test_accepts_valid_translation_when_pivot_is_a_gerund(self):
        translator = GermanToTurkishTranslator()
        result = translate_infinitive(
            translator, "backen", "de", "tr", round_trip_route=True
        )
        self.assertEqual("fırınlamak için", result)
        self.assertEqual(
            [
                ("backen", "de", "en"),
                ("to baking", "en", "tr"),
                ("fırınlamak için", "tr", "en"),
            ],
            translator.calls,
        )

    def test_round_trip_accepts_a_prepositional_verb_translation(self):
        self.assertTrue(round_trip_matches("listen", "listen to"))

    def test_round_trip_accepts_inflections_and_common_english_paraphrases(self):
        self.assertTrue(round_trip_matches("working", "work"))
        self.assertTrue(round_trip_matches("preparing", "prepare"))
        self.assertTrue(round_trip_matches("calling", "call"))
        self.assertTrue(round_trip_matches("stand up", "get up"))
        self.assertTrue(round_trip_matches("exit", "quit"))
        self.assertTrue(round_trip_matches("receive", "get"))
        self.assertTrue(round_trip_matches("moving forward", "progress"))
        self.assertTrue(round_trip_matches("seem to sound", "sounds like"))
        self.assertTrue(round_trip_matches("sicken", "sick"))
        self.assertTrue(round_trip_matches("exit", "quit"))
        self.assertTrue(round_trip_matches("begin", "start"))
        self.assertTrue(round_trip_matches("perform", "execute"))
        self.assertTrue(round_trip_matches("ask", "questions"))
        self.assertTrue(round_trip_matches("continue to continue", "continue"))
        self.assertTrue(round_trip_matches("take", "to be taken"))
        self.assertTrue(round_trip_matches("remain", "stay"))
        self.assertTrue(round_trip_matches("become", "be"))
        self.assertTrue(round_trip_matches("eat", "food"))
        self.assertTrue(round_trip_matches("hold", "keep"))
        self.assertTrue(round_trip_matches("keep", "store"))
        self.assertTrue(round_trip_matches("keep", "preserve"))
        self.assertTrue(round_trip_matches("stand up", "get up"))
        self.assertTrue(round_trip_matches("lend", "borrow"))
        self.assertTrue(round_trip_matches("prepare", "preparing"))
        self.assertTrue(round_trip_matches("keep", "kept"))
        self.assertTrue(round_trip_matches("sell", "sales"))

    def test_round_trip_is_independent_of_target_language(self):
        # The quality gate compares the English pivot and English back-translation;
        # it must not rely on Dutch vocabulary or morphology.
        self.assertTrue(round_trip_matches("receive", "received"))
        self.assertTrue(round_trip_matches("teach", "teaching"))

    def test_round_trip_rejects_repeated_words_and_wrong_lexical_meanings(self):
        self.assertFalse(round_trip_matches("wait", "wait wait wait"))
        self.assertFalse(round_trip_matches("love", "love to love"))
        self.assertFalse(round_trip_matches("remain", "stay here"))
        self.assertFalse(round_trip_matches("pay", "wage"))
        self.assertFalse(round_trip_matches("prepare", "preparation"))
        self.assertFalse(round_trip_matches("serve", "should"))
        self.assertFalse(round_trip_matches("win", "win victory"))

    def test_rejects_unreliable_italian_to_dutch_outputs(self):
        translator = QualityCheckTranslator()
        for infinitive in ("aspettare", "ascoltare", "amare", "rimanere", "pagare", "vincere"):
            with self.subTest(infinitive=infinitive):
                self.assertEqual(
                    "",
                    translate_infinitive(
                        translator, infinitive, "it", "nl", round_trip_route=True
                    ),
                )


if __name__ == "__main__":
    unittest.main()
