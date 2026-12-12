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

The Hebrew dataset stores unpointed Modern Hebrew forms: present third-person masculine and feminine singular, past third-person masculine and feminine singular, and future first-person singular. The verb להיות has no ordinary present-tense form, so its present fields are omitted.\n\nThe Russian dataset records grammatical aspect for every verb. Imperfective verbs show the first-person singular present; perfective verbs show the first-person singular future. Past forms are stored for masculine, feminine, neuter, and plural subjects. The verb быть has no ordinary present-tense personal form in modern Russian, so that field is intentionally blank.

The Italian dataset stores the first-person singular present form and the masculine singular past-participle citation form. For reflexive infinitives, the present form includes the reflexive pronoun (for example `mi sveglio`). Verbs that take `essere` form compound tenses with past-participle agreement in gender and number; the table stores the masculine singular reference form.

These files are not imported automatically at startup. To explicitly replace
all verb tables in an existing library, run:

```bash
bundle exec ruby app.rb --import-verb-tables path/to/library.json

# Set the Meaning column to Dutch and fill missing translations:
bundle exec ruby app.rb --import-verb-tables --meaning-language nl path/to/library.json
```

The optional `--meaning-language LANG` option validates the language against English Wiktionary, then fills only missing translations in that language. Existing bundled meanings and existing translations are preserved. A language or network error aborts before the verb tables are replaced; individual verbs without a translation are reported and left blank for that language. The library filename can appear before or after the options.

To fill missing meanings in verb tables already in a library without replacing its data, run:

```bash
bundle exec ruby app.rb --meaning-language nl path/to/library.json
```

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
