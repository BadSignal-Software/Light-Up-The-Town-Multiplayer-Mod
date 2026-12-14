# Light Up The Town - Multiplayer Mod (Lutt-Net) 💡🌐

[![Status](https://img.shields.io/badge/Status-Beta%20Development-yellow)](#)
[![Version](https://img.shields.io/badge/Version-v1.0.0-blue)](#)
[![Engine](https://img.shields.io/badge/Engine-Unreal%20Engine%204%2F5-informational)](#)
[![Build Stability](https://img.shields.io/badge/Current%20Build-Playable%20%28Beta%29-green)](#)

A multiplayer modification for **Light Up The Town**, created by **ShadowCanvas815** and **Ctr1_sOftw4re**.

## Time Until Full Release

<img src="https://i.countdownmail.com/97roa2.gif" style="width:100%!important;max-width:482px!important;" border="0" alt="countdownmail.com"/>

> ⚠️ **BUILD NOTE:** Even though this is our most stable and playable version yet, **you may still experience occasional crashes** from time to time. Right now, our main focus is rolling out all of our planned multiplayer features—once those are in place, we will do a dedicated stability and crash-fix pass near the end of development!

---

## 📌 Project Overview

**Lutt-Net** brings seamless multiplayer functionality to *Light Up The Town*, allowing you and your friends to decorate and light up the town together.

- **Current focus:** Expanding multiplayer sync to cover custom outfits, host save states, cutscenes, NPC dialogue, shop purchases, and improved held-light physics.
- **What's currently working:** Coin collection/spending sync, core multiplayer movement/animations, main light sync, and basic decoration sync.
- **Mod Manager:** ‼️ This mod comes with a mod manager, which is a required dependency. ‼️

Found a bug or have an idea? Please [open an issue](../../issues) on this repository to help us improve the mod!

---

## 🛠️ Development Team

| Name | Role |
| :--- | :--- |
| **ShadowCanvas** (`ShadowCanvas815`) | Main Developer & Networking / Multiplayer Developer |
| **CtrlSoftware** (`Ctr1_sOftw4re`) | Assistant Developer, Texture & Animation Developer, QA Tester |

---

## ⚡ Current Status & Features

- **Current version:** `v1.0.0`
- **Development phase:** Beta Development
- **Build stability:** Most stable build yet (occasional crashes may still occur while new features are added)
- **Core architecture:** UE4SS injection + Python bridge (`bridge.py`)

---

## 📥 Installation Guide

### Step 1: Download & Prerequisites

1. Make sure **Python 3.x** is installed ([download Python](https://www.python.org/downloads/)).
2. Download the latest `MultiplayerModTest.zip` from the [Releases page](../../releases).

### Step 2: Extract Mod Files

Go to your game's installation directory, typically:

```text
C:\SteamLibrary\steamapps\common\Light Up The Town\LightUpTheTown\Binaries\Win64
```

1. Extract the `ue4ss` folder from the zip into that directory.
2. Place `dwmapi.dll` in the same `Win64` directory to enable mod injection.

---

## 🚀 How to Run & Connect

### Step 1: Open the Mod Directory

1. Navigate to:

   ```text
   C:\SteamLibrary\steamapps\common\Light Up The Town\LightUpTheTown\Binaries\Win64\ue4ss\Mods\LUTTNet
   ```

2. Click the folder path bar at the top, type `cmd`, and press **Enter** to open a Command Prompt in this folder.

### Step 2: Launch the Connection Bridge

**To host a game:**

```bash
python bridge.py host 7777
```

**To join a game:**

```bash
python bridge.py join <HOST_IP_OR_DOMAIN> 7777
```

---

## 🌐 Networking Setup Options

> 📢 **Coming Soon:** We are working on an automated **Room Code system** and in-game GUI so you won't need to use the command line or third-party networking tools to join friends!

Until then, pick one of the following methods to play with people outside your local network:

### Method 1: Tailscale (Recommended)

1. Install [Tailscale](https://tailscale.com/) on both machines.
2. Invite your friend to your Tailnet.
3. Use the host's Tailscale IP or Tailscale domain name in place of `<HOST_IP_OR_DOMAIN>`.

### Method 2: Port Forwarding

1. Open your router settings and forward port `7777` (UDP/TCP) to the host machine.
2. Use the host's public IP address or a Dynamic DNS (DDNS) hostname.

> **Note:** Make sure your ISP doesn't put you behind CGNAT, as this prevents port forwarding from working (only relevant for Method 2).

---

## 🔗 Helpful Links

- [Game's Steam store page](https://store.steampowered.com/app/3419910/Light_Up_The_Town/)
- [Python download](https://www.python.org/downloads/)
- [Tailscale download](https://tailscale.com/)

---

## 🗺️ Roadmap & Upcoming Features

### ✅ Completed
- [x] Super easy installation
- [x] Basic light & decoration sync
- [x] Shared coin balance sync (collecting & spending coins)
- [x] **Custom Outfits Sync:** Sync the new custom outfits update across players so the host and peers can see each other's customized characters.
- [x] **Host Save & Primary World State:** Make the host's save and decorations the primary world state when a friend joins—preventing local decorations from overlapping and ensuring joining players load directly into the host's map setup.
- [x] **Cross-Map Catch-Up Sync:** Sync decorations placed on newly unlocked maps while another player is AFK or on a different map, so everything loads in properly once they travel to that area.
- [x] **Shop & Purchased Items Sync:** Sync items bought by one player (such as different colored lights and clothing store items) to all other players in the session.
- [x] **Cheer Meter Sync:** Sync the Cheer Meter progress bar in the bottom right (tracking decorations/lights placed until the next map unlocks).
### 🚧 Primary Feature Checklist (In Progress)
- [ ] **Cutscene & Dialogue Sync:** Sync in-game cutscenes (e.g., walking into the antique store) and NPC interactions/voicelines (e.g., talking to Chuck on the tutorial house) for everyone.
- [ ] **Improved Light Physics & Hand Sway:** Better physics for string lights, including dynamic movement/sway when holding lights in your hand.
- [ ] **Extra Decoration Sync:** Full support for smaller details like tinsel and baubles.

### 🔮 Future Quality-of-Life & Polish
- [ ] **In-Game GUI:** Native menu for hosting and joining sessions.
- [ ] **Automated Room Code System:** Connect with friends using simple room codes (no command line or port forwarding required).
- [ ] **Final Crash & Stability Pass:** Dedicated bug-fixing and optimization pass once all core features above are implemented.

---

## 💬 Community & Support

Got feedback, bug reports, or questions?

- 🐛 **Bug reports & ideas:** [Open an issue](../../issues) on this repository.
- 📢 **Updates:** Keep an eye on this repository for new releases.

## 📝 License

MIT LICENSE 

---

Developed by **ShadowCanvas** & **Ctr1_sOftw4re**.
