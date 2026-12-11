# Initial learner verb lists

These files are curated starter lists for the language-specific verb tables:

- `en.json`: 109 common English irregular verbs selected for learner courses and textbooks.
- `de.json`: 133 common German strong, mixed, modal, and irregular verbs selected for learner courses and textbooks.

Each entry has a stable `dataset_id`, source references, language-specific principal forms, and a Dutch meaning. The lists are deliberately compact learner references, not exhaustive dictionaries.

## Sources and reuse

- English: based on EnglishCue's published 146-item irregular-verbs list. The source is licensed CC BY 4.0; the source manifest in `en.json` contains the required attribution and link.
- German: the forms were independently curated and checked against the German learner references listed in `de.json`. Their redistribution licenses have not been established, so they are recorded as verification references, not as permission to reproduce their tables. Dutch meanings were added independently for SlovoKlad.

Review linguistic edge cases and source permissions before a public release. In particular, some German verbs have alternative or meaning-dependent strong and weak forms.

## Next language candidates (research, not imported datasets)

The following sources have been checked for availability and stated licensing. They are candidates for a compact learner selection, not approval to copy every record without filtering and validation.

- French: [Conjugaison.app open data](https://conjugaison.app/donnees) publishes 7,567 conjugated verbs under CC0, with downloadable JSON split by initial letter. This is the preferred source for French forms. Its conjugation paradigms still need to be mapped to SlovoKlad's French table structure; Dutch meanings must be added and checked separately.
- French, Spanish, Italian (cross-check): [wordhoard](https://github.com/natema/wordhoard) publishes a multilingual dataset under CC BY-SA 4.0. Its frequency ranking can help select common verbs, and its Wiktionary-derived forms can be used as a secondary check. Its dataset notice and ShareAlike attribution must accompany any adapted dataset. The project explicitly warns that Romance conjugation coverage is incomplete and that Italian forms may include stress-marked or regional/archaic variants; do not import those forms blindly.
- Spanish: [ian-hamlin/verb-data](https://github.com/ian-hamlin/verb-data) provides JSON conjugations derived from Wiktionary under CC BY-SA 3.0. It is a useful independent comparison source, but the selected forms and its alternative-form edge cases still need review.
- Italian: [LeFFI](https://github.com/matteo-pellegrini/LeFFI) provides inflected forms for 2,743 Italian lexemes and is licensed CC BY-SA 4.0. It is a research lexicon in IPA/Paralex format rather than a ready-made learner table, so conversion and orthographic validation are required. The ian-hamlin Italian data is a possible secondary check.

### Import gate for these languages

Do not create `fr.json`, `es.json`, or `it.json` until each proposed starter list has:
1. a documented, compatible source and complete attribution/licence notice;
2. a curated common-verb selection rather than a bulk dictionary dump;
3. checked standard contemporary forms in the language's own grammatical structure;
4. independently checked Dutch meanings; and
5. unique stable dataset IDs and a successful JSON/schema validation.

No French, Spanish, or Italian dataset is included yet. This note records source research only; it does not claim that those datasets have been collected or validated.
