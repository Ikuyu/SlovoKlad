# German Hueber gap review

Status: **lexical gap review completed; additions are proposals, not yet imported**.

The official Hueber *Akademie Deutsch — Unregelmäßige Verben (Lernliste nach
Vokalen)* contains the following forms. The comparison target is the current
SlovoKlad `data/verb_tables/initial/de.json` (145 records).

## Ten Hueber entries absent from the current dataset

| Hueber lemma | Präteritum | Hilfsverb | Partizip II | Proposed English meaning | Decision |
|---|---|---|---|---|---|
| angreifen | griff ... an | hat | angegriffen | to attack | add as its own separable-prefix lemma |
| beweisen | bewies | hat | bewiesen | to prove | add |
| entscheiden | entschied | hat | entschieden | to decide | add |
| verbinden | verband | hat | verbunden | to connect; to link | add as its own prefixed lemma |
| stinken | stank | hat | gestunken | to stink | add |
| gebären | gebar | hat | geboren | to give birth | add; mark as less frequent / specific |
| einladen | lud ... ein | hat | eingeladen | to invite | add as its own separable-prefix lemma |
| wiegen | wog | hat | gewogen | to weigh | add |
| sich bewerben | bewarb sich | hat | sich beworben | to apply for a job | add as reflexive lemma |
| anfangen | fing ... an | hat | angefangen | to begin; to start | add as its own separable-prefix lemma |

The Hueber source writes three separable-prefix lemmas in parenthesized form:
`(an)greifen`, `(ein)laden`, and `(an)fangen`; it writes `(ver)binden`
for the prefixed form. In SlovoKlad, store the complete lexical infinitive
(`angreifen`, `einladen`, `anfangen`, `verbinden`) rather than treating
the prefix as optional. Keep the existing base verbs `greifen`, `laden`,
`fangen`, and `binden` as separate records: the prefixed verbs have distinct
meanings and should not be collapsed into their bases.

Likewise, `sich bewerben` is a reflexive lexical entry, not simply the bare
verb `werben`. Store the reflexive infinitive and preserve the reflexive
pronoun in the displayed forms (`bewarb sich`, `sich beworben`) or in a
consistent structured convention if the app already supports one.

## Cross-check and selection rationale

- The ten entries are genuinely absent as complete lemmas in the 145-record
  dataset. Related base lemmas (`greifen`, `binden`, `laden`, `fangen`,
  and `werben`) do not make the prefixed/reflexive lemma redundant.
- Hueber supplies a direct form and auxiliary reference for each of the ten.
- The English meanings above are editorial proposals, not translations supplied
  by Hueber; they need native-level review before publication.
- `gebären` is semantically specific and less central to everyday beginner
  conversation than the others. It is still a valid Hueber-list candidate;
  consider marking it as an extension / lower-priority item if the target
  list is capped at 100–150.
- `to stink` is common enough in everyday contexts but has a narrower,
  evaluative meaning. Keep it if the list aims to cover Hueber's vowel-pattern
  groups rather than only neutral high-frequency verbs.

## Lemma and form conventions to adopt

1. **Separable prefixes:** infinitive is one word (`anfangen`); the
   Präteritum is written with the separated particle (`fing ... an`); the
   participle is one word (`angefangen`).
2. **Non-separable prefix:** `verbinden — verband — verbunden`.
3. **Reflexive lemma:** use `sich bewerben` as the lookup lemma; forms should
   retain `sich` in the appropriate position.
4. **Auxiliary:** Hueber marks `hat` for all ten entries. This supports
   storing an explicit `hilfsverb` field for German. It does not settle the
   representation for every other German verb, where Hueber marks some
   alternatives as `ist / hat`; the data model should allow both rather than
   flattening them to one arbitrary value.

## Remaining German content risks from Hueber

The gap additions do not resolve meaning-sensitive variants already in the
current dataset. Preserve separate senses or notes for at least:

- `erschrecken`: intransitive `erschrak — ist erschrocken` versus
  transitive `erschreckte — hat erschreckt`.
- `hängen`: `hing — hat gehangen` versus `hängte — hat gehängt`.
- `wachsen`: `wuchs — ist gewachsen`; the wax-related verb is a distinct
  regular sense (`wachsen` / `wachsen` needs editorial disambiguation).
- `senden`: `sandte / sendete` and `gesandt / gesendet`.
- `werden`: ordinary `geworden` versus `worden` in passive perfect
  constructions.
- Verbs where auxiliary selection depends on sense or construction, including
  `fahren`, `fliegen`, `frieren`, `ziehen`, and `treten`.

## Recommendation

Add the ten entries to a reviewed German candidate set, but do not modify
`de.json` until the English translations, reflexive display convention, and auxiliary
field representation have been approved and tested. Keep the other 49
non-Hueber records under separate learner-value review; Hueber coverage alone
is not a deletion criterion.

## Source

Hueber, *Akademie Deutsch — Unregelmäßige Verben (Lernliste nach Vokalen)*,
ISBN 978-3-19-121650-4, © 2020:
https://legacy.hueber.de/media/36/Akademie%20Deutsch%20Unregelmaessige%20Verben%20nach%20Vokalen.pdf

Hueber's source provides German forms and auxiliaries, not the English
translations or SlovoKlad-specific lemma policy proposed here.
