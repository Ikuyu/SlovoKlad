# Verb-table data sources and attribution

This document describes the curated starter datasets currently staged in
`data/verb_tables/initial/`. It supersedes the earlier compact/extended
Wiktionary extraction plan for these initial lists.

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

The older Kaikki.org/Wiktextract extraction and classification scripts remain
in the repository for research and possible future use. Historic `list_mode`
and `list_group` keys are ignored when old library files are read and are
omitted the next time those files are saved. They are not categories in the
current data model or learner-facing verb tables.
