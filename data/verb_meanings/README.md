# Source-backed verb meanings

SlovoKlad can use researched verb meanings before asking any machine-translation
provider. This keeps previously collected work and its provenance available for
every later import.

## Pair files

Store one UTF-8 JSON file per direction in this directory:

`{source-language}-{target-language}-research.json`

Use the same language codes as the verb tables. A reverse direction is a
separate pair file; it must not be inferred automatically from the forward
direction because translations are not always symmetric.

Each file contains:

- `schema_version`: currently `1`
- `source_language` and `target_language`: the pair encoded by the filename
- `dataset` and `dataset_size`: optional context for the source word list
- `sources`: source records with unique `id`, name, URL, and a short note
  describing what the source supports
- `entries`: one record per source-language verb lemma

Each entry contains:

- `infinitive`: the exact source-language lemma
- `meanings`: one or more target-language verb meanings
- `source_ids`: references to records in `sources`
- `evidence`: a concise description of the evidence direction/type
- `notes`: qualifications, sense restrictions, or cross-check details

Every meaning must be supported by its cited source records. Do not add a
candidate merely because a translation service returned it. Distinguish direct
pair evidence from reverse-dictionary evidence and from multi-step
cross-checks in `evidence` and `notes`.

## Runtime behaviour

`SourcedVerbMeaningLookup` loads the matching pair file and resolves known
lemmas first. Those results are returned with their source IDs and are never
sent to Google Translate or MyMemory again. Only lemmas absent from that pair
file are passed to the configured fallback lookup. Existing meanings in a
verb table are skipped before either lookup is called.

The current Russian-to-Dutch file is the first populated pair. Adding another
language combination means adding another file in the same format; no
language-specific runtime branch is needed.
