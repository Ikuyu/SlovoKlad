import unittest

from scripts.classify_verb_table_data import (
    classify_verbs,
    frequency_lookup_form,
    is_compact_lemma,
)


class VerbTableDataClassifierTest(unittest.TestCase):
    def test_selects_top_frequency_eligible_lemmas_as_compact(self):
        verbs = [
            {"infinitive": "gehen"},
            {"infinitive": "sein"},
            {"infinitive": "unbekannt"},
            {"infinitive": "haben"},
        ]
        scores = {"gehen": 4.2, "sein": 5.1, "unbekannt": 0.0, "haben": 4.8}
        result, compact_count = classify_verbs(
            verbs, "de", compact_count=2,
            frequency_fn=lambda word, _language: scores[word],
        )
        self.assertEqual(2, compact_count)
        self.assertEqual(
            ["extended", "compact", "extended", "compact"],
            [verb["list_group"] for verb in result],
        )

    def test_english_compact_ranking_uses_lemma_and_both_principal_forms(self):
        verbs = [
            {"infinitive": "and", "forms": {"past_simple": "anded", "past_participle": "anded"}},
            {"infinitive": "ask", "forms": {"past_simple": "asked", "past_participle": "asked"}},
        ]
        scores = {
            "and": 5.0, "anded": 0.0,
            "ask": 4.0, "asked": 4.5,
        }
        result, compact_count = classify_verbs(
            verbs, "en", compact_count=1,
            frequency_fn=lambda word, _language: scores[word],
        )
        self.assertEqual(1, compact_count)
        self.assertEqual(["extended", "compact"], [v["list_group"] for v in result])

    def test_ties_are_resolved_alphabetically(self):
        verbs = [{"infinitive": "laufen"}, {"infinitive": "arbeiten"}]
        result, compact_count = classify_verbs(
            verbs, "de", compact_count=1,
            frequency_fn=lambda _word, _language: 3.5,
        )
        self.assertEqual(1, compact_count)
        self.assertEqual(["extended", "compact"], [v["list_group"] for v in result])

    def test_compact_filter_excludes_phrases_and_non_infinitive_russian_forms(self):
        self.assertFalse(is_compact_lemma("back out", "en"))
        self.assertFalse(is_compact_lemma("don't", "en"))
        self.assertFalse(is_compact_lemma("A.", "en"))
        self.assertFalse(is_compact_lemma("back-build", "en"))
        self.assertFalse(is_compact_lemma("common-place", "en"))
        self.assertFalse(is_compact_lemma("cum", "en"))
        self.assertFalse(is_compact_lemma("doe", "en"))
        self.assertFalse(is_compact_lemma("будучи", "ru"))
        self.assertFalse(is_compact_lemma("ведущий", "ru"))
        self.assertFalse(is_compact_lemma("-ти", "ru"))
        self.assertTrue(is_compact_lemma("делать", "ru"))
        self.assertTrue(is_compact_lemma("учиться", "ru"))

    def test_stress_mark_is_removed_but_umlaut_is_preserved(self):
        self.assertEqual("делать", frequency_lookup_form("дела́ть"))
        self.assertEqual("schön", frequency_lookup_form("schön"))

    def test_zero_frequency_entries_remain_extended(self):
        result, compact_count = classify_verbs(
            [{"infinitive": "unknown"}], "en",
            frequency_fn=lambda _word, _language: 0.0,
        )
        self.assertEqual(0, compact_count)
        self.assertEqual("extended", result[0]["list_group"])

    def test_rejects_unsupported_language(self):
        with self.assertRaises(ValueError):
            classify_verbs([], "fr")


if __name__ == "__main__":
    unittest.main()
