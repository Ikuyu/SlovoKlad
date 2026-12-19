# Verb-table data sources and attribution

This document describes the curated, meaning-free starter datasets staged in
`data/verb_tables/initial/` and their form sources.

## Current starter datasets

### English

`initial/en.json` contains 109 common irregular English verbs with
`past_simple` and `past_participle`. No meanings are included.

The principal forms and selection are based on EnglishCue's published
[146-item irregular verbs list](https://englishcue.app/english-verbs/irregular-verbs-list).
EnglishCue explicitly licenses its English verb forms dataset under
[Creative Commons Attribution 4.0 (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/),
including commercial reuse and adaptation, provided attribution is retained.

Required attribution:

> EnglishCue (2026). English irregular verbs list and English verb forms dataset.
> https://englishcue.app/datasets/english-verb-forms. Licensed under CC BY 4.0.

The source manifest in `initial/en.json` records the source name, URL, licence,
citation, and access date.

### German

`initial/de.json` contains 133 commonly taught strong, mixed, modal, and
irregular German verbs with `praeteritum` and `partizip_ii`. No meanings are included.

Forms and coverage were checked against German learner references including
Deutsch mit Anna's strong-verb list and D-Seite's overview of important strong
and irregular verbs. These references are recorded as verification sources,
not as grants of redistribution rights; no redistribution licence for their
tables has been established. The German entries are curated for SlovoKlad rather than copied as a complete source table.

Some verbs have regional or form variants. Where useful, the dataset retains
common alternatives separated by ` / `. Before a public release, review
individual variants and obtain any permissions required for the chosen source
material.

## Data structure and provenance

Each language JSON file uses schema version 1 and includes:

- a language code and dataset version;
- an array of verbs with a stable `dataset_id`;
- language-specific forms stored under `forms`;
- `source_ids` on each verb; and
- a `sources` manifest containing source and licence information.

Do not remove source manifests or per-verb provenance when editing or exporting
these datasets. New languages should follow the same approach: use a compact
learner-oriented list, verify the principal forms, and record a source whose reuse terms are clear. Meaning fields must not be included in packaged datasets; users add them after import. A reference used only for checking
forms must not be described as a licensed data source.

## Import behaviour

The curated files in `initial/` are staged application data. They are not
downloaded at runtime and are not automatically loaded on first startup.

The explicit CLI option `--import-verb-tables` replaces all existing verb
tables in the selected library after confirmation. It does not merge with
existing verb tables. Custom verbs, edits, and existing study state in those
tables are therefore lost. Ordinary vocabulary subjects are preserved. If the
user declines the confirmation, the library file is not changed.

## Meaning policy

Starter datasets contain no meanings or target-language glosses. After import, users may enter meanings themselves or use SlovoKlad's **Fill meanings** feature. In the TUI, each action first asks for a target language code and validates it, then asks for the route. The language code is entered in the status bar and confirmed with Enter; route/mode choices use the existing single-key 1/2 convention and yes/no questions use y/n, without pop-ups. The CLI takes the target language as its LANG argument. Each action asks the user to choose one of two independent routes:

- **Cygnet:** direct verb-to-verb lookup in the local Cygnet multilingual WordNet database. If the database is not present, SlovoKlad asks permission to download it (approximately 90 MB compressed) into the user's cache. Declining the download uses Google Translate for that action; the decision is not remembered.
- **Google Translate:** online candidate translation followed by the existing language-neutral verb validation pipeline. This route does not require the Cygnet database.

After choosing a route (and, when needed, answering the y/n Cygnet download question), the user chooses one of two actions: (1) fill empty target-language fields only, preserving existing meanings; or (2) fetch all meanings again. Option 2 requires a separate y/n confirmation because it replaces existing meanings in that target language, including manually entered meanings. This choice is explicit and is requested on every Fill meanings action. No origin inference is attempted. In fill-empty mode, SlovoKlad checks its curated source/target pair data before using the selected route. In fetch-all mode, curated data is bypassed so every lookup goes directly through the selected route; if no replacement is found, the previous meaning is retained. Retrieved meanings record source provenance. Cygnet matches a source verb entry to a target verb entry through a shared verb synset; no separate external part-of-speech validation is applied to those results. The CLI and TUI use the same meaning-fill service.
