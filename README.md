# Light Up The Town - Multiplayer Mod (Lutt-Net) 💡🌐

[![Status](https://img.shields.io/badge/Status-Archived%20%2F%20Discontinued-lightgrey)](#) [![Version](https://img.shields.io/badge/Version-v1.6.1-blue)](#) [![Engine](https://img.shields.io/badge/Engine-Unreal%20Engine%204%2F5-informational)](#) [![Build Stability](https://img.shields.io/badge/Current%20Build-Playable%20%28Beta%29-green)](#) [![License](https://img.shields.io/badge/License-MIT-brightgreen)](#license)

A multiplayer modification for **[Light Up The Town](https://store.steampowered.com/app/3419910/Light_Up_The_Town/)**, created by **ShadowCanvas815** and **Ctr1_sOftw4re**.

> ### 📢 Project Status Update
>
> **Development on Lutt-Net has officially concluded.** We started building this mod independently in October and put three months of hard work into it. Since another community multiplayer mod has now been released with more mature syncing and decoration support, we have decided to wind down active development here. We will be creating some new mods soon, so keep an eye out for them!
>
> We recommend checking out **[Lutt-Coop by the-pravus](https://github.com/the-pravus/Light-Up-The-Town-Coop)** for an actively maintained multiplayer experience—we even drew some inspiration from their work along the way!

> **Beta Notice:** Occasional crashes and sync issues are possible in v1.6.1. Always back up your saves and use separate test slots when hosting or joining rooms.

---

## 📑 Table of Contents

* [Quick Start & Installation](#-quick-start--installation)
* [How to Play Together](#-how-to-play-together)
* [Multiplayer & Cheats (v1.6.1)](#-multiplayer--cheats)
* [Personal Keybinds](#-personal-keybinds)
* [Privacy & Self-Hosting](#-privacy--optional-self-hosting)
* [Troubleshooting & Connection Help](#-connection-help)
* [Release Notes & Changelog](#-release-notes--changelog)
* [Roadmap & Release Checklist](#-roadmap--release-checklist)
* [Development Team](#-development-team)
* [Community, Support & License](#-community--support)

---

## 🚀 Quick Start & Installation

**Multiplayer is ready to use right after installation.** The mod connects to the default relay at `wss://luttnet.duckdns.org:8443/rooms`. No Raspberry Pi, port forwarding, or server setup is required. Both players must be on the same mod version.

### Option 1: Automatic Install (Recommended)

Use our injector to install the mod and its dependencies hassle-free:

* **[Download Lutt Mod Injector (Latest)](https://github.com/BadSignal-Software/Lutt-Mod-Injector/releases/download/v4.1.5/LuttInjector-latest.exe)** *(Auto-updates automatically)*

> **Note:** Windows may show a SmartScreen warning when running the injector. This is normal because the executable does not have a Microsoft-verified code signing certificate.

### Option 2: Manual Install / Update

1. Close the game completely.
2. Copy the **contents** of `MultiplayerMod` into:

   ```text
   LightUpTheTown/Binaries/Win64/ue4ss/Mods/LUTTNet
   ```
3. Verify that `Rooms.cmd`, `RoomClient.cs`, `room_url.txt`, and the entire `scripts` directory are present. *(Windows PowerShell 5.1 starts the `.NET` helper automatically when you host or join.)*
4. Install **[Save Manager 1.4.1](https://github.com/BadSignal-Software/Light-Up-The-Town-Save-Manager)** on both PCs.
5. **Back up your saves** by copying the entire `%LOCALAPPDATA%\LightUpTheTown\Saved\SaveGames` folder before your first beta test.
6. If upgrading from an older version, disable the standalone **LUTTTestMenu** first so its old hotkeys do not conflict with the integrated controls.

---

## 🎮 How to Play Together

1. **Host a Room:** On the main menu, go to **Multiplayer → Host game → Lobby settings → Choose save → Create room**.
   * **Private:** Share the six-digit code. Guests require host approval.
   * **Public:** Lists your Steam display name and room code for automatic joining.
   * Review the roster (kick or ban unwanted guests) before clicking **Start game**. Use **Start without guest** to play solo and invite someone later via the pause menu.
   * *Security note:* The Windows helper reads your active Steam account's cached display name, which may be stale, duplicated, or spoofed. Only play with people you trust.
2. **Join a Room:** Choose **Join game** and enter the six-digit code, or pick a host from **Browse public rooms**.
   * Starting the game opens the local multiplayer save on each PC. Three recent worlds appear separately from the solo picker; older world directories remain under `SaveGames\LUTTSlots\world-…`.
   * Each PC saves locally. Whole save files and unsynced story events are never transferred.
3. **In-Game Controls:** Open **Pause → Multiplayer** to toggle your own nametag, view ping/room code, change visibility, kick/ban a network address for the room *(people on the same network can share a ban)*, or disband.
   * Making a room private removes it from the public list, though anyone with the code can still request access.
4. **Leaving & Host Migration:** Leaving an active two-player session hands host control to the guest (and sets the room to private). **End room** closes it for everyone. During loading screens, host departure closes the room.
   * Always use **Save Game** before leaving during testing. If native pause saving is unavailable, save manually before disconnecting.
5. **Returning to Single Player:** Press **F5** to toggle the panel while a menu is visible. To return to solo play, go back to the main menu and pick a solo slot via Save Manager. *(Load and save a solo slot before downgrading either mod.)*

---

## 🛠️ Multiplayer & Cheats

Open **Multiplayer → Cheats** from the title or pause menu. Cheats default to **off**. On the title screen, the switch applies to the next room you host. In a live room, only the host can change rules or trigger actions; guests can view settings and configure their own keybinds.

* **Summon all players:** Brings the guest beside the host. Across towns, the guest uses the game's map button. Map travel must be available and unlocked (tutorial, loading, and cutscenes can block the move).
* **Time:** Offers `Auto`, `Day`, `Evening`, `Night`, and `Snowy`. Each PC looks for a compatible controller and falls back to a local lighting preset on supported maps. `Snowy` can also trigger an existing snowfall effect. `Auto` restores captured lighting. Presets are visual only and do not advance story time.
* **Shared rewards:** Includes 100, 999 (shortcut), or 1,000 coins, full cheer, auto cheer, decoration/clothing grants, inventory sync, and all towns. Open the map if prompted so the mod can read its location buttons. Grants and unlocks can persist in the multiplayer save after cheats are disabled.
* **Room rules:** Free shopping, light limits, and walk speed (depending on fields exposed by your game build). If only a numeric light limit is exposed, the mod offers a bounded **4×** increase. Unavailable controls report their limitation. Check totals before buying anything.
* **Flight & detail:** Host controls for flight, noclip, turbo, return to takeoff, and performance mode. Live overrides are designed to reset on disable or disconnect.

---

## ⌨️ Personal Keybinds

Configure via **Multiplayer → Cheats → Keybinds**. Click an action and press a new key, or choose **Unbind**. Duplicate shortcuts are rejected. Assignments are stored locally in `luttnet.keys` and do not affect base game bindings.

| Default | Action |
| :--- | :--- |
| `Middle Mouse` | Mark a nearby NPC or coin near the reticle for 8 seconds, or mark a point ahead *(works with cheats off)* |
| `Insert` | Open or close the quick panel |
| `Ctrl + 1` / `Ctrl + 2` | Add 999 coins / Toggle auto cheer |
| `Ctrl + 3` / `Ctrl + 4` / `Ctrl + 5` | Unlock decorations / Unlock outfits / Toggle inventory sync |
| `Ctrl + 6` / `Ctrl + 7` / `Ctrl + 8` | Flight / Noclip / Turbo |
| `Ctrl + 9` / `Ctrl + 0` | Performance mode / Return to takeoff |
| `Page Up` / `Page Down` | Rise / Descend while flying |

> Use **Ctrl + Shift** with the number keys while the quick panel is closed. Extra actions (e.g., summon and time of day) start unbound. Avoid assigning keys already used by the base game.

---

## 🔒 Privacy & Optional Self-Hosting

By default, your Steam display name, room details, and gameplay updates pass through a relay server run by the mod team. Choosing a private room controls who can join, but still uses the same relay.

To keep traffic off our server, you can **[host your own relay on a Raspberry Pi](RelayServer/README.md)**. Replace `luttnet.duckdns.org` with your own hostname during setup, and set `room_url.txt` to the same address (e.g., `wss://your-hostname.example:8443/rooms`) on both PCs before launching.

---

## 🔧 Connection Help

* **Relay unavailable:** Confirm both players have the exact same address in `room_url.txt`. If using the default relay, try again later or [report an outage](../../issues). For self-hosted relays, check the [server guide](RelayServer/README.md).
* **Helper stopped:** Verify all mod files are present and the folder has write access. Check `room_start_error.txt`, `room_error.txt`, or `UE4SS.log`. If auto-launch fails, double-click `Rooms.cmd` immediately after selecting Host or Join. The helper monitors the game process and allows longer heartbeat gaps during loading.
* **Waiting for your friend:** Both players must load their save and resume gameplay on matching mod versions. The original `bridge.py` remains available for direct TCP development—close it before using rooms.

---

## 📦 Release Notes & Changelog

### Current Build: v1.6.1 (Test Build)

Targets nametag flicker when camera projection briefly fails and consecutive light throws while a previous placement is still being acknowledged. Menu styling and relay protocol are unchanged. Live two-PC verification and regression tests are pending; remaining decoration, cheer, and cheat improvements are not claimed as complete.

<details> <summary><strong>v1.6.0 — Cheats, Keybinds & Test Checklist</strong></summary>

Update the entire mod on **both PCs** and disable the standalone **LUTTTestMenu** first. No Pi relay update is required. Back up saves and use a disposable slot. Covered by automated simulated-object tests; still needs a live two-PC playthrough.

**Two-PC Checks:**

1. Set a room public, wait, pick a save, and verify it appears in **Browse**. Test a private room and host migration. Confirm guests cannot change rules via clicks or shortcuts.
2. Rejoin a 98% street where only the guest saved extra props. Compare meters and decorations. Reach 100% once: check the gold flash on both screens, a single coin burst from the host, map tick, and next unlock. Reload to verify no duplicate rewards.
3. Throw small and large baubles in both directions. Connect lights between two candy canes. Leave, return, and remove an anchor (plus floor anchors). Try `E` at each Sage Bush Avenue NPC for duplicate dialogue.
4. Ping an NPC and coin, summon from another unlocked street, cycle all five lighting choices, and close the room. Verify original lighting, speed, prices, and solo saves.

</details>

<details> <summary><strong>v1.5.1 — Present Deletion & Shaped Lights</strong></summary>

* **Present deletion:** Tracks placed props as soon as their actor registers so quick removals sync before appearance checks finish. Remembers duplicate previews to prevent second gifts appearing on delete.
* **Love, star, and icicle lights:** Preserves shape when styles share a color name. Distinguishes the roll from individual lamps and learns missing lamps from completed strands on the receiving PC. Regular bulb remains the fallback.
* *Known issue:* Gift wrapping and animal variants may still differ cosmetically between screens.

**Two-PC Checks:**

1. Place two presents close together; delete one immediately and the other after several seconds. Repeat from the other player's PC and recheck after returning to the street.
2. Switch between love, star, and icicle lights. Compare left-hand roll and right-hand bulb, throw twice, walk, and snip with **X**. Recheck after the first completed strand, then switch to ordinary lights.
3. Keep both `UE4SS.log` files before relaunching if a shape differs.

</details>

<details> <summary><strong>v1.5.0 — Model Sync, Tinsel & Clothing Purchases</strong></summary>

* **Presents, soft toys, and baubles:** Send visible model, per-axis scale, and supported materials. Re-checks appearance after game adjustments and reconnects late-loading child decorations.
* **Icicle, star, and love lights:** Right hand, projectile, and string share the bulb model when exposed. Moving or switching tools clears stale lights.
* **Tinsel:** Wider line and samples active cable finish. Texture repeats scale with length on native cables.
* **Clothing purchases:** Faster inventory check; loading items no longer block other announcements. Waits for a complete list before writing to save.
* **Pause UI:** Dedicated Multiplayer button at top-left; main menu keeps its existing button.

*(Records up to 24 distinct model observations per map. The helper clears message files on disconnect, so an empty `luttnet_out.txt` is normal.)*

</details>

<details> <summary><strong>v1.4.10 — Full Outfits, Candy Canes & Frame Pacing</strong></summary>

* **Full outfits:** Includes extra clothing layers outside hat/collar slots; empty slots no longer cancel outfit messages. Remote wardrobe stays separate from local save.
* **Presents:** Uses visible box when a hidden template exists, sending per-axis scale and wrapping materials.
* **Tinsel:** Retains roll during tool-to-anchor transitions; thicker line skips invisible material slots. Garland keeps existing width.
* **Candy canes:** Briefly retains held model while awaiting confirmation; single visual copy follows the arc to the latest hit.
* **Full cheer:** Gold notice on both screens. Host checks for native coin burst before attempting fallback; guests display copies only. Returning to a full meter will not pay again.
* **Frame pacing:** Batches network file writes, reduces diagnostic writes, and limits background prop checks per scan.

</details>

<details> <summary><strong>v1.4.5 – v1.4.8 — Strings, Neon & Connection Stability</strong></summary>

* **v1.4.8 (Chained throws):** Short wire from spool (left hand) to bulb (right hand). New throws keep previous attachment connected to the flying end; once landed, loose string runs from right hand to newest attachment.
* **v1.4.7 (Held strings):** Loose end stays connected to the last lamp while walking away. Press **X** to snip it.
* **v1.4.6 (Connection):** Helper reads waiting replies before timing out; incoming gameplay counts as keep-alive. Retries brief locks on sync files. Processes Bean's first position after the map sent with it.
* **v1.4.5 (Neon & lighting):** Neon hangs in a shallow vertical curve derived from anchor distance. Partly placed strings send the first attachment with the held item while placement stays separate from preview.

</details>

<details> <summary><strong>Earlier Releases (v1.4.0 – v1.4.3)</strong></summary>

* **Lobby stability (1.4.3):** All three mods use a repeating game-thread timer where UE4SS supports it. Room panel checks for guest changes before acting on clicks.
* **Bellflower Hardware:** Opens separately for each player; other Bean disappears during the intro.
* **Yellowwood Drive:** Places both Beans side by side on the slope with staggered steps.
* **String lights & throws:** Uses native cable simulation between bundle hand and leading bulb. Detaches bulb during flight and corrects aim prediction on confirmation.
* **Window mode & pause menus:** Window mode stays local (Mod Manager leaves `F11` free). Pause menus validate widget types before reading children.
* **Greetings:** Press `E` within 2.5m of your friend (no on-screen prompt; nearby interactions take priority).

</details>

---

## 🗺️ Roadmap & Release Checklist

### ✅ Completed

* \[x\] In-game host and join menus with six-digit codes, approval, notifications, and session controls
* \[x\] Relay connectivity verified on two live game clients
* \[x\] Easy installation via Lutt Mod Injector
* \[x\] Basic light & decoration sync
* \[x\] Shared coin balance sync (collecting & spending)
* \[x\] Custom outfits sync
* \[x\] Host save & primary world state sync
* \[x\] Cross-map catch-up sync for AFK or remote players
* \[x\] Shop & purchased items sync
* \[x\] Cheer Meter progress bar sync

### Historical Release Checklist *(Uncompleted prior to archival)*

See the [earlier test report and two-PC checklist](docs/release-testing.md) for tutorial and save recovery details.

* \[ \] **1. Start game** — Ensure guests load in reliably across fresh games, resumed saves, and post-crash rejoins.
* \[ \] **2. Ghost rooms** — Remove disconnected hosts from the public relay list promptly without a two-minute delay.
* \[ \] **3. Movement & interactions** — Sync jump/landing animations, trampoline bounces, NPC interactions, and held/thrown light sway.
* \[ \] **4. Multiplayer menus** — Improve spacing, labels, and visual distinction between primary, secondary, and destructive actions.
* \[ \] **5. Menu transitions** — Hide mod buttons alongside game buttons immediately when multiplayer starts.
* \[ \] **6. Decoration coverage** — Full two-PC testing of every item (especially neon, ornaments, and tinsel) across map travel.
* \[ \] **7. Full playthrough** — Intro-to-ending verification (Chuck's dialogue, shop cutscenes, unlocks, save recovery, Steam names, nametags, solo save separation).
* \[ \] **8. Bug fixes** — Prioritize crashes, lost progress, and progression blockers.
* \[ \] **9. Debug cleanup** — Remove player-facing debug text and unnecessary logs while preserving `luttnet_in.txt` / `luttnet_out.txt` transport.
* \[ \] **10. In-game exploits** — Prevent unintended flying and freecam while preserving normal jumps, trampolines, and cutscenes.

---

## 👥 Development Team

| Name | Role |
| :--- | :--- |
| **ShadowCanvas** (`ShadowCanvas815`) | Main Developer & Networking / Multiplayer Developer |
| **CtrlSoftware** (`Ctr1_sOftw4re`) | Assistant Developer, Texture & Animation Developer, QA Tester |

---

## 💬 Community & Support

* 🐛 **Bug reports & archival notes:** [Open an issue](../../issues) on this repository.
* 🎮 **Base game:** [Light Up The Town on Steam](https://store.steampowered.com/app/3419910/Light_Up_The_Town/)

## 📝 License

Licensed under the **MIT License**.

---

*Developed by **ShadowCanvas815** & **Ctr1_sOftw4re**.*
