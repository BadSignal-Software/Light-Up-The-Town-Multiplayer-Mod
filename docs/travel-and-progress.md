# Multiplayer travel and shared progress

## Yellowwood Drive camera report, 13 December 2026

On v0.10.12 the joining player travelled through the tutorial to Yellowwood Drive. Their outgoing position records ended while acknowledgements continued. The client removed a timed-out proxy at 21:01:45, processed multiple decoration deletes at 21:02:01, and spawned another proxy at 21:02:07. Incoming traffic continued past 21:03. The Lua registry error at 21:05:55 is too late to establish causation.

The old proxy spawn path destroyed any controller returned by the remote character. There was no local pawn readiness check. Loss of possession during level startup fits the missing outgoing positions, but the old logs did not record controller ownership. An unfinished intro camera is another possibility. Keep this reproduction for later camera work. No secret menu is included.

## Testing this branch

Use disposable copies of both saves. Install the full MultiplayerMod/scripts folder on both machines. Keep the existing bridge. Both peers need the WORLD handshake. Play on the same map and let the local pawn settle for three seconds. Check the two world names in UE4SS.log. Travel separately, then together through the tutorial and Yellowwood Drive. Check both players can move and send P records after every transition.

This build pools unique coin IDs, with spent IDs overriding available IDs. It adds unlocks to the active user save in memory. The game can persist them on autosave. It does not replace the save file or copy story flags, equipped outfits or colour selections. Progress exchanges pause on different maps. Disconnect before switching save slots.

Run `lua tests/shared_progress.lua` from the repository root. Check one pickup on each side, near-simultaneous pickup of the same coin, a purchase, reconnect and reload. Check the pickup disappears, the wallet updates and the same purchase is available on both peers. The mock test does not establish live UI refresh or simultaneous purchase arbitration. Clothing needs a live purchase test to confirm the ownership field. Check the log for progress warnings.
