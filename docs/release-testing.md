# LUTTNet 0.0.35 test report

**Candidate for two-PC testing. Gameplay sign-off is pending.**

The reported failure was a complete guest hang when the host finished the house tutorial with Chuck. Both logs identify 0.0.33. The guest log ends shortly after the pause menu appeared. The host sent the ending sequence for about 37 seconds. The guest sent no corresponding ending clock. The logs contain no native stack trace identifying the blocked call.

The guest now schedules the ending outside the decoration tick. It checks the current pawn, menu, room and host clock, lets the cinematic manager start the shot, and waits for local playback before scheduling the voices. A dormant player cannot be started directly for this scene. The mod adds no movement lock for this shot.

## Checks completed

| Coverage | Result | Limits |
| --- | --- | --- |
| Windows PowerShell helper | Four start orders passed for fresh and resumed worlds with either side ready first | Simulated transport and saves |
| Two Windows helpers and a local WebSocket relay | Passed fresh start with an empty folder, two-way traffic, guest process loss and reconnect, delayed checkpoint, backup, host loss, private promotion, disband and resume with a wrong-world export before the correct one | Same PC, synthetic profiles, Steam names substituted, no Unreal processes |
| Relay | 14 checks passed across sockets and in-memory handlers, including public room expiry, admission, permissions, old tickets and host migration | No public endpoint or Pi deployment |
| Lua | 13 scripts passed with simulated game objects, including Chuck while paused, duplicate scene clocks, disconnect, late save replies, nametag preference, possession changes, landing and rebounds | No actual rendering, sound, physics, Steam sign-in or save files |
| Additional local replay | Recorded barn and garage traffic, 12 light releases, cable settling, deletion, throw queue, first map input, proximity dialogue and opening timing checks passed | Local fixtures. No two-PC latency measurements |

Run each Lua file in `tests` from the repository root in a separate Lua 5.3+ process. Run `tests/test_start.ps1` in Windows PowerShell 5.1. With the packages in `RelayServer/requirements.txt` installed, run `python -m unittest discover -s RelayServer` and `python tests/room_loopback.py` on Windows. The loopback test creates disposable folders and launches its own helpers.

## Before the external test

- Install the same candidate on both PCs. Verify **loaded v0.0.35** in each fresh UE4SS log. An injector update from an older branch can replace a manual install.
- Use the matching relay revision to test 12-second stale-host expiry and private host migration. Restarting a relay interrupts rooms. Schedule the update between sessions.
- Keep Save Manager 1.4 enabled. With both games closed, back up each PC's SaveGames directory. Use disposable multiplayer slots. Record the solo slot, map, balance and a recognisable decoration before starting.
- A resumed world needs a matching guest multiplayer profile. Missing profiles must fail safely. A backup cannot restore edits the game never saved.

## Two-PC checks still open

1. Start private and public rooms, including a leading-zero code. Try a fresh slot, a resumed slot, host alone followed by a late guest, and a slow guest. Verify both displays, Steam names, tags on and off, the roster, menu fades and every confirmation dialog.
2. Play the opening drive and barn without skipping. Check voices and music against the picture on each PC. The host confirms Done. Both players should regain control and see the same garage state.
3. At the end of the house tutorial, keep the guest near Chuck with the pause menu open. Have the host finish with Chuck, then unpause the guest. Repeat with the guest moving and with the guest far away. Both games should stay responsive, play one scene and both voices, and follow the host's first map choice. Only the host should interact with Chuck.
4. Continue through every shop, ordinary NPC, unlock and the ending. Test nearby and distant listeners, Bean lines, costumes, purchases, coins and shared progress. Compare both screens after each transition.
5. With each PC taking a turn, walk, sprint, jump, land and chain trampoline bounces. Test a wardrobe visit, pause, cinematic, and travel to Yellowwood Drive. Check for free camera, flying, a stuck pawn or a name floating without its player. The movement guard covers LUTTNet's own proxy. Independent console or camera mods are outside this check.
6. Test every unlocked decoration in both directions. Start with neon, ornaments and tinsel. For each variant, check both hands, sway, throw, move, rotate, scale, swap, attach, detach and delete. Compare bulb positions, cable sag, colours and parent attachments after travel away and back, then after a save and rejoin.
7. Save and leave, restart, then interrupt the guest and host separately during loading and play. Check the public list, the new host's privacy, stale room codes, rejoin and restored progress. Return to each solo slot and compare it with the baseline. Stop testing if either solo world changes unexpectedly.

If a hang recurs, preserve both UE4SS logs and record the time, guest menu state and last visible dialogue. A native hang dump would help locate an engine stall. Keep logs, dumps, room traffic and saves private. The room helper clears the transport files at disconnect and starts the next session with a fresh identifier.

