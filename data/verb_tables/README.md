# Verb-table datasets

The curated starter datasets are stored in `initial/`:

- `initial/en.json`: 109 common English irregular verbs selected for learner courses and textbooks.
- `initial/de.json`: 133 common German strong, mixed, modal, and irregular verbs selected for learner courses and textbooks.
- `initial/fr.json`: 100 common French verbs selected for learner courses and textbooks.
- `initial/es.json`: 109 common Spanish verbs selected for learner courses and textbooks.
- `initial/it.json`: 100 common Italian verbs selected for learner courses and textbooks.
- `initial/ru.json`: 110 common Russian verbs selected for learner courses and textbooks.
- `initial/he.json`: 85 common Modern Hebrew verbs selected for learner courses and ulpan study.

They contain language-specific principal forms, stable dataset IDs, and per-language source manifests. Each file declares the language of its bundled meanings in `meaning_language` (Dutch for English and German; English for the other five datasets). In a saved library, meanings are stored by
learner language (for example `meanings.nl` or `meanings.de`), so one verb can have
a different translation for each learner's native language. Older `meaning` strings
remain readable as Dutch (`nl`) meanings. See [the initial dataset notes](initial/README.md)
for attribution and licensing details.

The Hebrew dataset stores unpointed Modern Hebrew forms: present third-person masculine and feminine singular, past third-person masculine and feminine singular, and future first-person singular. The verb להיות has no ordinary present-tense form, so its present fields are omitted.

The Russian dataset records grammatical aspect for every verb. Imperfective verbs show the first-person singular present; perfective verbs show the first-person singular future. Past forms are stored for masculine, feminine, neuter, and plural subjects. The verb быть has no ordinary present-tense personal form in modern Russian, so that field is intentionally blank.

The Italian dataset stores the first-person singular present form and the masculine singular past-participle citation form. For reflexive infinitives, the present form includes the reflexive pronoun (for example `mi sveglio`). Verbs that take `essere` form compound tenses with past-participle agreement in gender and number; the table stores the masculine singular reference form.

These files are not imported automatically at startup. To explicitly replace
all verb tables in an existing library, run:

```bash
bundle exec ruby app.rb --import-verb-tables path/to/library.json
```

The import uses the meanings already bundled with each dataset. Meanings are
stored by learner language (for example `meanings.nl` or `meanings.de`).
Online lookup can fill missing meanings for existing infinitives; see
“Fill missing meanings online” below. Meanings can also be added or edited manually.

To remove all verb tables and their contents while preserving the library's other vocabulary, run:

```bash
bundle exec ruby app.rb --reset-verb-tables path/to/library.json
```

This reset requires an explicit `y` confirmation; pressing Enter cancels it.

The command displays a destructive-change warning and asks for confirmation.
It rebuilds existing verb tables. Custom verbs and form edits are removed, while meanings for matching infinitives are retained. The library's ordinary vocabulary subjects are preserved. Without the switch,
verb-table data is left untouched.

The older Kaikki.org/Wiktextract extraction scripts and notices in this
directory are retained as research/build tooling; they are not the source of
the current English and German initial lists.


## Fill missing meanings online

To fill empty meaning fields for verbs already present in all verb tables, SlovoKlad
uses Google's undocumented web translation endpoint at
`https://translate.google.com/translate_a/single`. No account, API key, or
payment card is required:

```bash
bundle exec ruby app.rb --fill-verb-meanings nl path/to/library.json
```

The requested language code is the target language; each verb table supplies
its own source language. The exact source form is sent as stored, without
normalization or assumptions about its grammatical form. Translation is
requested directly from source to target language; no English pivot is used.

**Important limitations:** this is an unofficial consumer endpoint, not Google's
supported Cloud Translation API. It has no service guarantee or published quota
for this use and may be changed, rate-limited, or blocked without notice. A
HTTP 403/429 response or a non-JSON response disables further Google requests
for the remainder of that command run. Network failures are reported without
stopping processing of the other verbs.

Before saving, SlovoKlad checks whether the translated expression is recorded
as a verb lemma in Wikidata Lexemes. This is a lexical plausibility check, not
a guarantee of idiomatic translation: Wikidata coverage is incomplete, and
unconfirmed candidates are left blank. Temporary Wikidata HTTP errors (429,
500, 502, 503, or 504) and network timeouts are reported separately as
retryable; they are not treated as lexical rejections and are not cached as
successful validations. Existing meanings are never overwritten. Successful
translations and positive lexical checks are cached under
`~/.cache/slovoklad/verb_meanings.json` where supported. The cache contains
lookup results only, not a local translation model. Google Translate and
Wikidata are recorded as separate provenance sources.

The previous anonymous MyMemory implementation and its tests remain in the
repository for reference, but the CLI currently uses Google Translate.
