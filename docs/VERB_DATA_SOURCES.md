# Verb-table data sources and attribution

This document applies to the preprocessed verb-form data distributed with SlovoKlad.
It is separate from the SlovoKlad application source code and its project license.

## Upstream sources

The verb-form data is derived from Wiktionary and distributed in machine-readable
form by [Kaikki.org](https://kaikki.org/). Kaikki.org extracts Wiktionary content
with [Wiktextract](https://github.com/tatuylonen/wiktextract), a project created
by Tatu Ylonen.

The relevant source collections are the English Wiktionary edition's
machine-readable dictionaries for English, German, and Russian entries:

- [Kaikki.org English edition](https://kaikki.org/dictionary/)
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
