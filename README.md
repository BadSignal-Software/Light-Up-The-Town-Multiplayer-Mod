# Light Up The Town - Multiplayer Mod (Lutt-Net) 💡🌐

THE ORIGINAL Light Up The Town Multiplayer Mod

**This repository has been worked on since october we did not copy anyone. The other guy who also had the same idea has only worked on his for couple weeks while ours has been hard work for 3 months we have decided since his is released we will stop working on our one his has better syncing and decorations**

> **Inspiration** We took some ideas from another multiplayer mod, I will attatch the link for you to check his out. https://github.com/the-pravus/Light-Up-The-Town-Coop

[![Status](https://img.shields.io/badge/Status-Beta%20Development-yellow)](#)
[![Version](https://img.shields.io/badge/Version-v1.6.1-blue)](#)
[![Engine](https://img.shields.io/badge/Engine-Unreal%20Engine%204%2F5-informational)](#)
[![Build Stability](https://img.shields.io/badge/Current%20Build-Playable%20%28Beta%29-green)](#)

A multiplayer modification for **Light Up The Town**, created by **ShadowCanvas815** and **Ctr1_sOftw4re**.

> **Beta build.** Occasional crashes and sync issues are possible. Use separate test saves while trying rooms.

## LUTTNet 1.6.1 multiplayer test build

This draft targets nametag flicker when camera projection briefly fails and consecutive light throws when the previous placement is still being acknowledged. Menu styling and relay protocol are unchanged. Live two-PC verification and regression tests are pending; the remaining decoration, cheer and cheat improvements are not claimed as complete.

### Previous 1.6.0 changes

Update the entire mod on **both PCs**. Disable the standalone **LUTTTestMenu** first so its old hotkeys cannot run alongside the integrated controls. No Pi relay update is required. Keep a backup and use a disposable multiplayer slot. This build has automated coverage with simulated game objects and still needs a two-PC playthrough.

### Multiplayer and Cheats

Open **Multiplayer → Cheats** from the title or pause menu. Cheats start off. On the title screen the switch applies to the next room you host. In a live room only the host can change rules and issue actions. Guests can view the settings and change their own keys. Play only with people you trust.

- **Summon all players** brings the guest beside the host. Across towns the guest uses the game's own map button. Map travel must be available and the destination selectable. Locked locations, the tutorial, loading and cutscenes can block the move.
- **Time** offers Auto, Day, Evening, Night and Snowy. Each PC looks for a compatible game controller and falls back to a local lighting preset on supported maps. Snowy can also activate an existing snowfall effect. Auto restores the captured lighting. A preset changes the appearance of the scene and does not advance story time.
- **Shared rewards** includes 100, 999 (shortcut) or 1,000 coins, full cheer, auto cheer, decoration and clothing grants, inventory sync and all towns. Open the map if asked so the mod can read its location buttons. Grants and unlocks can persist in the multiplayer save after cheats are disabled.
- **Room rules** include free shopping, light limits and walk speed. These depend on the fields available in your game. If the game exposes only a numeric light limit, the mod offers a bounded 4× increase. An unavailable control reports the limitation. Check totals before buying anything.
- **Flight and detail** has the host's flight, noclip, turbo, return to takeoff and performance controls. Live overrides are designed to reset on disable or disconnect.

### Personal keys

Use **Multiplayer → Cheats → Keybinds**. Click an action and press the new key, or choose Unbind. Duplicate shortcuts are rejected. The reset button restores the defaults below. These assignments live in your local `luttnet.keys` file. They cover LUTTNet actions and leave the base game's bindings alone.

| Default | Action |
| --- | --- |
| Middle mouse | Mark a nearby NPC or coin near the reticle for eight seconds, or mark a point ahead. Works with cheats off. |
| Insert | Open or close the quick panel. |
| Ctrl + 1 / 2 | Add 999 coins / toggle auto cheer. |
| Ctrl + 3 / 4 / 5 | Unlock decorations / outfits / toggle inventory sync. |
| Ctrl + 6 / 7 / 8 | Flight / noclip / turbo. |
| Ctrl + 9 / 0 | Performance mode / return to takeoff. |
| Page Up / Page Down | Rise / descend while flying. |

Use **Ctrl + Shift** with the number keys while the quick panel is closed. Extra actions such as summon and time of day start unbound. Avoid assigning keys you already use for other game actions.

### Two-PC checks for 1.6.0

1. Set the room public, wait, pick a save and confirm it appears in Browse. Test a private room and host migration. Verify the guest cannot change rules by clicking or pressing shortcuts.
2. Rejoin a 98% street where only the guest saved extra props. Compare both meters and decorations. Reach 100% once. Check the gold flash on both screens, a single coin burst from the host, the map tick and the next unlock. Reload and check for duplicate rewards.
3. Throw small and large baubles in both directions. Connect lights between two candy canes. Leave, return and remove an anchor. Check normal floor anchors too. Try E at each Sage Bush Avenue NPC and check for duplicate dialogue.
4. Ping an NPC and a coin, summon from another unlocked street, cycle through all five lighting choices and close the room. Check original lighting, speed, prices and solo saves. Check both PCs for unsupported controls before relying on them.

## Earlier changes in 1.5.1

- **Present deletion** tracks a placed prop as soon as its actor registers. A quick removal can now sync before the appearance check finishes. The mod also remembers duplicate previews so they cannot turn into a second gift when the original is deleted.
- **Love, star and icicle lights** keep their shape when styles share a colour name. The mod distinguishes the roll from the individual lamps and can learn a missing lamp from a completed strand on the receiving PC. The regular bulb remains the fallback if the game exposes no suitable mesh.
- Different gift wrapping and animal variants on the two screens remain a known cosmetic difference.

### Two-PC checks for 1.5.1

1. Place two presents close together. Delete one straight after landing and the other after several seconds. Repeat with the other player deleting. Check both screens again after returning to the street.
2. Switch between love, star and icicle lights. Compare the left-hand roll and right-hand bulb, throw twice, walk and snip with **X**. Check again after the first completed strand, then switch to ordinary lights.
3. If a shape still differs, keep both UE4SS logs before relaunching and note which style was equipped. Automated tests use simulated game objects. The game’s actual meshes and timing need a two-PC test.

## Earlier changes in 1.5.0

- **Presents, soft toys and baubles** now send the visible model, scale on each axis and supported materials. The receiver checks the appearance again after the game applies adjustments. If a supporting decoration loads late, LUTTNet can reconnect its child when both are present.
- **Icicle, star and love lights** use the bulb model from the tool or cable when the game exposes it. The right hand, projectile and string share the shape. The standard bulb remains the fallback. Moving or switching tools clears stale lights.
- **Tinsel** uses a wider line and samples the active cable finish. On native cables, texture repeats scale with length.
- **Clothing purchases** get a faster inventory check. An item that is still loading no longer holds up announcements for other purchases. LUTTNet waits for a complete list before writing to the save.
- **Pause** has a separate Multiplayer button at the top left. The main menu keeps its existing button.

### Two-PC checks for 1.5.0

1. Have the host hang baubles and the guest place several different soft toys. Compare the animals, colours and attachments. Swap roles for the next throws. Place tall and flat gifts together and compare wrapping and size.
2. Leave the street and return. Compare the same items, then remove a bauble and a toy from opposite PCs.
3. Hold tinsel, stretch it between two anchors, walk and snip with **X**. Repeat with icicle, star and love lights. Check the hand, flight, landing and the area where Bean stood before moving. Switch to a regular light and check for leftover bulbs.
4. Buy clothing with the other player's inventory open. Compare the unlock on both screens. Pause, open Multiplayer, close it and resume several times. Check readability and the other menu buttons.

Automated tests use simulated game objects. Rendering, exact item variants and performance need a two-PC playtest. If an item differs, keep both `UE4SS.log` files before restarting and note the item and who placed it. This build records up to 24 distinct model observations per map using short asset names. The helper clears its message files on disconnect, so an empty `luttnet_out.txt` is normal.

## Earlier changes in 1.4.10

- **Full outfits** include extra clothing layers outside the usual hat and collar slots. An empty slot can no longer cancel the whole outfit message. The remote character keeps its own wardrobe and the local save stays untouched.
- **Presents** use the visible box when a hidden template exists. The mod sends each axis of its scale and supported wrapping materials, then checks the variant again after placement.
- **Tinsel** keeps its roll while the game switches between the held tool and a temporary anchor. The line is thicker, skips invisible material slots and can change finish without rebuilding the throw. Garland retains its existing width.
- **Candy canes** briefly retain the held model while awaiting a confirmed throw. A single visual copy follows the arc towards the latest hit and rotates towards the placed orientation. The normal decoration manager still handles placement and deletion.
- **Full cheer** shows a gold notice on both screens. The host checks for the game's own coin burst before attempting a missing reward event. Guests only display coin copies. Returning to a full meter should never pay again.
- **Frame pacing** changes include batching network file writes, fewer diagnostic writes, and a limit on background prop checks per scan.

### Two-PC checks for 1.4.10

1. Wear tree and Santa on opposite PCs, then swap them. Switch one player back to a coat, hat and collar. Check both screens after travel.
2. Place a flat blue present and a tall green one side by side. Compare shape, size, ribbon and wrapping on both PCs. Throw several candy canes in a row and check the hand, flight and landing for gaps. Repeat as guest and check deletions.
3. Hold tinsel, throw to two anchors, walk for ten seconds and snip with **X**. Switch to garland and back. Check both the moving end and the finished spans.
4. Cross 100% on a fresh street, first with a host placement and then with a guest placement on a different street. Expect two notices, one host reward burst, matching visible coins and no duplicate payment on rejoin.
5. Compare frame times with the previous build while placing decorations in a busy street.

The automated checks simulate game objects. Visual accuracy, native reward playback and frame times still need an in-game check. If a style differs, keep both UE4SS logs and note the item name and who placed it.

### Chained throws in 1.4.8

The other player should see a short wire from the spool in Bean's left hand to the bulb in the right. Each new throw keeps the previous attachment connected to the flying end. Once it lands, the loose string runs from the right hand to the newest attachment.

**Two-PC check** - Watch the other player throw to three different surfaces in a row, including a wall or roof. Walk between throws, then press **X**. Check that both completed spans stay up, the loose end disappears and the bulb stays in the right hand. Swap roles and repeat with lanterns and neon.

### Held strings in 1.4.7

When you string lights between two lamps, the loose end stays connected to the last lamp as you walk away. Press **X** to snip it. The other player should see the loose end disappear while the lights between the lamps stay up.

**Two-PC check** – In Midtown, throw to one lamp, walk away, then throw to the next lamp. Wait a minute and turn around. Check the other player's view before and after pressing X. Start a fresh string, then swap roles and repeat.

### Connection changes in 1.4.6

- The room helper reads waiting replies before checking for a timeout. Incoming gameplay also counts as a sign that the connection is alive.
- Brief locks on the local sync files are retried while the connection stays active. If the host actually disconnects, the guest can still take over.
- Bean's first position is processed after the map sent with it, so it can be used as soon as both players are in the same area.

**Two-PC check** – Resume in Midtown, stand still until the other Bean appears, then walk together for a minute. Check that the original host stays in charge. If the connection drops, keep both UE4SS logs and the latest room_error.txt from each LUTTNet folder. Check the timestamp since an older error may still be there.

### Lighting changes in 1.4.5

- **Neon** hangs in a shallow vertical curve between its anchors. The shape comes from the distance between them so stray hand positions can't pull it sideways.
- **Partly placed strings** send the first attachment with the held item. The other end follows the moving hand. The thicker wire droops more as the player walks away.
- **Placement** stays separate from the preview. The first attachment and temporary bulbs belong to the held item until the player finishes the span or cancels.

**Two-PC check** — In Midtown, attach the first end to a lamp and walk away for 20 seconds. Have the other player watch the hand and the lamp. Cancel and check for leftover lights, then repeat and place the second end. Swap roles and try neon, regular bulbs and lanterns.

### Earlier changes

- **Lobby stability** was the focus of 1.4.3. All three mods use a repeating game-thread timer where UE4SS supports it. Older builds keep the existing queue limit. The room panel checks for guest changes before acting on a click.
- **Testing needed** on two PCs. Leave a public lobby open with both players connected for several minutes. Have the guest leave and rejoin while the host closes and reopens the panel. Start a game and check that both players load. The original crash hasn't been reproduced in a live session.

- **Bellflower Hardware** in Midtown opens separately for each player. The other Bean disappears during the introduction. Your friend can keep playing and enter the shop later.
- **Yellowwood Drive** puts the two Beans side by side on the slope, with a short stagger in their steps. This only changes how the walk looks during the scene.
- **String lights** use the game's cable simulation between the bundle hand and the larger leading bulb. Neon and lantern strings keep their own tips.
- **Throws** detach the bulb from the moving hand during flight. A confirmed placement corrects the aim prediction. When the preview points straight up or down, the mod waits for the actual landing point.
- **Window mode** stays local to each PC. Multiplayer checks for unexpected fullscreen changes during loading and when creating the other Bean. Mod Manager leaves F11 free by default.
- **Pause menus** check widget types before reading their children. Mod Manager updates button labels while the menu is active and drops them when it closes.
- **Full cheer** still awards coins through the host. Guests get a visual copy of the burst and the coins on the ground. Collected coins disappear without paying out twice.
- **Greetings** use **E** within 2.5 metres of your friend. There is no on-screen prompt. A nearby interaction takes priority. Both players can hear the greeting.

Players have confirmed independent Bellflower introductions on 1.4.0 and improved bulb positioning on 1.4.1. The new cable, window mode and pause changes still need a two-PC playtest.

## Deadline To Full Release

<img src="https://i.countdownmail.com/97roa2.gif" style="width:100%!important;max-width:482px!important;" border="0" alt="countdownmail.com"/>

(Christmas Eve)

---

## Injector

Use our injector to easily install the mods, hassle free, no stupid file explorer being annoying.

Get the injector: [Lutt Injector Download](https://github.com/BadSignal-Software/Lutt-Mod-Injector/releases/download/v4.1.5/LuttInjector-latest.exe) The injector will auto recieve updates, so you dont have to download new ones yourself!

The injector is used to install mods and the dependencies, it may show a red warning, that is normal because we do not have a verified certificate from Microsoft.

---

## Play together

**Multiplayer is ready to use after installation.** The mod is already configured to connect to our relay at `wss://luttnet.duckdns.org:8443/rooms` when you host or join. Both players should use the same mod version. You don't need a Raspberry Pi, port forwarding or any server setup.

1. Install the game mod through the usual injector with UE4SS and the Mod Manager enabled. For a manual update, close the game and copy the **contents** of `MultiplayerMod` into `LightUpTheTown/Binaries/Win64/ue4ss/Mods/LUTTNet`. Check that `Rooms.cmd`, `RoomClient.cs`, `room_url.txt` and the whole `scripts` directory are present. Windows PowerShell 5.1 starts the .NET helper in the background when you host or join.
2. Install [Save Manager 1.4.1](https://github.com/BadSignal-Software/Light-Up-The-Town-Save-Manager) on both PCs. Close the game and back up the entire `%LOCALAPPDATA%\LightUpTheTown\Saved\SaveGames` directory before the first beta test.
3. On the main menu choose **Multiplayer → Host game → Lobby settings → Choose save → Create room**. Choose private to share a six-digit code, or public to list your Steam display name and room code. Guests enter public lobbies automatically. Private rooms require host approval. Review the roster and kick or ban unwanted guests before selecting **Start game**. Choose **Start without guest** to play alone, then use the pause panel to start with a late arrival. The Windows helper reads the active Steam account’s cached display name. Display names may be stale, duplicated or spoofed. Only start gameplay with trusted players.
4. Choose **Join game** and enter all six digits or select a host under **Browse public rooms**. The host's Start game action opens the local multiplayer save on each PC. Three recent worlds appear separately from the solo picker. Older world directories remain under `SaveGames\LUTTSlots\world-…`. Each PC saves locally. Shared gameplay uses the existing host decoration and progression sync. Whole save files and unsynced story events are never transferred.
5. Pause → Multiplayer controls your own nametags and displays ping and the code. Hosts can change visibility, kick, ban a network address for the room, or disband. People on the same network can share a ban. Making a room private removes the listing. Anyone who already knows the code can still request access.
6. Leaving an active two-player game hands the room to the guest. The new host's room becomes private on the updated relay. **End room** closes it for everyone. A promoted host continues with their local synced progress. During loading, a host departure closes the room. Use **Save Game** before leaving during testing. Save and leave attempts the native pause save action, then copies the active files into the world slot. If that action is unavailable, save manually before disconnecting. A crash can lose unsaved changes.
7. **F5** toggles the panel while a menu is visible. To go back to single player, return to the main menu and choose a solo slot through Save Manager. Before downgrading either mod, load a solo slot and save it.

### Privacy and optional self-hosting

By default, your Steam display name, room details and gameplay updates pass through a server run by the mod team. Choosing a private room controls who can join. It still uses the same relay.

If you want to keep that traffic off our server, you can [host your own relay on a Raspberry Pi](RelayServer/README.md). Use your own hostname in place of `luttnet.duckdns.org` in the server setup. Both players must then set `room_url.txt` to the same address, such as `wss://your-hostname.example:8443/rooms`, before launching the game.

### Connection help

- **Relay unavailable** — Check that both players have the same address in `room_url.txt`. If you use the default relay, try again later or [report an outage](../../issues). If you run your own relay, see the [server guide](RelayServer/README.md).
- **Helper stopped** — Check the installed files and write access in the mod folder. See `room_start_error.txt`, `room_error.txt` or the UE4SS log. If automatic launch is unavailable, double-click `Rooms.cmd` immediately after selecting Host or Join. The helper watches the local game process and allows longer heartbeat gaps while loading.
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
### Multiplayer release checklist

For **1.4.5**, place neon between the Midtown lamps in both directions and check the tube from the side. Follow both short and long throws until the bulbs settle. Check that the wire clears the coat during turns and that no bulbs remain after switching styles. Then join in windowed mode, resume a save and change maps. Check the window after the other Bean appears. Throw across the street and straight up a wall with each player watching the other. Compare both ends of the wire at rest, in flight and after landing. Switch between warm white, multicolour, neon and both lantern sizes. Open and close pause quickly between throws in Midtown. Record both UE4SS versions and retain both logs if a crash recurs.

The [earlier test report and two-PC checklist](docs/release-testing.md) covers the tutorial and save recovery.

We will work through these in order. Tick each item after testing it with a host and guest.

- [ ] **1. Start game** — Make sure a guest who joined the lobby loads in when the host presses Start. Test fresh games, resumed saves and rejoining after a crash.
- [ ] **2. Ghost rooms** — Remove disconnected hosts from the relay’s public list promptly. Restart the host’s game and check that the old room disappears without a two-minute wait.
- [ ] **3. Movement and interactions** — Sync jump and landing animations, trampoline bounces, Bean’s NPC interactions and the sway of held and thrown lights.
- [ ] **4. Multiplayer menus** — Space buttons further apart, clarify labels and make primary, secondary and destructive actions easy to tell apart.
- [ ] **5. Menu transitions** — Hide mod buttons with the game’s own buttons as soon as multiplayer starts.
- [ ] **6. Decoration coverage** — Test every item from both PCs, especially neon lights, ornaments and tinsel. Check held models, placement, removal and how strands look after map travel.
- [ ] **7. Full playthrough** — Play together from the intro to the ending. Check Chuck’s dialogue, shop cutscenes, map unlocks and save recovery. Check Steam names and the nametag toggle. Verify solo saves stay separate.
- [ ] **8. Bug fixes** — Prioritise crashes, lost progress and blocked gameplay, then retest fixes on both PCs.
- [ ] **9. Debug cleanup** — Remove player-facing debug text and unnecessary logs. Keep multiplayer working when cleaning up the `luttnet_in.txt` and `luttnet_out.txt` transport files.
- [ ] **10. In-game exploits** — Prevent unintended flying and freecam while preserving normal jumps, trampoline launches and cutscene cameras.

---

## 💬 Community & Support

Got feedback, bug reports, or questions?

- 🐛 **Bug reports & ideas:** [Open an issue](../../issues) on this repository.
- 📢 **Updates:** Keep an eye on this repository for new releases.

## 📝 License

MIT LICENSE 

---

Developed by **ShadowCanvas** & **Ctr1_sOftw4re**.
