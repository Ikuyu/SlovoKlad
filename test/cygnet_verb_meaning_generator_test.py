import json
import sqlite3
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import generate_verb_meanings_from_cygnet as cygnet


class CygnetVerbMeaningGeneratorTest(unittest.TestCase):
    def test_normalize_form_removes_case_and_combining_marks(self):
        self.assertEqual(cygnet.normalize_form("ÉTUDIER"), "etudier")
        self.assertEqual(cygnet.normalize_form("быть"), "быть")

    def test_dominant_lemma_requires_unique_most_supported_candidate(self):
        candidates = [
            {"target_lemma": "zijn", "synset_rowid": 1, "source_codes": {"oewn", "odwn-nl"}},
            {"target_lemma": "zijn", "synset_rowid": 2, "source_codes": {"oewn", "odwn-nl"}},
            {"target_lemma": "wezen", "synset_rowid": 1, "source_codes": {"oewn", "odwn-nl"}},
        ]
        result = cygnet.choose_dominant_lemma(candidates)
        self.assertEqual(result["meaning"], "zijn")
        self.assertEqual(result["supporting_synsets"], 2)
        self.assertEqual(result["source_codes"], ["odwn-nl", "oewn"])

    def test_dominant_lemma_keeps_all_equally_supported_verified_lemmas(self):
        candidates = [
            {"target_lemma": "zijn", "synset_rowid": 1, "source_codes": {"odwn-nl"}},
            {"target_lemma": "wezen", "synset_rowid": 2, "source_codes": {"odwn-nl"}},
        ]
        result = cygnet.choose_dominant_lemma(candidates)
        self.assertEqual(result["meaning"], "wezen; zijn")
        self.assertTrue(result["ambiguous"])

    def test_rejects_wiktionary_and_kaikki_provenance(self):
        self.assertTrue(cygnet._is_wiktionary_source("wiktionary-en", {}))
        self.assertTrue(cygnet._is_wiktionary_source(
            "imported-resource", {"imported-resource": {"label": "Kaikki dictionary"}}
        ))
        self.assertFalse(cygnet._is_wiktionary_source(
            "odwn-nl", {"odwn-nl": {"label": "Open Dutch WordNet"}}
        ))

    def make_databases(self, source_code="oewn"):
        main = sqlite3.connect(":memory:")
        provenance = sqlite3.connect(":memory:")
        main.row_factory = sqlite3.Row
        provenance.row_factory = sqlite3.Row

        main.executescript("""
            CREATE TABLE languages (rowid INTEGER PRIMARY KEY, code TEXT UNIQUE);
            INSERT INTO languages VALUES (1, 'en'), (2, 'nl');
            CREATE TABLE entries (rowid INTEGER PRIMARY KEY, language_rowid INTEGER, pos TEXT);
            INSERT INTO entries VALUES (11, 1, 'VERB'), (22, 2, 'VERB');
            CREATE TABLE forms (rowid INTEGER PRIMARY KEY, entry_rowid INTEGER, form TEXT, normalized_form TEXT, rank INTEGER);
            INSERT INTO forms VALUES (101, 11, 'be', 'be', 0), (202, 22, 'zijn', 'zijn', 0);
            CREATE INDEX idx_forms_normalized ON forms(normalized_form);
            CREATE TABLE senses (rowid INTEGER PRIMARY KEY, entry_rowid INTEGER, synset_rowid INTEGER);
            INSERT INTO senses VALUES (111, 11, 33), (222, 22, 33);
            CREATE TABLE synsets (rowid INTEGER PRIMARY KEY, ili TEXT, pos TEXT);
            INSERT INTO synsets VALUES (33, 'i34708', 'VERB');
            CREATE TABLE resources (code TEXT, version TEXT, label TEXT, url TEXT, citation TEXT, licence TEXT);
            INSERT INTO resources VALUES
              ('oewn', '2025', 'Open English WordNet', 'https://example.test/oewn', 'OEWN citation', 'CC BY 4.0'),
              ('odwn-nl', '1.3', 'Open Dutch WordNet', 'https://example.test/odwn', 'ODWN citation', 'CC BY-SA 4.0'),
              ('pwn', '3.0', 'Princeton WordNet', 'https://wordnet.princeton.edu', 'PWN citation', 'WordNet');
        """)
        provenance.executescript("""
            CREATE TABLE prov_tables (rowid INTEGER PRIMARY KEY, name TEXT);
            INSERT INTO prov_tables VALUES (1, 'entries'), (2, 'senses'), (3, 'synsets');
            CREATE TABLE prov_resources (rowid INTEGER PRIMARY KEY, code TEXT);
            INSERT INTO prov_resources VALUES (1, 'oewn'), (2, 'odwn-nl'), (3, 'pwn');
            CREATE TABLE provenance (rowid INTEGER PRIMARY KEY, table_rowid INTEGER, item_rowid INTEGER, resource_rowid INTEGER);
            INSERT INTO provenance VALUES
              (1, 1, 11, 1), (2, 2, 111, 1),
              (3, 1, 22, 2), (4, 2, 222, 2),
              (5, 3, 33, 3);
        """)
        if source_code != "oewn":
            provenance.execute("UPDATE prov_resources SET code=? WHERE rowid=1", (source_code,))
            main.execute(
                "UPDATE resources SET code=?, label=? WHERE code='oewn'",
                (source_code, "Wiktionary import" if "wiki" in source_code else source_code),
            )
        return main, provenance

    def test_lookup_requires_shared_verb_synset_and_provenance(self):
        main, provenance = self.make_databases()
        try:
            result = cygnet.find_verified_candidates(main, provenance, [("en", "be")], "nl")
            self.assertEqual(len(result[("en", "be")]), 1)
            candidate = result[("en", "be")][0]
            self.assertEqual(candidate["target_lemma"], "zijn")
            self.assertEqual(candidate["source_codes"], {"oewn", "odwn-nl", "pwn"})
        finally:
            main.close()
            provenance.close()

    def test_lookup_rejects_wiktionary_provenance(self):
        main, provenance = self.make_databases(source_code="wiktionary-en")
        try:
            result = cygnet.find_verified_candidates(main, provenance, [("en", "be")], "nl")
            self.assertEqual(result, {})
        finally:
            main.close()
            provenance.close()

    def test_enrichment_preserves_other_locale_and_records_sources(self):
        document = {
            "language": "ru",
            "meaning_language": "en",
            "sources": [{"id": "existing", "name": "Existing source"}],
            "verbs": [{
                "infinitive": "быть",
                "meaning": "to exist",
                "source_ids": ["existing"],
            }],
        }
        candidates = {
            ("ru", "быть"): [{
                "target_lemma": "zijn",
                "synset_rowid": 33,
                "source_codes": {"russian-ru", "odwn-nl", "pwn"},
            }]
        }
        resources = {
            "russian-ru": {"label": "RuWordNet", "version": "2.0", "url": "https://example.test/ru", "licence": "CC BY-SA 4.0"},
            "odwn-nl": {"label": "Open Dutch WordNet", "version": "1.3", "url": "https://example.test/nl", "licence": "CC BY-SA 4.0"},
            "pwn": {"label": "Princeton WordNet", "version": "3.0", "url": "https://example.test/pwn", "licence": "WordNet"},
        }
        updated, stats = cygnet.enrich_dataset(document, candidates, resources, "nl")
        verb = updated["verbs"][0]
        self.assertEqual(verb["meanings"], {"en": "to exist", "nl": "zijn"})
        self.assertEqual(verb["meaning"], "zijn")
        self.assertIn("cygnet-russian-ru", verb["source_ids"])
        self.assertEqual(stats["matched"], 1)
        self.assertEqual(updated["meaning_language"], "nl")

    def test_enrichment_blanks_unverified_target_meaning(self):
        document = {
            "language": "fr",
            "meaning_language": "en",
            "sources": [],
            "verbs": [{"infinitive": "être", "meaning": "to be"}],
        }
        updated, stats = cygnet.enrich_dataset(document, {}, {}, "nl")
        verb = updated["verbs"][0]
        self.assertEqual(verb["meanings"], {"en": "to be", "nl": ""})
        self.assertEqual(verb["meaning"], "")
        self.assertEqual(stats["empty"], 1)


if __name__ == "__main__":
    unittest.main()
