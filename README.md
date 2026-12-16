# Light Up The Town - Multiplayer Mod (Lutt-Net) 💡🌐

[![Status](https://img.shields.io/badge/Status-Beta%20Development-yellow)](#)
[![Version](https://img.shields.io/badge/Version-v1.5.0-blue)](#)
[![Engine](https://img.shields.io/badge/Engine-Unreal%20Engine%204%2F5-informational)](#)
[![Build Stability](https://img.shields.io/badge/Current%20Build-Playable%20%28Beta%29-green)](#)

A multiplayer modification for **Light Up The Town**, created by **ShadowCanvas815** and **Ctr1_sOftw4re**.

> **Beta build.** Occasional crashes and sync issues are possible. Use separate test saves while trying rooms.

## Deadline To Full Release

<img src="https://i.countdownmail.com/97roa2.gif" style="width:100%!important;max-width:482px!important;" border="0" alt="countdownmail.com"/>

(Christmas Eve)

---

## Play together

Use the same version of the mod on both PCs. The room feature requires a running [Pi relay](RelayServer/README.md). It defaults to `wss://luttnet.duckdns.org:8443/rooms`. Players don't need a terminal, Python, a VPN or router changes.

1. Install the game mod through the usual injector with UE4SS and the Mod Manager enabled. For a manual update, close the game and copy the **contents** of `MultiplayerMod` into `LightUpTheTown/Binaries/Win64/ue4ss/Mods/LUTTNet`. Check that `Rooms.cmd`, `RoomClient.cs`, `room_url.txt` and the whole `scripts` directory are present. Windows PowerShell 5.1 starts the .NET helper in the background when you host or join.
2. Install [Save Manager 1.1](https://github.com/BadSignal-Software/Light-Up-The-Town-Save-Manager/pull/2) on both PCs and update the [relay](RelayServer/README.md). Close the game and back up the entire `%LOCALAPPDATA%\LightUpTheTown\Saved\SaveGames` directory before the first beta test.
3. On the main menu choose **Multiplayer → Host game → Lobby settings → Choose save → Create room**. Choose private to share a six-digit code, or public to list your Steam display name and room code. Guests enter public lobbies automatically. Private rooms require host approval. Review the roster and kick or ban unwanted guests before selecting **Start game**. Choose **Start solo** to play alone, then use the pause panel to start with a late arrival. The Windows helper reads the active Steam account’s cached display name. Display names may be stale, duplicated or spoofed. Only start gameplay with trusted players.
4. Choose **Join game** and enter all six digits or select a host under **Browse public rooms**. The host's Start game action opens the local multiplayer save on each PC. Three recent worlds appear separately from the solo picker. Older world directories remain under `SaveGames\LUTTSlots\world-…`. Each PC saves locally. Shared gameplay uses the existing host decoration and progression sync. Whole save files and unsynced story events are never transferred.
5. Pause → Multiplayer controls your own nametags and displays ping and the code. Hosts can change visibility, kick, ban a network address for the room, or disband. People on the same network can share a ban. Making a room private removes the listing. Anyone who already knows the code can still request access.
6. Leaving an active two-player game hands the room to the guest. Disband closes it instead. A promoted host continues with their local synced progress. During loading, a host departure closes the room. Use **Save Game** before leaving during testing. Save and leave attempts the native pause save action, then copies the active files into the world slot. If that action is unavailable, save manually before disconnecting. A crash can lose unsaved changes.
7. **F5** toggles the panel while a menu is visible. To go back to single player, return to the main menu and choose a solo slot through Save Manager. Before downgrading either mod, load a solo slot and save it.

### Connection help

- **Relay unavailable** — Check the [server guide](RelayServer/README.md) and ensure both `room_url.txt` files match. The relay operator forwards TCP 8443 to 443 and TCP 80 to 80.
- **Helper stopped** — Check the installed files and write access in the mod folder. See `room_start_error.txt`, `room_error.txt` or the UE4SS log. If automatic launch is unavailable, double-click `Rooms.cmd` immediately after selecting Host or Join. The helper exits after 90 seconds without a game heartbeat.
- **Waiting for your friend** — Both players must load their save and resume gameplay. Verify both mod versions match. The original `bridge.py` remains available for direct TCP development. Close it before using rooms.

[Light Up The Town on Steam](https://store.steampowered.com/app/3419910/Light_Up_The_Town/) · [Report a problem](../../issues)

## 🛠️ Development Team

| Name | Role |
| :--- | :--- |
| **ShadowCanvas** (`ShadowCanvas815`) | Main Developer & Networking / Multiplayer Developer |
| **CtrlSoftware** (`Ctr1_sOftw4re`) | Assistant Developer, Texture & Animation Developer, QA Tester |

---

## 🗺️ Roadmap & Upcoming Features

### Room beta

- [x] In-game host and join menus with six-digit codes, approval, notifications and session controls
- [x] Verify both menus and relay connectivity on two live game clients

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
- [ ] **Better Save Management:** So multiplayer saves are seperate from normal saves
- [ ] **Overall Multiplayer Experience:** Improve Clunky UI with bad buttons. Make usernames Steam Usernames only and add a custom username floating above people's head.

### 🔮 Future Quality-of-Life & Polish
- [ ] Polish held neon and the shape of strands loaded after map travel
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
