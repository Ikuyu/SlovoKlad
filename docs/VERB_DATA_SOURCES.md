# Verb-table data sources and attribution

This document applies to the preprocessed verb-form data distributed with SlovoKlad.
It is separate from the SlovoKlad application source code and its project license.

## Upstream sources

The verb-form data is derived from Wiktionary and distributed in machine-readable
form by [Kaikki.org](https://kaikki.org/). Kaikki.org extracts Wiktionary content
with [Wiktextract](https://github.com/tatuylonen/wiktextract), a project created
by Tatu Ylonen.

Use the **English Wiktionary edition** as the common source for all three
target languages. Its dump contains entries in hundreds of languages; the
`lang_code` field distinguishes English (`en`), German (`de`), and Russian
(`ru`) entries. This avoids downloading the separate German- and
Russian-language Wiktionary editions, whose glosses are in those languages and
whose extraction is described by Kaikki.org as work in progress.

At the time this source was checked (2026-12-11), the English-edition raw dump
was based on the 2026-10-01 Wiktionary snapshot and its compressed JSONL file
was approximately 2.9 GB. This is a one-time preprocessing input, not an
application dependency. The generated SlovoKlad JSON files should contain only
the selected verb records and therefore be much smaller.

- [Kaikki.org English-edition dictionaries](https://kaikki.org/dictionary/)
- [Kaikki.org raw Wiktextract downloads](https://kaikki.org/dictionary/rawdata.html)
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

## Frequency-based compact selection

A candidate for ranking common lemmas is
[wordfreq](https://github.com/rspeer/wordfreq), which provides frequency estimates
for English, German, and Russian. Its project documentation states that the package
code is Apache-2.0 licensed and its bundled frequency data is redistributable under
CC BY-SA 4.0. The frequency data combines several sources, including Google Books,
Leeds Internet Corpus, Wikipedia, ParaCrawl, OpenSubtitles, and SUBTLEX lists.

If this source is adopted, the generated-data attribution must also credit Robyn Speer
and preserve the upstream data-source notices, including SUBTLEX authors and the
OpenSubtitles attribution. The package's code and data licences must be treated
separately. See the [wordfreq project notice](https://github.com/rspeer/wordfreq/blob/master/NOTICE.md)
and [PyPI licence/source notes](https://pypi.org/project/wordfreq/).

Frequency scores are only a ranking signal, not a measure of teaching value. The
generation process must rank lemmas (not arbitrary inflected surface forms), record
the exact wordfreq version and selection threshold, and verify that the compact set
is always a subset of the extended set. This source remains a candidate until the
lemma matching and licence notices have been validated against the actual data.

## Reproducible extraction

The first-stage extractor is
`scripts/generate_verb_table_data.rb`. It reads Wiktextract JSONL or compressed
JSONL one record at a time, selects verb lemmas for one target language, and maps
the available principal-form tags to SlovoKlad's existing field keys. It emits
only the lemma, mapped forms, an empty Meaning value, and the extended-list
classification. It does not bundle or retain the raw dump.

Example (replace the snapshot and extraction identifier with the values for the
download actually used):

```bash
ruby scripts/generate_verb_table_data.rb \
  --input /path/to/kaikki-wiktextract.jsonl.gz \
  --language en \
  --output data/verb_tables/en.json \
  --snapshot enwiktionary-2026-10-01 \
  --wiktextract-version 19f9a30,6f96ddf
```

Run the same command with `--language de` and `--language ru` for the other
tables, using the same English-edition input dump. The first-stage output classifies all extracted entries as extended;
the compact subset is a separate, subsequent ranking/selection step. Generated
files must be inspected against the chosen upstream snapshot before being
bundled. No generated language dataset is included by this extraction-tool change.
