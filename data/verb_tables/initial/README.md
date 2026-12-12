# Initial learner verb lists

These files are curated starter lists for the language-specific verb tables:

- `en.json`: 109 common English irregular verbs selected for learner courses and textbooks.
- `de.json`: 133 common German strong, mixed, modal, and irregular verbs selected for learner courses and textbooks.
- `fr.json`: 100 common French verbs selected for learner courses and textbooks.
- `es.json`: 109 common Spanish verbs selected for learner courses and textbooks.
- `it.json`: 100 common Italian verbs selected for learner courses and textbooks.
- `ru.json`: 110 common Russian verbs selected for learner courses and textbooks.
- `he.json`: 85 common Modern Hebrew verbs selected for learner courses and ulpan study.

Each entry has a stable `dataset_id`, source references, a meaning in the language declared by the dataset's `meaning_language` field, and language-specific principal forms. English and German datasets currently provide Dutch meanings; French, Spanish, Italian, Russian, and Hebrew datasets provide English meanings. The lists are deliberately compact learner references, not exhaustive dictionaries.

## Sources and reuse

- English: based on EnglishCue's published irregular-verb list and verb-forms dataset. The forms dataset is licensed CC BY 4.0; the source manifest in `en.json` contains attribution and link.
- German: forms were independently curated and checked against the German learner references listed in `de.json`. Their redistribution licenses have not been established, so they are recorded as verification references, not as permission to reproduce their tables.
- French: Conjugaison.app open data (dataset version 2026-08-05, CC0-1.0) is the selected primary reference for French forms. The compact list is curated independently; a full automated field-by-field comparison against all downloadable source records remains a follow-up. The 100-verb selection is guided by the [Éduscol/DSDEN 06 frequency list](https://www.pedagogie.ac-nice.fr/dsden06/mdll/wp-content/uploads/sites/11/2021/12/Le-verbe-avec-ses-marques-de-temps-et-ses-marques-de-personne.pdf), supplemented with high-value course models such as *acheter*, *manger*, *choisir*, and *vendre*. English meanings were added editorially.
- Spanish: the conjugation reference is the Wordkers open Spanish conjugator dataset, based on the Molino de Ideas conjugator database and published under CC BY 4.0. Attribution is included in `es.json`. The 109-verb selection is guided by [Verbavia's frequency-ranked list](https://verbavia.com/blog/most-common-spanish-verbs/), while also retaining practical course verbs for everyday topics. English meanings were added editorially. A full automated field-by-field comparison against the downloadable Wordkers CSV has not yet been run; review the forms and regional/variant edge cases before release.
- Russian: the 110-verb selection prioritises common A1-B2 course vocabulary and is checked against the frequency-ranked [Core Russian Verbs for learners](https://github.com/StorkST/CoreRussianVerbs) and [MasterRussian Top 500](https://masterrussian.com/vocabulary/common_verbs.htm) references. These are selection and aspect-pair references only; the dataset's English meanings and displayed conjugation forms were curated separately. The StorkST project notes that its frequency ranks derive from the Frequency Dictionary of Contemporary Russian Core Vocabulary for Learners (Sharoff, Umanskaya & Wilson, 2013). Its source data is not treated as a licensed bulk-import source. Russian aspect is explicit: imperfective verbs use the first-person singular present, perfective verbs the first-person singular future, and past tense includes masculine, feminine, neuter, and plural forms. The imperfective verb *быть* has no ordinary present personal form in modern Russian, so its present field is omitted. No full automated field-by-field source comparison has been run; review irregular forms and aspect pairs before release. English meanings were added editorially.
- Hebrew: the 85-verb list prioritises everyday Modern Hebrew verbs for A1-B2 learners. Vocabulary selection is cross-checked against [OpenHebrew's modern-text frequency list](https://openhebrew.net/en/learn/frequency?pos=verb), [Zosha's 100 common Hebrew verbs](https://quiz.zosha.net/hebrew/verbs), and [Shoresh's ulpan verb tables](https://shoresh-on.com/en/hebrew-verbs). Zosha and Shoresh are also conjugation verification references; English meanings were added editorially. Forms are stored without niqqud: present third-person masculine/feminine singular, past third-person masculine/feminine singular, and future first-person singular. The verb להיות has no ordinary present-tense form in Modern Hebrew, so its present fields are omitted. No full automated field-by-field comparison has been run; review irregular forms and spelling variants before release.\n- Italian: the 100-verb selection is guided by [Verbavia's frequency-ranked Italian list](https://verbavia.com/blog/most-common-italian-verbs/), with a small number of high-value course verbs added and less useful items omitted. Italian forms were independently curated and spot-checked against the Wiktionary-derived Italian conjugations in [ian-hamlin/verb-data](https://github.com/ian-hamlin/verb-data) and the [wordhoard Italian dataset](https://github.com/natema/wordhoard). The latter warns that some Romance forms carry stress-marked spellings or regional/archaic variants; those are not copied as display forms. No full automated field-by-field comparison has been run. English meanings were added editorially.

Review linguistic edge cases and source permissions before a public release. French variants such as *j'essaie / j'essaye* and *je paie / je paye* are represented with one common standard form in the starter list. The Spanish list uses standard contemporary forms; the shared preterite form `fui` is correctly used by both *ser* and *ir*. In Italian, reflexive entries such as *svegliarsi*, *alzarsi*, and *lavarsi* include the first-person reflexive pronoun in the present field. Past participles are stored in masculine singular citation form; verbs taking *essere* agree with the subject in gender and number in compound tenses.

## Next language candidates (research, not imported datasets)

There are currently no further language datasets in this starter-list sequence. Additional languages should be added only after the same source, licensing, learner-selection, and form-verification checks.


## Verified target-language meanings

Target-language meanings can be generated with
`scripts/generate_verb_meanings_from_cygnet.py`. The default target is Dutch:

```bash
python3 scripts/generate_verb_meanings_from_cygnet.py --target-language nl
python3 scripts/generate_verb_meanings_from_cygnet.py --target-language nl --write
```

The first command reports coverage without changing files. The second writes
verified meanings into each starter dataset, preserves any existing meaning in
its original locale, and records the upstream source metadata and per-verb
provenance. The generator only accepts shared verb synsets with `VERB` on both
sides and a rank-0 target lemma. It rejects Wiktionary/Kaikki provenance. Equally supported target lemmas are
stored as semicolon-separated alternatives; missing matches stay blank.

Generation downloads Cygnet's pinned SQLite and provenance snapshots once
(about 480 MB compressed, about 1.5 GB unpacked) into
`~/.cache/slovoklad/cygnet`. The app uses only the generated JSON afterwards,
so importing and using the verb tables is offline. Upstream wordnet licences
and citations are retained in each dataset's `sources` manifest.
