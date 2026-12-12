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
            return "spreken"
        if (source, target) == ("fr", "en"):
            return "to be"
        if (source, target) == ("en", "nl") and text == "to be":
            return "zijn"
        return text


class ArgosInfinitiveTranslationTest(unittest.TestCase):
    def test_adds_english_infinitive_cue_before_target_translation(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "hablar", "es", "nl")
        self.assertEqual("spreken", result)
        self.assertEqual(
            [("hablar", "es", "en"), ("to speak", "en", "nl")],
            translator.calls,
        )

    def test_removes_existing_english_to_prefix(self):
        translator = FakeTranslator()
        result = translate_infinitive(translator, "être", "fr", "en")
        self.assertEqual("be", result)
        self.assertEqual([("être", "fr", "en")], translator.calls)


if __name__ == "__main__":
    unittest.main()
