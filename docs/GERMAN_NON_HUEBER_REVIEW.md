# German non-Hueber candidate review

Status: **49-record comparison completed; 12 low-priority entries excluded from the compact German starter list**

The current German starter JSON contains 145 records. The official Hueber
*Akademie Deutsch — Unregelmäßige Verben (Lernliste nach Vokalen)* contains
106 numbered entries; 96 are represented in the current data, while ten
additional Hueber lemmas are listed in
[GERMAN_HUEBER_GAP_REVIEW.md](GERMAN_HUEBER_GAP_REVIEW.md). The 49 records
below are present in SlovoKlad but not as exact lemmas in that Hueber list.

## Meaning-column requirement

For every language dataset, the eventual `meaning` value must be in **English**.
For this German list, the English glosses below are the proposed values, not
Dutch translations. Use concise learner-friendly glosses; include a second
sense only where it materially helps distinguish the verb. This is an editorial
translation layer and is not claimed to come from Hueber. Apply the same rule
when reviewing the English, French, Spanish, Italian, Russian, and Hebrew
datasets. For English verbs, use a short plain-English definition or sense
gloss rather than translating into Dutch.

## All 49 non-Hueber records

| German infinitive | Präteritum | Proposed English meaning | Learner-value assessment |
|---|---|---|---|
| befehlen | befahl | to order; to command | useful extension |
| beißen | biss | to bite | core; everyday |
| bergen | barg | to rescue; to recover | lower priority; formal / specific |
| bersten | barst | to burst; to split open | lower priority; uncommon |
| bewegen | bewog | to move; to persuade | useful extension; distinguish the strong persuade-sense from regular physical movement |
| binden | band | to tie; to bind | core; everyday |
| blasen | blies | to blow | core; everyday |
| empfangen | empfing | to receive; to welcome | useful extension |
| empfinden | empfand | to feel; to sense | useful extension |
| fangen | fing | to catch | core; everyday |
| fliehen | floh | to flee; to escape | useful extension |
| gefallen | gefiel | to please; to appeal to | core; high learner value |
| genießen | genoss | to enjoy | core; everyday |
| gießen | goss | to pour; to water | core; everyday |
| gleiten | glitt | to glide; to slide | lower priority |
| graben | grub | to dig | useful extension |
| greifen | griff | to grasp; to grab | core; everyday |
| klingen | klang | to sound; to ring | core; useful in everyday descriptions |
| kriechen | kroch | to crawl; to creep | lower priority |
| laden | lud | to load; to charge | useful extension; meanings depend on context |
| meiden | mied | to avoid; to shun | useful extension |
| misslingen | misslang | to fail; to go wrong | useful extension |
| pfeifen | pfiff | to whistle | useful extension |
| reiben | rieb | to rub; to grate | useful extension |
| reißen | riss | to tear; to rip | core; everyday |
| reiten | ritt | to ride (a horse) | lower priority; narrower topic |
| ringen | rang | to wrestle; to struggle | lower priority |
| saufen | soff | to drink heavily; to guzzle | lower priority; colloquial / often negative |
| schaffen | schuf | to create; to make | useful extension; note that other senses/forms exist |
| scheiden | schied | to separate; to part | useful extension |
| schießen | schoss | to shoot; to kick (a ball) | core; common, but sense-sensitive |
| schleichen | schlich | to creep; to sneak | useful extension |
| schmeißen | schmiss | to throw; to chuck | lower priority; colloquial |
| schmelzen | schmolz | to melt | useful extension |
| schreiten | schritt | to stride; to proceed | lower priority; formal |
| schwellen | schwoll | to swell; to become swollen | useful extension |
| schwinden | schwand | to dwindle; to disappear | lower priority; formal |
| schwingen | schwang | to swing; to brandish | useful extension |
| schwören | schwor | to swear; to vow | useful extension |
| stechen | stach | to sting; to stab; to prick | useful extension; context-sensitive |
| stecken | stak / steckte | to stick; to be stuck | core; form and transitivity need careful treatment |
| streichen | strich | to paint; to stroke; to cross out | core; multiple common senses |
| verderben | verdarb | to spoil; to ruin | useful extension |
| verschwinden | verschwand | to disappear; to vanish | core; everyday |
| weichen | wich | to yield; to give way | lower priority; formal |
| weisen | wies | to point; to indicate | useful extension; often appears in compounds |
| wenden | wandte / wendete | to turn; to turn around | useful extension; variant forms |
| werben | warb | to advertise; to recruit | useful extension; modern meaning is relevant |
| winden | wand | to wind; to twist | lower priority; narrower usage |

## Recommendation

- **Keep the core/everyday verbs** in the main learner set: beißen, binden,
  blasen, fangen, gefallen, genießen, gießen, greifen, klingen, reißen,
  schießen, stecken, streichen, and verschwinden. Several other entries marked
  useful extension are also valuable and should not be dropped merely because
  Hueber omits them.
- **Keep useful extensions available** where the product supports a broader
  list: befehlen, bewegen, empfangen, empfinden, fliehen, graben, laden,
  meiden, misslingen, pfeifen, reiben, schaffen, scheiden, schleichen,
  schmelzen, schwellen, schwingen, schwören, stechen, verderben, weisen,
  wenden, and werben.
- **Consider moving to an optional/advanced tier** before deleting anything:
  bergen, bersten, gleiten, kriechen, reiten, ringen, saufen, schmeißen,
  schreiten, schwinden, and weichen. This is a pedagogical-priority judgement,
  not a claim that these verbs are incorrect or useless.
- Do not automatically delete any of the 49. The target range is a product
  decision, and the ten Hueber additions would raise the total from 145 to
  155 if all were added. A tiered list is preferable to silently discarding
  valid forms.

## Form and sense checks before publication

The comparison identifies lexical coverage, not proof that every stored form
is optimal. In particular, re-check:
- `bewegen`: `bewog — bewogen` belongs to the sense “to induce/persuade”;
  the ordinary physical “move” sense is commonly regular (`bewegte`).
- `stecken`: `stak` and `steckte` are not freely interchangeable in all
  senses and constructions.
- `schaffen`: strong `schuf — geschaffen` means “to create”; the common
  “manage / accomplish” sense is regular (`schaffte — geschafft`).
- `saufen`: strongly colloquial and usually carries a negative or coarse tone.
- `streichen`, `schießen`, `laden`, `wenden`, and `winden`: meanings and
  usage vary substantially by context; a short English gloss may need more
  than one sense or an editorial note.

The compact German starter dataset now excludes these 12 lower-priority or specialist lemmas: `bergen`, `bersten`, `gleiten`, `kriechen`, `reiten`, `ringen`, `saufen`, `schmeißen`, `schreiten`, `schwinden`, `weichen`, and `winden`. The other 37 non-Hueber records remain because their everyday or useful-extension value is relevant to learner courses. No language template, importer, or generator change was needed. English glosses remain proposals for a later approved data revision.

## Source boundary

Hueber's official list was used only as the comparison baseline:
https://legacy.hueber.de/media/36/Akademie%20Deutsch%20Unregelmaessige%20Verben%20nach%20Vokalen.pdf

The 49 entries and their German forms come from the existing SlovoKlad
`de.json`; the English meanings and learner-priority labels are editorial
proposals prepared for SlovoKlad, not content attributed to Hueber.
