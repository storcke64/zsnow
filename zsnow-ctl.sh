#!/usr/bin/env bash
# ZSnoW profile supervisor: applies ~/.config/zsnow/profile.json to the Wayland zsnow binary
set -euo pipefail

CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/zsnow"
PROFILE="$CFG_DIR/profile.json"
PIDFILE="$CFG_DIR/zsnow.pid"
ZSNOW_BIN="${ZSNOW_BIN:-zsnow}"

# If invoked inside a Flatpak sandbox and flatpak-spawn is available, run on the host
# so PID tracking and Wayland layer-shell lifetime survive GUI close.
if [ -f "/.flatpak-info" ] && command -v flatpak-spawn >/dev/null 2>&1; then
  exec flatpak-spawn --host env "ZSNOW_BIN=${ZSNOW_BIN}" /app/bin/zsnow-ctl "$@"
fi

mkdir -p "$CFG_DIR"

stop_zsnow() {
  if [ -f "$PIDFILE" ]; then
    old_pid="$(cat "$PIDFILE" || true)"
    if [ -n "${old_pid:-}" ] && kill -0 "$old_pid" 2>/dev/null; then
      kill "$old_pid" 2>/dev/null || true
      wait "$old_pid" 2>/dev/null || true
    fi
    rm -f "$PIDFILE"
  fi
}

case "${1:-apply}" in
  stop)
    stop_zsnow
    exit 0
    ;;
  apply)
    if [ ! -f "$PROFILE" ]; then
      echo "Missing profile: $PROFILE" >&2
      exit 1
    fi
    mapfile -t vals < <(python3 - "$PROFILE" <<'PY'
import json, re, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    d = json.load(f)
ptype = d.get("type", "snow")
if ptype not in ("snow", "rain"):
    ptype = "snow"
layer = d.get("layer", "background")
if layer not in ("background", "bottom", "top", "overlay"):
    layer = "background"
particles = max(0, int(d.get("particles", 200)))
speed = float(d.get("speed", 1.0))
if not (speed > 0):
    speed = 1.0
scale = max(1, int(d.get("scale", 1)))
color = re.sub(r"[^0-9A-Fa-f]", "", str(d.get("color", "FFFFFF"))).upper()[:6].ljust(6, "F")
ignore = str(d.get("ignore", "")).strip()
for v in (ptype, layer, str(particles), f"{speed:.2f}", str(scale), color, ignore):
    print(v)
PY
)
    ptype="${vals[0]}"
    layer="${vals[1]}"
    particles="${vals[2]}"
    speed="${vals[3]}"
    scale="${vals[4]}"
    color="${vals[5]}"
    ignore="${vals[6]}"

    stop_zsnow
    args=(
      --type "$ptype"
      --layer "$layer"
      --particles "$particles"
      --speed "$speed"
      --scale "$scale"
      --color "$color"
    )
    if [ -n "$ignore" ]; then
      args+=(--ignore "$ignore")
    fi

    if command -v "$ZSNOW_BIN" >/dev/null 2>&1; then
      nohup "$ZSNOW_BIN" "${args[@]}" >/dev/null 2>&1 &
    elif flatpak info io.github.storcke64.zsnow >/dev/null 2>&1; then
      nohup flatpak run --command=zsnow io.github.storcke64.zsnow "${args[@]}" >/dev/null 2>&1 &
    else
      echo "Could not find zsnow binary or Flatpak app." >&2
      exit 1
    fi
    echo $! > "$PIDFILE"
    ;;
  *)
    echo "Usage: $0 {apply|stop}" >&2
    exit 2
    ;;
esac