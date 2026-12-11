# English and German starter-list review

This document records the content-validation work for the learner-oriented
English and German starter lists. It is a research/review artifact only:
staged JSON, language templates, importer, and generator remain unchanged.

## Agreed scope

- English: approximately 100 learner-relevant irregular verbs, based primarily
  on Pearson InSync and supplemented by common learner material.
- German: approximately 100–150 verbs, based on Hueber Akademie Deutsch, with
  important modal and mixed verbs included.
- Fill the `meaning` column with concise **English meanings for every language**.
  For English verbs, use a short English definition or sense gloss. Meanings are
  editorial learner aids, not Dutch translations. Merge duplicates, check
  variants and exceptions, and retain source attribution.
- Do not copy complete publisher tables as datasets. The sources are references
  for selection and verification, not blanket reuse permissions.

## English: source and selection status

The Pearson InSync reference is an official three-form list (base form, past,
past participle). It includes useful learner vocabulary and special cases such
as *be*, *get*, *go*, *hang*, and *read*. The source itself records forms such as
*be — was/were — been/gone* and *go — went — gone/been*; the dataset should
represent the common core form and place usage-dependent alternatives in notes,
rather than silently collapsing meanings.

The working document's initial 25-entry sample remains the approved starting
candidate set:

| Infinitive | Past Simple | Past Participle | English meaning |
|---|---|---|---|
| be | was / were | been | to exist; to be |
| become | became | become | to become |
| begin | began | begun | to start |
| break | broke | broken | to break |
| bring | brought | brought | to bring |
| build | built | built | to construct |
| buy | bought | bought | to purchase |
| catch | caught | caught | to catch |
| choose | chose | chosen | to select |
| come | came | come | to come |
| do | did | done | to do; to perform |
| drink | drank | drunk | to drink |
| drive | drove | driven | to drive |
| eat | ate | eaten | to eat |
| find | found | found | to find |
| get | got | got | to get; to receive |
| give | gave | given | to give |
| go | went | gone | to go |
| have | had | had | to have |
| know | knew | known | to know |
| make | made | made | to make; to create |
| see | saw | seen | to see |
| take | took | taken | to take |
| think | thought | thought | to think |
| write | wrote | written | to write |

A 100-item candidate shortlist has now been drafted in
[`docs/ENGLISH_VERB_CANDIDATES.md`](ENGLISH_VERB_CANDIDATES.md). It retains the
25-verb starter sample, covers the union of the British Council beginner list
and Pearson InSync reference (excluding modal-only *can/must* and the phrasal
verb *set off*), and adds eleven useful entries from the existing pool. This is
still a review proposal, not an approved replacement dataset. Six entries in
the shortlist (*burn, dream, learn, light, oversleep,* and *smell*) do not yet
have records in the staged JSON; the proposal records Pearson's forms and
proposed English meanings for editorial review. The shortlist also flags
variant-sensitive entries such as *get/gotten*, *hang/hanged*, *lie*, *read*,
*shine*, *show*, and *bear*. The current 146-item JSON remains unchanged.

## German: Hueber list checked

The official Hueber *Akademie Deutsch — Unregelmäßige Verben (Lernliste nach
Vokalen)* contains numbered entries 1–106, organized by vowel-change pattern.
It provides infinitive, Präteritum, auxiliary, and Partizip II. It also includes
mixed verbs and special forms, not only strong verbs.

A comparison was made against the current `de.json` (145 entries), using
normalized infinitives for straightforward spelling/reflexive-prefix matching:

- 96 of the 106 Hueber entries have a corresponding entry in the current data.
- 10 source forms are not currently represented as exact normalized entries:
  `angreifen`, `beweisen`, `entscheiden`, `verbinden`, `stinken`,
  `gebären`, `einladen`, `wiegen`, `bewerben`, `anfangen`.
- 49 current entries do not occur as entries in this Hueber learner list. They
  may still be useful additions, especially common verbs and modal/mixed verbs,
  but each needs a learner-value rationale and form verification.

