# Game & UI Guide: Verb Table Drill

**Verb Table Drill** is an active-recall exercise for practising conjugations in the selected verb table. Unlike the regular [Drill mode](DRILL.md), it displays the verb table itself and hides the answer cells until you reveal them.

## 1. Start an Exercise

1. Open a verb table.
2. Mark the verbs you want to practise with the **Study** checkbox.
3. Press **Alt+1** while the verb table is focused.

Only rows marked **Study** are included. Selecting a row or moving the cursor to it does not add it to the exercise. If no rows are marked, the exercise will not start.

## 2. How It Works

* The exercise displays the selected verbs in the table's normal column order.
* The infinitive or meaning is used as the prompt, according to the configured study strategy.
* The prompt cell remains visible. Other populated conjugation and meaning cells are hidden until revealed.
* The active cell cursor indicates the next answer cell to reveal. Empty cells are skipped.
* Revealed answers are cleared when you move to another verb, so each row is practised actively.
* The table's source data is not changed by revealing answers.

## 3. Keyboard Controls

| Key | Action |
|---|---|
| **Enter / Space** | Reveal the active answer cell. Press again to move to the next answer cell; after the last answer, continue to another verb. |
| **Left / Right** | Move between available answer cells; crossing an edge moves to the previous or next eligible verb. |
| **Up / Down** or **J / K** | Move to the previous or next verb. |
| **Home / End** or **G / Shift+G** | Jump to the first or last verb. |
| **Page Up / Page Down** | Move by a visible page of verbs. |
| **Tab** | Exclude the current verb from the exercise and clear its **Study** checkbox. The verb itself is not deleted. |
| **F2** | Open the current verb for editing. |
| **F5** | Pause or resume the exercise. |
| **=** | Speak the current verb. |

The table scrolls automatically to keep the active verb visible.

## 4. Completion

The completion screen appears when all included verbs have been excluded or no verbs remain in the exercise.
