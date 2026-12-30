<p align="center">
  <img width="512" height="512" alt="Baccarat" src="https://github.com/user-attachments/assets/bf1e295f-c863-46f6-8f52-6eaf912a9a20" />
</p>

# Baccarat-PS-Module

A fun powershell module that allows you to launch a GUI style Baccarat game to play.

---

## 📸 Interface Preview

<img width="1046" height="773" alt="image" src="https://github.com/user-attachments/assets/6e0d3d48-313d-45db-8856-6c7996cffd4e" />

---

## ✨ Features

* 🃏 **Authentic Punto Banco Rules:** Implements full international third-card tableau drawing logic for both Player and Banker.
* 🔊 **Dynamic Audio Engine:** Synthesizes original 16-bit PCM `.wav` tones on-the-fly for chip placement, card dealing, wins, ties, and losses.
* 🪙 **Interactive Betting Rack:** Click or drag-and-drop chips (`$5`, `$25`, `$100`, `$500`) onto Player, Banker, or Tie zones.
* 📊 **Roadmap & Session Tracker:** Live bead-plate tracking (`P`, `B`, `T`) with rolling history of past outcomes and lifetime betting analytics.
* 💾 **Persistent State Engine:** Automatically saves bankroll, mute setting, win/loss stats, and roadmap history to `$env:LOCALAPPDATA\Baccarat\state.json`.

---

## 🚀 Quick Start

### 1. Installation

Install directly from the **PowerShell Gallery**:

```powershell
Install-Module -Name Baccarat -Scope CurrentUser

```

### 2. Launching the Game

Open any PowerShell prompt and run:

```powershell
Start-BaccaratGame

```

### Optional Parameters

```powershell
# Custom starting bankroll and 8 decks
Start-BaccaratGame -StartingBankroll 5000 -Decks 8

# Reset saved state to start fresh
Start-BaccaratGame -ResetSavedState

```

---

## 🎮 How to Play

1. **Place Bets:** Click or drag-and-drop chips from the rack onto **PLAYER** ($1:1$), **BANKER** ($0.95:1$), or **TIE** ($8:1$).
2. **Deal Hand:** Click **DEAL HAND**. Two cards are dealt to Player and Banker.
3. **Draw Rules:** The engine automatically applies standard Baccarat tableau rules:
* Natural 8 or 9 ends the hand immediately.
* Player draws on 0–5, stands on 6–7.
* Banker draws based on Player's third card value.


4. **Resolution:** Wins are settled, roadmap pips updated, stats compiled, and state cached on exit.

---

## 🛠️ Project Structure

```text
Baccarat/
├── Baccarat.psd1       # Module manifest with metadata & exports
├── Baccarat.psm1       # Main game engine, sound synth, and WPF logic
├── LICENSE.txt         # Non-commercial copy & modify license
└── README.md           # Documentation & guides

```

---

## ⚖️ License

Distributed under a **Non-Commercial Modify-and-Share License**:

* Free to copy, run, study, and modify for personal, educational, or hobby purposes.
* Commercial distribution, commercial resale, monetization, or bundling into commercial software is strictly prohibited.

For complete terms, see [LICENSE](https://github.com/austinstiefel/Baccarat-PS-Module/blob/main/LICENSE).