The comparison is a lexical cross-check, not an automatic instruction to add
all ten or remove the 49. A separate review now documents all ten absent
lemmas, their Hueber forms and auxiliaries, proposed English meanings, and a
recommended complete-lemma convention:
[`docs/GERMAN_HUEBER_GAP_REVIEW.md`](GERMAN_HUEBER_GAP_REVIEW.md).
The recommended mapping keeps `angreifen`, `verbinden`, `einladen`, and
`anfangen` distinct from their base verbs, and stores `sich bewerben` as a
reflexive lemma. The English glosses remain editorial proposals. Hueber also
records meaning-sensitive alternants:

- `erschrecken`: intransitive `erschrak — ist erschrocken`; transitive
  `erschreckte — hat erschreckt`.
- `hängen`: `hing — hat gehangen` versus `hängte — hat gehängt`.
- `wachsen`: `wuchs — ist gewachsen`; a separate regular verb sense has
  `wachste — hat gewachst`.
- `senden`: `sandte — hat gesandt` and `sendete — hat gesendet`.
- `werden`: Hueber lists `geworden` and the auxiliary construction form
  `worden` separately.
- Several verbs permit `ist / hat`; the data should not force one auxiliary
  where the source marks both.

The Hueber learner list explicitly covers 106 numbered entries, including
modal verbs `sollen, wollen, können, dürfen, müssen, mögen` and mixed verbs
`brennen, denken, kennen, nennen, rennen, senden, bringen`. This directly
supports keeping those categories in the learner-oriented selection.

## German schema decision still required

The working data proposal includes `hilfsverb`, but the current SlovoKlad
German template and staged records do not. Hueber's list demonstrates that
this is meaningful data, including `ist / hat` alternatives. Before changing
the dataset, agree whether the field will store `haben`, `sein`, or both
(e.g. an array or a display string), then test its rendering and import. Do not
silently omit the auxiliary in the final German learner table.

## Current repository inventory

- `data/verb_tables/initial/en.json`: 146 entries; its source manifest includes
  EnglishCue, including a CC BY 4.0 verb-forms dataset.
- `data/verb_tables/initial/de.json`: 145 entries; current manifest records
  Deutsch mit Anna and D-Seite as form-verification references, with no
  redistribution rights established for those reference tables.
- Current templates expose two principal past-form fields for both languages;
  German auxiliary is not yet represented.

## Next steps

1. Review and approve the 100-item English shortlist and its six proposed
   additions; review English meanings and variant notes before changing JSON.
2. Review the ten proposed German Hueber additions and English meanings in
   `docs/GERMAN_HUEBER_GAP_REVIEW.md`; the 49 non-Hueber candidates and their
   proposed English meanings / learner tiers are documented in
   `docs/GERMAN_NON_HUEBER_REVIEW.md`. Do not bulk-remove them.
3. Review and standardize the English meanings across every language dataset;
   verify sense-dependent forms and document variant / usage notes.
4. Decide and test the German auxiliary field representation.
5. Only after content approval, update staged JSON and then consider template,
   importer, or generator changes.

## References

- Pearson, *InSync Level 1 — Irregular verbs*:
  https://www.pearson.com/content/dam/one-dot-com/one-dot-com/english/SampleMaterials/Secondary/InSync/level-1-irregular-verbs.pdf
- British Council, *Irregular verbs*:
  https://learnenglish.britishcouncil.org/free-resources/grammar/english-grammar-reference/irregular-verbs
- Hueber, *Akademie Deutsch — Unregelmäßige Verben (Lernliste nach Vokalen)*,
  ISBN 978-3-19-121650-4, © 2020:
  https://legacy.hueber.de/media/36/Akademie%20Deutsch%20Unregelmaessige%20Verben%20nach%20Vokalen.pdf

Publisher materials are cited for selection and checking. Their publication
does not by itself grant permission to reproduce their tables.


## English meaning-field requirement

The product requirement is now explicit: the eventual `meaning` field must
contain English meanings across all language datasets, not Dutch translations.
For German, the new non-Hueber review supplies English gloss proposals for all
49 unmatched records and groups them by learner priority. These are editorial
proposals and have not been written into `de.json`. The English dataset should
use concise English definitions/sense glosses rather than Dutch equivalents.
