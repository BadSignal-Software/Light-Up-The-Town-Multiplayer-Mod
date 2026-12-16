# Run the room relay on Raspberry Pi OS

Only the relay operator needs this page. Players use **Multiplayer** in the game. This setup targets Raspberry Pi OS Bookworm or newer with systemd and the distro packages for Caddy and Python 3.

## Network setup

1. Reserve a LAN address for the Pi in your router's DHCP settings. Keep DuckDNS updating `luttnet.duckdns.org` to your home network's public IP. Keep the DuckDNS token private. The mod and relay only need the hostname.
2. Forward TCP **8443** to **443** on the Pi for game traffic and TCP **80** to **80** for certificate issuance and renewal. Allow TCP 443 and 80 on the Pi. Keep 8765 private. Neither gaming PC needs a rule.
3. Check DNS from outside the LAN. Publish IPv6 only if it supports the same external ports. For players at home use router NAT loopback so the 8443 to 443 translation still happens.
4. Caddy uses HTTP-01 validation on port 80 and terminates TLS on 443. It proxies `/rooms` to Python at `127.0.0.1:8765`. Existing installations should replace `disable_http_challenge` with `disable_tlsalpn_challenge` in `/etc/caddy/luttnet.site`, then validate and reload as below.

If another service already uses 443 or Caddy already manages this hostname, integrate the `/rooms` handler into that site's configuration before proceeding. Avoid duplicate sites or forwarding 443 away from a service you need.

## First installation

Copy this entire `RelayServer` directory to the Pi. From inside it, run

```sh
sudo bash install.sh
sudo systemctl status luttnet caddy --no-pager
sudo journalctl -u luttnet -u caddy -n 40 --no-pager
```

The installer runs the handler and loopback WebSocket tests, creates the dedicated `luttnet` account and Python environment, validates an import in `/etc/caddy/Caddyfile`, and enables both services at boot. It saves a dated copy before changing an existing Caddyfile. Check the journal for certificate errors. A browser visiting `https://luttnet.duckdns.org:8443/` should see a 404 with a short relay message after TLS succeeds. Only the in-game WebSocket test verifies the complete route.

## Upgrade an existing Pi

Copy the full updated RelayServer folder over your **source** folder (for example `~/Luttnet`). When nobody is playing, run

```sh
cd ~/Luttnet
sudo bash update.sh
systemctl is-active luttnet caddy
```

This tests both transports, backs up the installed Python server, replaces it and restarts LUTTNet. It leaves the existing Caddy site, certificates, virtual environment and config intact. If the service fails its startup check the script restores the previous server. Use the full installer instead if dependencies have changed.

Both players need LUTTNet 0.0.20 and Save Manager 1.1 for the host-controlled lobby. Protocol 3 lists only compatible rooms and allows public entry without approval. Private requests require approval. The relay keeps older clients in separate rooms with their original rules. Listing is opt-in. The directory returns open room codes and display names. Room bans use the connection IP obtained via Caddy and expire with the room. A guest inherits a playing room when its host disconnects, unless the host disbands it.
 A restart ends active games. Existing `/etc/caddy/luttnet.site` and `/opt/luttnet/config.json` are preserved. Compare them with the shipped examples when updating. After edits, validate and reload Caddy or restart the relay as appropriate.

```sh
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy
sudo systemctl restart luttnet
```

The default ceiling of 50 concurrent rooms is a configuration limit, not a measured capacity. Each room holds two players. Unstarted rooms expire after 10 minutes in a waiting state and pending invitations expire after 45 seconds. The default admission limit is 24 connection attempts per address per minute. Adjust the values in `config.json` if necessary. Keep a matching upstream port in Caddy if you change the Python port.

## Changing an existing relay hostname

Point `luttnet.duckdns.org` at the Pi's public IP first. Edit the site address in `/etc/caddy/luttnet.site` to match the supplied Caddyfile, keeping any custom settings. Run the Caddy validation and reload commands above, then update `room_url.txt` on both PCs and restart the games. Keep both forwarding rules listed above.

## Operation and trust

- Both clients make outbound connections to `wss://luttnet.duckdns.org:8443/rooms`. Use the same `room_url.txt` on both machines. To self-host elsewhere, also change the site name in the Caddyfile. Plain WS is accepted only on loopback for development.
- The relay sees network addresses, display names, codes and game data in memory. Traffic is encrypted between each player and the relay. Rooms disappear on restart. The service logs activity counts each minute. It has no player accounts or save database.
- A six-digit code can be guessed and a display name can be copied. Verify requests with your friend before accepting. Only play with people and a relay operator you trust. The relay checks message types and roles, while game content still comes from the other mod.
- To take the relay offline, run `sudo systemctl disable --now luttnet`. Remove the LUTTNet import from Caddy, validate and reload it, and remove any router rules dedicated to this relay.

## Acceptance test

1. Start with two disposable save slots and matching mod builds. Sign into different Steam profiles and connect one PC from outside the host network. Confirm certificate issuance, six digits including any leading zeros, clipboard copy and a clear bad-code message.
2. Host from the title screen. Decline once, then accept the second request. Confirm both players remain in the lobby. Check the roster, kick and rejoin. Press Start game and check the selected slot loads. Repeat in public mode without an approval prompt. Confirm a new backup on **each** PC before making changes.
3. Open pause on each PC and check the code, roles and pings. Verify the host's decorations arrive, then place a light and travel to another map. Check notifications after closing the panel.
4. Kick the guest and rejoin. Then leave as the guest, end as host, and check that the old room code fails. Check that pause offers settings only when offline. Check repeated pause/resume, a network interruption, a host restart and a new room code.
5. To repeat the automated tests, run `/opt/luttnet/venv/bin/python -B -m unittest -v test_memory test_relay` from this source directory. The repository root also supports `lua tests/test_rooms.lua` with Lua 5.3+ for simulated menus.
