#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $EUID != 0 ]]; then echo 'Run sudo bash install.sh on the Pi.' >&2; exit 1; fi
apt-get update
apt-get install -y python3-venv caddy
python3 -c 'import sys; assert sys.version_info >= (3, 9), "Python 3.9+ required"'
if ! id luttnet >/dev/null 2>&1; then
    useradd --system --user-group --no-create-home --shell /usr/sbin/nologin luttnet
fi
dir=/opt/luttnet
install -d -m 755 "$dir"
python3 -m venv "$dir/venv"
"$dir/venv/bin/python" -m pip install -r requirements.txt
"$dir/venv/bin/python" -B -m unittest -v test_memory test_relay

# Preserve existing sites and operator settings. Validate before enabling.
conf=/etc/caddy/Caddyfile
site=/etc/caddy/luttnet.site
candidate=$(mktemp /etc/caddy/luttnet-check.XXXXXX)
trap 'rm -f "$candidate"' EXIT
if [[ ! -f $site ]]; then install -m 644 Caddyfile "$site"; fi
cat "$conf" > "$candidate"
if ! grep -Fxq "import $site" "$candidate"; then
    printf '\nimport %s\n' "$site" >> "$candidate"
fi
caddy validate --config "$candidate" --adapter caddyfile
if ! cmp -s "$candidate" "$conf"; then
    cp -p "$conf" "$conf.before-luttnet.$(date +%s)"
    install -m 644 "$candidate" "$conf"
fi
if [[ ! -f $dir/config.json ]]; then install -m 644 config.json "$dir"; fi
install -m 644 server.py "$dir"
install -m 644 luttnet.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable luttnet caddy
systemctl restart luttnet
systemctl reload-or-restart caddy
systemctl is-active luttnet caddy
