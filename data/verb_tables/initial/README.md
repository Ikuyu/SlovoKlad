# Initial learner verb lists

These files are curated starter lists for the language-specific verb tables:

- `en.json`: 109 common English irregular verbs selected for learner courses and textbooks.
- `de.json`: 133 common German strong, mixed, modal, and irregular verbs selected for learner courses and textbooks.
- `fr.json`: 100 common French verbs selected for learner courses and textbooks.
- `es.json`: 109 common Spanish verbs selected for learner courses and textbooks.

Each entry has a stable `dataset_id`, source references, English meanings, and language-specific principal forms. The existing English and German meaning values are retained from earlier dataset versions and still need a separate language-consistency pass. The lists are deliberately compact learner references, not exhaustive dictionaries.

## Sources and reuse

- English: based on EnglishCue's published irregular-verb list and verb-forms dataset. The forms dataset is licensed CC BY 4.0; the source manifest in `en.json` contains attribution and link.
- German: forms were independently curated and checked against the German learner references listed in `de.json`. Their redistribution licenses have not been established, so they are recorded as verification references, not as permission to reproduce their tables.
- French: Conjugaison.app open data (dataset version 2026-08-05, CC0-1.0) is the selected primary reference for French forms. The compact list is curated independently; a full automated field-by-field comparison against all downloadable source records remains a follow-up. The 100-verb selection is guided by the [Éduscol/DSDEN 06 frequency list](https://www.pedagogie.ac-nice.fr/dsden06/mdll/wp-content/uploads/sites/11/2021/12/Le-verbe-avec-ses-marques-de-temps-et-ses-marques-de-personne.pdf), supplemented with high-value course models such as *acheter*, *manger*, *choisir*, and *vendre*. English meanings were added editorially.
- Spanish: the conjugation reference is the Wordkers open Spanish conjugator dataset, based on the Molino de Ideas conjugator database and published under CC BY 4.0. Attribution is included in `es.json`. The 109-verb selection is guided by [Verbavia's frequency-ranked list](https://verbavia.com/blog/most-common-spanish-verbs/), while also retaining practical course verbs for everyday topics. English meanings were added editorially. A full automated field-by-field comparison against the downloadable Wordkers CSV has not yet been run; review the forms and regional/variant edge cases before release.

Review linguistic edge cases and source permissions before a public release. French variants such as *j'essaie / j'essaye* and *je paie / je paye* are represented with one common standard form in the starter list. The Spanish list uses standard contemporary forms; the shared preterite form `fui` is correctly used by both *ser* and *ir*. Reflexive entries such as *sentarse*, *levantarse*, and *acostarse* include the first-person reflexive pronoun in the present and preterite fields.

## Next language candidates (research, not imported datasets)

- Italian: [LeFFI](https://github.com/matteo-pellegrini/LeFFI) provides inflected forms for 2,743 Italian lexemes and is licensed CC BY-SA 4.0. It is a research lexicon in IPA/Paralex format rather than a ready-made learner table, so conversion and orthographic validation are required. The ian-hamlin Italian data is a possible secondary check.
- [wordhoard](https://github.com/natema/wordhoard) publishes a multilingual dataset under CC BY-SA 4.0. Its frequency ranking can help select common verbs, and its Wiktionary-derived forms can be used as a secondary check. Its dataset notice and ShareAlike attribution must accompany any adapted dataset. The project warns that Romance conjugation coverage is incomplete; do not import those forms blindly.

### Import gate for remaining languages

Do not create `it.json` until the proposed starter list has:
1. a documented, compatible source and complete attribution/licence notice;
2. a curated common-verb selection rather than a bulk dictionary dump;
3. checked standard contemporary forms in the language's own grammatical structure;
4. independently checked English meanings; and
5. unique stable dataset IDs and a successful JSON/schema validation.

French and Spanish are now included. Italian remains a research candidate only.
