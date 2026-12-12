# Verb-table data sources and attribution

This document describes the curated starter datasets staged in
`data/verb_tables/initial/` and the Cygnet-based process used to add verified
target-language verb lemmas.

## Current starter datasets

### English

`initial/en.json` contains 109 common irregular English verbs with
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

`initial/de.json` contains 133 commonly taught strong, mixed, modal, and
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

## Target-language meaning generation

Run `python3 scripts/generate_verb_meanings_from_cygnet.py --target-language nl`
to preview coverage, or add `--write` to update the local JSON datasets. The
generator uses the pinned Cygnet 2026.12.05 SQLite database and its separate
provenance database. It downloads both snapshots once into
`~/.cache/slovoklad/cygnet`; together they require roughly 480 MB compressed
and 1.5 GB unpacked. The application itself does not need these databases: it
imports the generated JSON offline.

A result is accepted only when the source and target entries are both tagged
`VERB`, both selected forms are rank-0 dictionary lemmas, and they share a
verb synset. Provenance is checked for the source entry, source sense, target
entry, target sense, and synset. Wiktionary/Kaikki-derived sources are rejected.
When multiple target lemmas tie for the greatest number of shared senses, the
generator records all tied verb lemmas as semicolon-separated alternatives
rather than choosing one arbitrarily. A missing verified match stays empty.

For the current starter lists with Dutch as target language, the pinned snapshot
produced this dry-run coverage:

| Source | Total | Verified | Multiple alternatives | No match |
|---|---:|---:|---:|---:|
| English | 109 | 108 | 52 | 1 |
| German | 133 | 90 | 61 | 43 |
| Spanish | 109 | 109 | 51 | 0 |
| French | 100 | 99 | 46 | 1 |
| Hebrew | 85 | 0 | 0 | 85 |
| Italian | 100 | 99 | 56 | 1 |
| Russian | 110 | 84 | 59 | 26 |

“Verified” includes entries with either one lemma or several equally supported
verb-lemma alternatives. “Multiple alternatives” is a subset of “Verified”;
those values are joined with semicolons in the local JSON.

The generator adds upstream source IDs, versions, URLs, licences, and citations
to each dataset's `sources` manifest and to the relevant verb's `source_ids`.
Retain these records when redistributing generated data; each upstream wordnet
keeps its own licence. Cygnet's database and provenance schemas are documented
in the [Cygnet repository](https://github.com/omwn/cygnet).

Historic `list_mode` and `list_group` keys are ignored when old library files\nare read and are omitted the next time those files are saved. They are not\ncategories in the current data model or learner-facing verb tables.
