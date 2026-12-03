#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/wlua-smoke.XXXXXX")
port=${WLUA_TEST_PORT:-18081}
server_pid=

cleanup() {
    local status=$?
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    if (( status != 0 )); then
        cat "$work_dir/install.log" "$work_dir/server.log" "$work_dir/app/log/wlua.log" 2>/dev/null || true
    fi
    rm -r -- "$work_dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$work_dir/bin"
bash install.sh "$work_dir/bin/wlua" "$work_dir/wlua" >"$work_dir/install.log" 2>&1
cd "$work_dir"
bin/wlua new app
cd app

cat >>conf/wlua.conf <<EOF
daemon = nil
wlua_app_http_host = "127.0.0.1"
wlua_app_http_port = $port
EOF

cat >app/main.lua <<'LUA'
assert(_VERSION == "Lua 5.5", _VERSION)
local wlua = require "wlua"
local app = wlua:default()

app:get("/", function(c)
    c:send("Hello wlua!")
end)

app:post("/echo/:id", function(c)
    c:send_json({ result = c.params.id .. ":" .. c.req.body.value .. ":" .. c.req.query.name })
end)

app:run()
LUA

bash -c '
    . ./.env
    mkdir -p "$WLUA_APP_RUN_DIR" "$WLUA_APP_LOG_DIR"
    exec "$WLUA_DIR/skynet/skynet" "$WLUA_DIR/conf/wlua.conf"
' ./start.sh >"$work_dir/server.log" 2>&1 &
server_pid=$!
base_url="http://127.0.0.1:$port"

for attempt in {1..50}; do
    kill -0 "$server_pid"
    if body=$(curl --fail --silent --max-time 1 "$base_url/") && [[ "$body" == 'Hello wlua!' ]]; then
        break
    fi
    sleep 0.1
done
[[ "$body" == 'Hello wlua!' ]]

response=$(curl --fail --silent --show-error --max-time 5 \
    -H 'Content-Type: application/json' -d '{"value":"json"}' "$base_url/echo/42?name=first&name=last")
[[ "$response" == '{"result":"42:json:last"}' ]]
response=$(curl --fail --silent --show-error --max-time 5 \
    -d 'value=first&value=last+value' "$base_url/echo/7?name=query")
[[ "$response" == '{"result":"7:last value:query"}' ]]
status=$(curl --silent --show-error --max-time 5 -o /dev/null -w '%{http_code}' "$base_url/missing")
[[ "$status" == 404 ]]
echo 'Skynet Lua 5.5 HTTP smoke test passed'
