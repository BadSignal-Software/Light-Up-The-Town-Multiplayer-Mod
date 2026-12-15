#!/usr/bin/env bash
# In-place upgrade for an installed relay. Leaves Caddy, certificates and config intact.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $EUID != 0 ]]; then echo "Run sudo bash update.sh"; exit 1; fi
dir=/opt/luttnet
python="$dir/venv/bin/python"
if [[ ! -x "$python" || ! -f "$dir/server.py" || ! -f "$dir/config.json" ]]; then
    echo "Existing installation missing. See README.md for first installation."
    exit 1
fi
"$python" -B -m unittest -v test_memory test_relay
"$python" -B - <<'PY'
import json
from server import Relay
with open('/opt/luttnet/config.json') as f:
    cfg = json.load(f)
cfg.pop('port')
Relay(**cfg)
PY
backup="$dir/server.py.before-$(date +%Y%m%d-%H%M%S)"
cp -p "$dir/server.py" "$backup"
install -m 644 server.py "$dir/server.py.new"
mv "$dir/server.py.new" "$dir/server.py"
if systemctl restart luttnet && sleep 3 && systemctl is-active --quiet luttnet; then
    echo "Relay running. Previous server saved at $backup"
else
    echo "Start failed. Restoring previous server."
    cp -p "$backup" "$dir/server.py"
    systemctl restart luttnet
    exit 1
fi
