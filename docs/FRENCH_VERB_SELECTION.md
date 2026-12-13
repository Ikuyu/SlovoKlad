# French learner verb selection

Status: **100-entry starter dataset added on 2026-12-11**.

## Scope

`data/verb_tables/initial/fr.json` contains 100 common contemporary French verbs for mainstream language courses and textbooks. It is a compact learner list, not an exhaustive dictionary.

Selection follows the project's agreed policy:

- prioritize common verbs taught in beginner and intermediate courses (roughly A1–B2);
- include essential auxiliaries, modal-like verbs, common irregular verbs, and regular model verbs;
- prefer the common contemporary form when a verb has accepted variants;
- exclude rare, archaic, literary, and strongly regional verbs;
- store English meanings in the `meaning` field for this non-English dataset.

The selection is based on the ranked Éduscol/DSDEN 06 list of 150 frequent French verbs, with a small number of course-model additions to ensure coverage of useful regular patterns (for example *acheter*, *manger*, *choisir*, and *vendre*). The impersonal-only verb *falloir* is not included because the current French template asks for a first-person singular present form.

## Stored forms

The French template already defines two principal forms:

- `present_first_person_singular` — Présent (je)
- `past_participle` — Participe passé

The infinitive is stored separately. These forms are suitable for the current table and do not attempt to encode every tense or person.

For verbs that elide the subject pronoun, the field stores the verb form alone (for example `ai`, not `j'ai`). The display layer supplies the French label. The dataset uses a single common spelling for variable forms: `essaie` for *essayer* and `paie` for *payer*. These verbs also have accepted variants (*essaye*, *paye*); the shortlist does not imply that the alternatives are incorrect.

## Sources and licensing

1. [Conjugaison.app open data](https://conjugaison.app/donnees), dataset version 2026-08-05. The source publishes 7,567 conjugated French verbs as JSON under CC0-1.0. It is the selected primary reference for contemporary conjugation forms; no complete source list is copied into SlovoKlad. A full automated field-by-field comparison against the downloadable source records has not yet been run.
2. [Nathalie Leblanc, *Le verbe avec ses marques de temps et ses marques de personne*](https://www.pedagogie.ac-nice.fr/dsden06/mdll/wp-content/uploads/sites/11/2021/12/Le-verbe-avec-ses-marques-de-temps-et-ses-marques-de-personne.pdf), DSDEN 06, September 2021, p. 50. Its ranked list of 150 frequent French verbs is used as a lexical-selection reference, not as a source of conjugation forms.

The source IDs and URLs are recorded in every record's `source_ids` and in the dataset-level `sources` manifest.

## Validation

- 100 unique infinitives and 100 unique dataset IDs.
- Every record contains both French template form keys and a non-empty English meaning.
- All entries use the supported `fr` language code and the existing French template.
- The dataset is intentionally not exhaustive; future additions should follow the same learner-frequency criteria.

Application-level import and Ruby tests have not yet been run in this environment.
