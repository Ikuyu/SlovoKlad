import unittest

from scripts.classify_verb_table_data import (
    classify_verbs,
    is_compact_verb,
    is_irregular_english,
    is_irregular_german,
    is_irregular_russian,
)


class VerbTableDataClassifierTest(unittest.TestCase):
    def test_english_irregular_principal_forms_are_compact(self):
        self.assertTrue(is_irregular_english({
            "infinitive": "go",
            "forms": {"past_simple": "went", "past_participle": "gone"},
        }))
        self.assertTrue(is_irregular_english({
            "infinitive": "write",
            "forms": {"past_simple": "wrote", "past_participle": "written"},
        }))

    def test_english_regular_spelling_rules_stay_extended(self):
        for lemma, past in (("ask", "asked"), ("study", "studied"), ("stop", "stopped"), ("love", "loved")):
            with self.subTest(lemma=lemma):
                self.assertFalse(is_irregular_english({
                    "infinitive": lemma,
                    "forms": {"past_simple": past, "past_participle": past},
                }))

    def test_english_requires_both_principal_forms(self):
        self.assertFalse(is_irregular_english({
            "infinitive": "go",
            "forms": {"past_simple": "went"},
        }))

    def test_english_multiword_verbs_stay_extended(self):
        for lemma, form in (("abide by", "abided by"), ("act the fool", "acted the fool")):
            with self.subTest(lemma=lemma):
                self.assertFalse(is_irregular_english({
                    "infinitive": lemma,
                    "forms": {"past_simple": form, "past_participle": form},
                }))

    def test_english_short_cvc_regular_verbs_stay_extended(self):
        self.assertFalse(is_irregular_english({
            "infinitive": "ab",
            "forms": {"past_simple": "abbed", "past_participle": "abbed"},
        }))

    def test_german_strong_and_mixed_verbs_are_compact(self):
        strong = {
            "infinitive": "gehen",
            "forms": {"praeteritum": "ging", "partizip_ii": "gegangen"},
        }
        mixed = {
            "infinitive": "denken",
            "forms": {"praeteritum": "dachte", "partizip_ii": "gedacht"},
        }
        self.assertTrue(is_irregular_german(strong))
        self.assertTrue(is_irregular_german(mixed))

    def test_german_regular_weak_verbs_stay_extended(self):
        regular = {
            "infinitive": "arbeiten",
            "forms": {"praeteritum": "arbeitete", "partizip_ii": "gearbeitet"},
        }
        self.assertFalse(is_irregular_german(regular))

    def test_german_separable_prefix_verbs_are_classified_by_their_base(self):
        for verb, expected in (
            ({"infinitive": "abarbeiten", "forms": {"praeteritum": "arbeitete ab", "partizip_ii": "abgearbeitet"}}, False),
            ({"infinitive": "abbauen", "forms": {"praeteritum": "baute ab", "partizip_ii": "abgebaut"}}, False),
            ({"infinitive": "abbiegen", "forms": {"praeteritum": "bog ab", "partizip_ii": "abgebogen"}}, True),
        ):
            with self.subTest(lemma=verb["infinitive"]):
                self.assertEqual(expected, is_irregular_german(verb))

    def test_german_auxiliaries_and_modals_are_compact(self):
        for lemma in ("sein", "haben", "werden", "können", "müssen"):
            with self.subTest(lemma=lemma):
                self.assertTrue(is_irregular_german({"infinitive": lemma, "forms": {}}))

    def test_russian_core_irregular_verbs_are_compact(self):
        for lemma in ("хотеть", "бежать", "есть", "дать", "быть", "идти", "мочь"):
            with self.subTest(lemma=lemma):
                self.assertTrue(is_irregular_russian({"infinitive": lemma}))

    def test_russian_productive_conjugation_classes_stay_extended(self):
        for lemma in ("делать", "писать", "говорить", "учиться"):
            with self.subTest(lemma=lemma):
                self.assertFalse(is_irregular_russian({"infinitive": lemma}))

    def test_classifies_all_records_without_a_fixed_limit(self):
        verbs = [
            {"infinitive": "go", "forms": {"past_simple": "went", "past_participle": "gone"}},
            {"infinitive": "ask", "forms": {"past_simple": "asked", "past_participle": "asked"}},
        ]
        result, compact_count = classify_verbs(verbs, "en")
        self.assertEqual(1, compact_count)
        self.assertEqual(["compact", "extended"], [verb["list_group"] for verb in result])

    def test_rejects_unsupported_language(self):
        with self.assertRaises(ValueError):
            classify_verbs([], "fr")

    def test_dispatches_by_language(self):
        self.assertTrue(is_compact_verb({
            "infinitive": "fahren",
            "forms": {"praeteritum": "fuhr", "partizip_ii": "gefahren"},
        }, "de"))


if __name__ == "__main__":
    unittest.main()
