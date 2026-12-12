import unittest

from scripts.argos_translate import translate_infinitive


class FakeTranslator:
    def __init__(self):
        self.calls = []

    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("es", "en"):
            return {"hacer": "do", "hablar": "speak"}.get(text, "speak")
        if (source, target) == ("en", "nl"):
            return {"speak": "spreken", "be": "zijn"}.get(text, text)
        if (source, target) == ("fr", "en"):
            return "to be"
        return text


class DirectModelTranslator(FakeTranslator):
    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("es", "fr"):
            return "parler"
        if (source, target) == ("es", "en"):
            return "speak"
        return text


class ArgosInfinitiveTranslationTest(unittest.TestCase):
    def test_removes_english_infinitive_marker_before_target_translation(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "nl", direct_route=True)
        self.assertEqual("spreken", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("hablar", "es", "nl"), ("speak", "en", "nl")],
            translator.calls,
        )

    def test_preserves_verb_form_when_translating_french_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "nl", direct_route=True)
        self.assertEqual("zijn", result)
        self.assertEqual(
            [("être", "fr", "en"), ("être", "fr", "nl"), ("be", "en", "nl")],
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
            [("hacer", "es", "en"), ("hacer", "es", "nl"), ("do", "en", "nl")],
            translator.calls,
        )

    def test_english_pivot_leak_check_is_not_hardcoded_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "fr", direct_route=True)
        self.assertEqual("", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("hablar", "es", "fr"), ("speak", "en", "fr")],
            translator.calls,
        )

    def test_uses_direct_language_model_when_it_produces_a_translation(self):
        translator = DirectModelTranslator()
        result = translate_infinitive(translator, "hablar", "es", "fr", direct_route=True)
        self.assertEqual("parler", result)
        self.assertEqual([("hablar", "es", "en"), ("hablar", "es", "fr")], translator.calls)


if __name__ == "__main__":
    unittest.main()
