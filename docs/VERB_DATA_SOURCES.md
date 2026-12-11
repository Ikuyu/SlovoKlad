# Verb-table data sources and attribution

This document applies to the preprocessed verb-form data distributed with SlovoKlad.
It is separate from the SlovoKlad application source code and its project license.

## Upstream sources

The verb-form data is derived from Wiktionary and distributed in machine-readable
form by [Kaikki.org](https://kaikki.org/). Kaikki.org extracts Wiktionary content
with [Wiktextract](https://github.com/tatuylonen/wiktextract), a project created
by Tatu Ylonen.

Use the Wiktionary edition matching each target language. Kaikki.org currently
publishes separate raw Wiktextract JSONL dumps for English, German, and Russian.
This keeps each input smaller and uses the language's own inflection conventions.

- English: English Wiktionary, approximately 2.9 GB compressed; dump dated 2026-10-01, extracted 2026-10-30 with Wiktextract identifiers `19f9a30` and `6f96ddf`.
- German: German Wiktionary, approximately 299.0 MB compressed; dump dated 2026-12-01, extracted 2026-12-11 with identifiers `1f1050a` and `43967f1`.
- Russian: Russian Wiktionary, approximately 272.5 MB compressed; dump dated 2026-11-01, extracted 2026-11-02 with identifiers `19f9a30` and `6f96ddf`.

The download page is updated regularly, so record the actual dump date and
Wiktextract extraction identifiers used for every generated file. These are
one-time preprocessing inputs, not application dependencies. The generated
SlovoKlad JSON files should contain only selected verb records and be much
smaller.

- [Kaikki.org raw Wiktextract downloads](https://kaikki.org/dictionary/rawdata.html)
- [Kaikki.org English edition](https://kaikki.org/dictionary/)
- [Kaikki.org German raw-data page](https://kaikki.org/dewiktionary/rawdata.html)
- [Kaikki.org Russian raw-data page](https://kaikki.org/ruwiktionary/rawdata.html)
- [Wiktionary](https://www.wiktionary.org/)

## Attribution

When a generated dataset is distributed, retain this attribution with it:

> Verb-form data adapted from Wiktionary, contributed by Wiktionary contributors;
> extracted with Wiktextract by Tatu Ylonen and obtained from Kaikki.org.
> Source: https://kaikki.org/ and https://www.wiktionary.org/.
> The data has been filtered and reformatted for SlovoKlad; definitions,
> translations, and unrelated dictionary fields are not included.

The corresponding generated-data manifest must additionally identify the exact
source edition, source snapshot or dump date, download URL, Wiktextract version
(or Kaikki extraction identifier when available), generation date, and any
project-specific filtering or corrections. Do not publish a generated dataset
without completing those fields.

## Licences

Kaikki.org states that its Wiktionary-derived data is made available under the
same licences as Wiktionary: the
[Creative Commons Attribution-ShareAlike 4.0 International licence
(CC BY-SA 4.0)](https://creativecommons.org/licenses/by-sa/4.0/) and the
[GNU Free Documentation License (GFDL)](https://www.gnu.org/licenses/fdl-1.3.html).

The generated Wiktionary-derived data must retain the required attribution and
licence notices and comply with the applicable ShareAlike terms. The source
data's licence does not change the licence of SlovoKlad's unrelated application
code. This notice is informational and is not legal advice; review the upstream
licence terms before each data release.

## What SlovoKlad retains

The generated files are intended to contain only the verb lemma, the principal
language-specific forms used by SlovoKlad, and the list classification needed
for the compact/extended view. The Meaning field is intentionally empty.
Definitions, translations, examples, audio, and other dictionary metadata are
not copied into the application dataset.

The compact list must be a documented subset of the extended list. Its selection
criteria and any frequency source must be recorded separately from the extraction
process. Do not infer frequency or commonness from the mere presence of a
Wiktionary entry.

## Compact-list selection: irregular and non-rule-based verbs

The compact list is intended as a school-style learning list of verbs whose
principal forms cannot simply be produced by applying the ordinary conjugation
rules. It is not a frequency ranking and has no fixed item limit. The extended
list continues to contain all extracted verbs, including regular verbs.

The selection is language-specific:

- **English:** include a verb when its past simple or past participle differs
  from the common regular `-ed` spelling rules. The classifier accounts for
  common regular patterns such as adding `-ed`, adding `-d`, changing
  consonant + `y` to `-ied`, and consonant doubling. Both principal forms
  must be available. This is a practical heuristic; ambiguous or dialectal
  variants should be reviewed against established learner references.
- **German:** include strong verbs, mixed verbs whose lexical stem changes,
  and the conventional auxiliary/modal verbs (`sein`, `haben`, `werden`,
  `dürfen`, `können`, `mögen`, `müssen`, `sollen`, `wollen`).
  Regular weak verbs remain in the extended list. The form-based classifier
  uses the preterite and Partizip II forms; unusual or variant forms should be
  checked against a learner reference.
- **Russian:** include a deliberately small core set of verbs with genuinely
  irregular or mixed conjugation/principal forms: `бежать`, `быть`,
  `дать`, `есть`, `идти`, and `хотеть`. Productive conjugation classes
  and predictable stem alternations remain in the extended list. This is a
  curated starter set, not a claim that no other Russian verb has an irregular
  form.

The classifier records its language-specific method and reference URLs in the
generated JSON selection metadata. The reference basis includes the
[British Council irregular verb list](https://learnenglish.britishcouncil.org/free-resources/grammar/english-grammar-reference/irregular-verbs)
and [Cambridge irregular verb table](https://dictionary.cambridge.org/grammar/british-grammar/irregular-verbs)
for English; [DeutschPlus strong verbs](https://www.deutschplus.net/en/pages/Tabelle_starker_Verben)
and the [University of Michigan overview of strong, weak, and mixed verbs](https://sites.lsa.umich.edu/german-resources/grammatik/strong-weak-mixed/)
for German; and established Russian grammar references including Wade's
*A Comprehensive Russian Grammar* and the Chamilanguerusse reference on
irregular verbs. These references guide the selection policy; Wiktionary via
Kaikki.org remains the source of the bundled inflected forms.

The classifier has no third-party Python package dependency. The previous
word-frequency ranking is no longer used for compact-list selection, and
frequency-derived metadata is not written to newly generated datasets.

## Reproducible extraction

The first-stage extractor is
`scripts/generate_verb_table_data.rb`. It reads Wiktextract JSONL or compressed
JSONL one record at a time and selects verb lemmas from the matching language
edition. It rejects form-of records, malformed/non-lexical lemma strings, and
records without any mapped principal forms. Russian records must have a
recognised aspect, an infinitive-shaped lemma, and at least one mapped inflected
form; aspect-only records are not retained. For German it maps the first-person
indicative past form and participle-2 form; for Russian it maps the aspect and
tagged first-person and past forms. Valid multiword verbs are retained in the
extended list. The extractor emits only the lemma, mapped forms, an empty Meaning
value, and the extended-list classification. It does not bundle or retain the
raw dump.

Example (replace the snapshot and extraction identifier with the values for the
download actually used):

```bash
ruby scripts/generate_verb_table_data.rb \
  --input /path/to/kaikki-wiktextract.jsonl.gz \
  --language en \
  --output data/verb_tables/en.all.json \
  --snapshot enwiktionary-2026-10-01 \
  --wiktextract-version 19f9a30,6f96ddf
```

Run the extractor separately for each language, using the matching edition's dump:

```bash
ruby scripts/generate_verb_table_data.rb --input /path/to/enwiktionary.jsonl.gz --language en --output data/verb_tables/en.all.json --snapshot ACTUAL_DUMP_DATE --wiktextract-version ACTUAL_EXTRACTION_ID
ruby scripts/generate_verb_table_data.rb --input /path/to/dewiktionary.jsonl.gz --language de --output data/verb_tables/de.all.json --snapshot ACTUAL_DUMP_DATE --wiktextract-version ACTUAL_EXTRACTION_ID
ruby scripts/generate_verb_table_data.rb --input /path/to/ruwiktionary.jsonl.gz --language ru --output data/verb_tables/ru.all.json --snapshot ACTUAL_DUMP_DATE --wiktextract-version ACTUAL_EXTRACTION_ID
```

The first-stage output classifies all extracted entries as extended;
the compact subset is a separate, subsequent ranking/selection step. Generated
files must be inspected against the chosen upstream snapshot before being
bundled. No generated language dataset is included by this extraction-tool change.

## Two-stage generation

The complete download, extraction, and classification sequence can be run with
`scripts/build_verb_table_datasets.sh` on macOS or Linux (or from Git Bash on
Windows). Compressed source dumps are cached outside the repository by default
in `~/.cache/slovoklad/verb-dumps/` (or under `XDG_CACHE_HOME` when set).
Subsequent runs reuse a cached dump for the same language and snapshot, so changes
to the extractor or classifier do not require downloading the multi-gigabyte
sources again. Pass `--refresh` to download all three dumps again, or set
`VERB_DUMP_CACHE_DIR` to use another cache location. Intermediate JSON files
remain temporary; only the final language JSON files are written into
`data/verb_tables/`. The default snapshot dates and extraction IDs are recorded
in the script and can be overridden with the corresponding `EN_*`, `DE_*`,
and `RU_*` environment variables when using a newer source snapshot.


Install the offline-only frequency dependency:

```bash
python3 -m pip install -r scripts/verb_data_requirements.txt
```

Run the Ruby extractor once per language against its matching Wiktionary-edition
dump, as shown above. Then classify each intermediate file:

```bash
python3 scripts/classify_verb_table_data.py \
  --input data/verb_tables/en.all.json \
  --language en \
  --output data/verb_tables/en.json \
  --compact-count 250
```

Repeat the classifier command with `de` and `ru`, using their corresponding
`.all.json` files and final language filenames. The frequency package is a build-time tool only;
neither it nor the large Wiktextract source dump is needed by SlovoKlad at
runtime. The compact/extended labels are stored in the final verb JSON.

Run the classifier unit tests after installing the pinned dependency:

```bash
python3 -m unittest discover -s test -p 'verb_table_data_classifier_test.py'
```


## Runtime import behavior

At runtime, SlovoKlad reads only the generated `data/verb_tables/{en,de,ru}.json`
files; it does not download source dumps or contact Kaikki.org. When a language
table is selected, the application merges in missing dataset entries. The merge
is repeatable and preserves existing Meaning values, study selections, custom
list groups, and non-empty user-entered forms. Newly imported verbs always start
with `study: false` and an empty Meaning field. A missing packaged data file is
a no-op, allowing the application to continue while datasets are being prepared.
