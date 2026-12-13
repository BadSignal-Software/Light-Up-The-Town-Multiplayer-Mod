# Light Up The Town - Multiplayer Mod (Lutt-Net) 💡🌐

[![Status](https://img.shields.io/badge/Status-Beta%20Development-yellow)](#)
[![Version](https://img.shields.io/badge/Version-v1.0.0-blue)](#)
[![Engine](https://img.shields.io/badge/Engine-Unreal%20Engine%204%2F5-informational)](#)
[![Build Stability](https://img.shields.io/badge/Current%20Build-Stable%20%26%20-green)](#)

A multiplayer modification for **Light Up The Town**, created by **ShadowCanvas815** and **Ctr1_sOftw4re**.

> ✅ **BUILD UPDATE:** The most recent build is **stable and fully playable**! Major sync bugs—including main light and decoration syncing—have been resolved. While the mod is still in active Beta development, you can jump in and play with friends right now, although some features are missing.

---

## 📌 Project Overview

**Lutt-Net** brings seamless multiplayer functionality to *Light Up The Town*, allowing you and your friends to decorate and light up the town together.

- **Current focus:** Integrating support for the new **custom outfits** added in the game's latest update, alongside extra decoration syncing.
- **Newest additions:** Major stability overhaul, working main light sync, decoration sync, and custom player animations.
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
- **Build stability:** Stable & Playable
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

## 🗺️ Roadmap & Future Improvements

- [x] Super easy installation
- [x] Stability fixes and sync optimization
- [x] Main light sync
- [x] Decoration sync
- [ ] **Support for new custom outfits** (from the latest game update)
- [ ] Extra decoration sync (tinsel, baubles)
- [ ] Shared coin balance
- [ ] Shared decoration & clothes unlocks
- [ ] In-game GUI
- [ ] Automated room code system (no command line required)

---

## 💬 Community & Support

Got feedback, bug reports, or questions?

- 🐛 **Bug reports & ideas:** [Open an issue](../../issues) on this repository.
- 📢 **Updates:** Keep an eye on this repository for new releases.

---

Developed by **ShadowCanvas** & **Ctr1_sOftw4re**.
