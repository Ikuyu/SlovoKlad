# Two of a Kind — Game Guide

Two of a Kind is a study-card matching game inspired by **Go Fish**. You play against the computer and try to collect as many matching pairs as possible.

## 1. Starting a game

- You need at least **4 study cards** to start.
- Every study card is represented by two matching copies.
- The cards are shuffled. You and the computer each receive **one card**; the remaining cards form the draw pile.
- Any pair already present in a hand is collected automatically and scores a point.
- The player takes the first turn. Press **Enter** or **Space** to dismiss the start message and begin.

## 2. Your turn

1. Browse your hand and select a card.
2. Press **Enter** or **Space** to ask the computer for the matching card.
3. If the computer has it, the pair is collected, you score **1 point**, and you get another turn.
4. If the computer does not have it, you draw one card. Any pair formed in your hand is collected automatically, and the turn passes to the computer.

## 3. The computer's turn

The computer chooses a card from its hand and asks whether you have its match.

- **If you have the card:** press **Enter** or **Space**. The matching cards are automatically removed from both hands, and the computer scores **1 point**. The computer keeps its turn.
- **If you do not have the card:** press **Tab**. The game checks your hand. If you do have the card, your answer is rejected and a warning is shown. If you do not have it, the computer draws a card and your turn begins.

You do not need to select the matching card in your hand before answering: **Enter** hands it over automatically.

## 4. Pairs and empty hands

- Matching copies are collected automatically whenever a pair is formed in a hand, including after a draw.
- Each collected pair is worth **1 point**.
- If a hand becomes empty while cards remain in the draw pile, the game arranges for that hand to be replenished.
- The game ends when the draw pile and **both hands** are empty. The player with the higher score wins.

## 5. Keyboard controls

| Key | Action |
| --- | --- |
| **Left Arrow / Up Arrow / `k` / `p`** | Select the previous card |
| **Right Arrow / Down Arrow / `j` / `n`** | Select the next card |
| **Ctrl+`p`** | Select the previous card |
| **Ctrl+`n`** | Select the next card |
| **Home / `g`** | Select the first card |
| **End / `G`** | Select the last card |
| **Page Up / Ctrl+`u`** | Scroll up one page |
| **Page Down / Ctrl+`d`** | Scroll down one page |
| **Enter / Return / Space** | Ask for the selected card, or answer the computer |
| **Tab** | Tell the computer you do not have the requested card |
| **=`** | Speak the selected term (or the computer's requested term) |
| **F2** | Edit the selected study card |
| **F3** | Toggle handwritten font style |
| **F4** | Show or hide the context panel |
| **F5** | Pause or resume the study timer |

## 6. Mouse controls

- **Left-click** a card in your hand to select it and immediately ask for its match, or hand it over when answering the computer.
- **Middle-click** inside the card list to tell the computer you do not have the requested card.
- **Scroll** over the card list to move through your hand.

## 7. Score and status indicators

The header shows each player's score and hand size:

- **⧉** — number of pairs collected (score).
- **🂠** — number of cards currently in the hand.
- **(⇄)** — briefly marks a pair collected by asking the opponent.
- **(↓)** — briefly marks a pair collected after drawing from the pile.
