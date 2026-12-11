# English and German starter-list review

This review records the next content-validation pass for the learner-oriented
English and German verb tables. It does not change either staged JSON dataset,
the language templates, the importer, or the generator.

## Current repository state

- `data/verb_tables/initial/en.json`: 146 entries. Its current source manifest
  identifies EnglishCue, including a CC BY 4.0 verb-forms dataset.
- `data/verb_tables/initial/de.json`: 145 entries. Its current manifest records
  Deutsch mit Anna and D-Seite as form-verification references; redistribution
  rights for those reference tables have not been established.
- The current English and German templates expose only their two principal
  past-form fields. German auxiliary verbs (`haben` / `sein`) are not currently
  represented in the template or the staged German records.

The proposed pilot sizes in the working plan were approximately 100 English
verbs and 100–150 German verbs. German is already within that range; English
currently exceeds the proposed target and needs a learner-focused review rather
than another bulk expansion.

## English: selection and form checks

Use these as the primary learner-oriented comparison references:

1. [Pearson InSync Level 1 — Irregular verbs](https://www.pearson.com/content/dam/one-dot-com/one-dot-com/english/SampleMaterials/Secondary/InSync/level-1-irregular-verbs.pdf)
   publishes base form, past, and past participle. Its table includes useful
   variants and special cases (for example `be`, `go`, `get`, and `hang`).
2. [British Council LearnEnglish — Irregular verbs](https://learnenglish.britishcouncil.org/free-resources/grammar/english-grammar-reference/irregular-verbs)
   is explicitly marked beginner level and presents a compact set of frequent
   verbs with all three principal forms.

The next English pass should use the British Council list as a core beginner
coverage check, compare it with Pearson, then select roughly 100 useful entries.
Retain relevant regional variants, but label them clearly and avoid treating
every rare or specialist irregular verb as equally important. The existing
EnglishCue CC BY 4.0 data may remain a supplementary source, with its required
attribution preserved; it should not silently replace the intended Pearson /
British Council selection rationale.

## German: selection, principal forms, and auxiliary verbs

[Hueber Akademie Deutsch — Unregelmäßige Verben (Lernliste nach Vokalen)](https://legacy.hueber.de/media/36/Akademie%20Deutsch%20Unregelmaessige%20Verben%20nach%20Vokalen.pdf)
is a strong learner reference. Its three-page list groups verbs by vowel pattern
and includes infinitive, Präteritum, auxiliary, and Partizip II. It also includes
mixed verbs, special forms, and modal verbs, not only strong verbs.

The German review should:

- check the existing 145 entries against Hueber's learner list;
- retain common modal and mixed verbs where they add clear learner value;
- add common verbs not covered by Hueber only when there is a clear learner
  rationale and their forms can be independently checked;
- review meaning-dependent alternatives separately (for example
  `erschrecken`, `hängen`, and `wachsen`); and
- record whether the perfect auxiliary is `haben`, `sein`, or genuinely
  context-dependent.

**Schema gap to resolve after content approval:** the working data proposal
includes a German auxiliary field, but the current German template and dataset
do not. Do not add auxiliary values to the staged records until the display /
import representation is agreed and tested. This review therefore does not
change the current schema.

## Order of work

1. Review the English 146 entries against Pearson and the British Council,
   aiming for a compact selection of about 100.
2. Review the German 145 entries against Hueber, keeping the selection within
   the intended 100–150 range and recording auxiliary information in the review
   notes.
3. Independently check Dutch meanings and document variant / usage notes.
4. Approve the content and the auxiliary-field representation.
5. Only then update staged JSON, templates, importer tests, or generator code.

The publisher references are for selection and verification. Their presence
does not grant permission to reproduce their complete tables. Preserve the
existing source manifests and confirm reuse terms before copying or adapting
source material.
