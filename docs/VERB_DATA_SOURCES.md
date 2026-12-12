# Verb-table data sources and attribution

This document describes the curated starter datasets staged in
`data/verb_tables/initial/` and the Cygnet-based process used to add verified
target-language verb lemmas.

## Current starter datasets

### English

`initial/en.json` contains 146 common irregular English verbs with
`past_simple`, `past_participle`, and independently added Dutch meanings.

The principal forms and selection are based on EnglishCue's published
[146-item irregular verbs list](https://englishcue.app/english-verbs/irregular-verbs-list).
EnglishCue explicitly licenses its English verb forms dataset under
[Creative Commons Attribution 4.0 (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/),
including commercial reuse and adaptation, provided attribution is retained.

Required attribution:

> EnglishCue (2026). English irregular verbs list and English verb forms dataset.
> https://englishcue.app/datasets/english-verb-forms. Licensed under CC BY 4.0.

The source manifest in `initial/en.json` records the source name, URL, licence,
citation, and access date. Dutch meanings were added for SlovoKlad and are not
claimed to be EnglishCue translations.

### German

`initial/de.json` contains 145 commonly taught strong, mixed, modal, and
irregular German verbs with `praeteritum`, `partizip_ii`, and Dutch meanings.

Forms and coverage were checked against German learner references including
Deutsch mit Anna's strong-verb list and D-Seite's overview of important strong
and irregular verbs. These references are recorded as verification sources,
not as grants of redistribution rights; no redistribution licence for their
tables has been established. The German entries and Dutch meanings are curated
for SlovoKlad rather than copied as a complete source table.

Some verbs have meaning-dependent or regional alternatives. Where useful,
the dataset retains common alternatives separated by ` / `. Before a public
release, review individual variants and obtain any permissions required for
the chosen source material.

## Data structure and provenance

Each language JSON file uses schema version 1 and includes:

- a language code and dataset version;
- an array of verbs with a stable `dataset_id`;
- language-specific forms stored under `forms`;
- a Dutch `meaning`;
- `source_ids` on each verb; and
- a `sources` manifest containing source and licence information.

Do not remove source manifests or per-verb provenance when editing or exporting
these datasets. New languages should follow the same approach: use a compact
learner-oriented list, verify the principal forms, add Dutch meanings, and
record a source whose reuse terms are clear. A reference used only for checking
forms must not be described as a licensed data source.

## Import behaviour

The curated files in `initial/` are staged application data. They are not
downloaded at runtime and are not automatically loaded on first startup.

The explicit CLI option `--import-verb-tables` replaces all existing verb
tables in the selected library after confirmation. It does not merge with
existing verb tables. Custom verbs, edits, and existing study state in those
tables are therefore lost. Ordinary vocabulary subjects are preserved. If the
user declines the confirmation, the library file is not changed.

## Target-language meaning generation\n\nRun `python3 scripts/generate_verb_meanings_from_cygnet.py --target-language nl`\nto preview coverage, or add `--write` to update the local JSON datasets. The\ngenerator uses the pinned Cygnet 2026.12.05 SQLite database and its separate\nprovenance database. It downloads both snapshots once into\n`~/.cache/slovoklad/cygnet`; together they require roughly 480 MB compressed\nand 1.5 GB unpacked. The application itself does not need these databases: it\nimports the generated JSON offline.\n\nA result is accepted only when the source and target entries are both tagged\n`VERB`, both selected forms are rank-0 dictionary lemmas, and they share a\nverb synset. Provenance is checked for the source entry, source sense, target\nentry, target sense, and synset. Wiktionary/Kaikki-derived sources are rejected.\nWhen multiple target lemmas tie for the greatest number of shared senses, the\ngenerator leaves the target meaning empty rather than guessing.\n\nThe generator adds upstream source IDs, versions, URLs, licences, and citations\nto each dataset's `sources` manifest and to the relevant verb's `source_ids`.\nRetain these records when redistributing generated data; each upstream wordnet\nkeeps its own licence. Cygnet's database and provenance schemas are documented\nin the [Cygnet repository](https://github.com/omwn/cygnet).\n\nHistoric `list_mode` and `list_group` keys are ignored when old library files\nare read and are omitted the next time those files are saved. They are not\ncategories in the current data model or learner-facing verb tables.
