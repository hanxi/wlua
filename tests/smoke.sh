#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
repo_root=$PWD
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
wlua_max_request_body_size = 64
EOF

cp "$repo_root/tests/smoke_app.lua" app/main.lua
mkdir -p static
printf 'sample asset\n' >static/example.txt

bash -c '
    . ./.env
    mkdir -p "$WLUA_APP_RUN_DIR" "$WLUA_APP_LOG_DIR"
    exec "$WLUA_DIR/skynet/skynet" "$WLUA_DIR/conf/wlua.conf"
' ./start.sh >"$work_dir/server.log" 2>&1 &
server_pid=$!
base_url="http://127.0.0.1:$port"
body=

for attempt in {1..50}; do
    kill -0 "$server_pid"
    if body=$(curl --fail --silent --max-time 1 "$base_url/") && [[ "$body" == 'Hello wlua!' ]]; then
        break
    fi
    sleep 0.1
done
[[ "$body" == 'Hello wlua!' ]]

request() {
    curl --silent --show-error --max-time 5 "$@"
}

response=$(request --fail \
    -H 'Content-Type: application/json' -d '{"value":"json"}' "$base_url/echo/42?name=first&name=last")
[[ "$response" == '{"result":"42:json:last"}' ]]
response=$(request --fail \
    -d 'value=first&value=last+value' "$base_url/echo/7?name=query")
[[ "$response" == '{"result":"7:last value:query"}' ]]
status=$(request --output "$work_dir/body" --write-out '%{http_code}' "$base_url/missing")
[[ "$status" == 404 && "$(cat "$work_dir/body")" == '404 page not found' ]]

request --fail --dump-header "$work_dir/headers" --output /dev/null "$base_url/cookies"
cookies=$(tr -d '\r' <"$work_dir/headers" | awk 'tolower($1) == "set-cookie:" { print $2 }')
[[ "$cookies" == $'one=1\ntwo=2\nthree=3' ]]

response=$(request --fail "$base_url/api/items/42")
[[ "$response" == 'before,first,second,42,after' ]]
response=$(request --fail "$base_url/api/blocked")
[[ "$response" == 'before,first,second,after' ]]

response=$(request --fail "$base_url/files/example.txt")
[[ "$response" == 'sample asset' ]]
response=$(request --fail --ignore-content-length "$base_url/files/recovered")
[[ "$response" == 'recovered asset' ]]
status=$(request --dump-header "$work_dir/headers" \
    --output "$work_dir/body" --write-out '%{http_code}' "$base_url/files/missing.txt")
[[ "$status" == 404 && "$(cat "$work_dir/body")" == 'custom 404' ]]
middleware_calls=$(tr -d '\r' <"$work_dir/headers" | awk 'tolower($1) == "x-middleware-calls:" { print $2 }')
[[ "$middleware_calls" == 1 ]]
status=$(request --output "$work_dir/body" \
    --write-out '%{http_code}' "$base_url/custom-missing")
[[ "$status" == 404 && "$(cat "$work_dir/body")" == 'custom 404' ]]

# Read until close so unexpected body bytes are visible even for HEAD.
request --fail --request HEAD --ignore-content-length \
    --dump-header "$work_dir/headers" --output "$work_dir/body" "$base_url/asset.txt"
[[ ! -s "$work_dir/body" ]]
content_length=$(tr -d '\r' <"$work_dir/headers" | awk 'tolower($1) == "content-length:" { print $2 }')
[[ "$content_length" == 13 ]]

status=$(request --output /dev/null --write-out '%{http_code}' \
    -H 'Content-Type: application/json' -d '{' "$base_url/echo/42?name=query")
[[ "$status" == 400 ]]
printf -v oversized '%065d' 0
status=$(request --output /dev/null --write-out '%{http_code}' \
    -d "$oversized" "$base_url/echo/42?name=query")
[[ "$status" == 413 ]]
echo 'Skynet Lua 5.5 HTTP smoke test passed'
