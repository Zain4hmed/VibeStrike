set -eu
godot --headless --audio-driver Dummy --main-pack web/index.pck -- --server --internet --port=9082 &
game=$!
caddy run --config /app/Caddyfile --adapter caddyfile &
proxy=$!
trap 'kill "$game" "$proxy" 2>/dev/null || true' EXIT
wait -n "$game" "$proxy"
exit 1
