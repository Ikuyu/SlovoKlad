import unittest

from scripts.argos_translate import translate_infinitive


class FakeTranslator:
    def __init__(self):
        self.calls = []

    def translate(self, text, source, target):
        self.calls.append((text, source, target))
        if (source, target) == ("es", "en"):
            return "speak"
        if (source, target) == ("en", "nl"):
            return {"speak": "spreken", "be": "zijn"}.get(text, text)
        if (source, target) == ("fr", "en"):
            return "to be"
        return text


class ArgosInfinitiveTranslationTest(unittest.TestCase):
    def test_removes_english_infinitive_marker_before_target_translation(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "nl")
        self.assertEqual("spreken", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("speak", "en", "nl")],
            translator.calls,
        )

    def test_preserves_verb_form_when_translating_french_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "nl")
        self.assertEqual("zijn", result)
        self.assertEqual([("être", "fr", "en"), ("be", "en", "nl")], translator.calls)

    def test_removes_existing_english_to_prefix(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "en")
        self.assertEqual("be", result)
        self.assertEqual([("être", "fr", "en")], translator.calls)

    def test_does_not_return_english_pivot_unchanged_for_non_english_target(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hacer", "es", "nl")
        self.assertEqual("", result)
        self.assertEqual(
            [("hacer", "es", "en"), ("do", "en", "nl")],
            translator.calls,
        )

    def test_english_pivot_leak_check_is_not_hardcoded_to_dutch(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "fr")
        self.assertEqual("", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("speak", "en", "fr")],
            translator.calls,
        )


if __name__ == "__main__":
    unittest.main()
