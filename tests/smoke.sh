#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
repo_root=$PWD
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/wlua-smoke.XXXXXX")
port=${WLUA_TEST_PORT:-18081}
cli="$work_dir/bin/wlua"

cleanup() {
    local status=$?
    if [[ -d "$work_dir/app" ]]; then
        (cd "$work_dir/app" && "$cli" stop) >/dev/null 2>&1 || true
    fi
    if (( status != 0 )); then
        cat "$work_dir/install.log" "$work_dir/server.log" "$work_dir/app/log/wlua.log" 2>/dev/null || true
    fi
    rm -r -- "$work_dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

expect_failure() {
    if "$@"; then
        printf 'Expected failure from %s\n' "$*" >&2
        return 1
    fi
}

mkdir -p "$work_dir/bin"
skynet/3rd/lua/lua wlua_cli.lua _install "$work_dir/wlua install" "$cli" >"$work_dir/install.log" 2>&1
cd "$work_dir"
"$cli" new app
expect_failure "$cli" new app
cd app

cat >>conf/wlua.conf <<EOF
wlua_app_http_host = "127.0.0.1"
wlua_app_http_port = $port
wlua_max_request_body_size = 64
EOF

cp "$repo_root/tests/smoke_app.lua" app/main.lua
mkdir -p static
printf 'sample asset\n' >static/example.txt

expect_failure "$cli" status
"$cli" start &
first=$!
"$cli" start &
second=$!
first_status=0
second_status=0
wait "$first" || first_status=$?
wait "$second" || second_status=$?
[[ $((first_status + second_status)) == 1 ]]
"$cli" status
expect_failure "$cli" start
base_url="http://127.0.0.1:$port"
[[ "$(curl --fail --silent --max-time 5 "$base_url/")" == 'Hello wlua!' ]]
(cd "$work_dir" && "$cli" new occupied)
cp conf/wlua.conf "$work_dir/occupied/conf/wlua.conf"
(cd "$work_dir/occupied" && expect_failure "$cli" start && expect_failure "$cli" status)
"$cli" status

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
"$cli" cutlog
compgen -G 'log/wlua.log.*' >/dev/null
"$cli" reload
[[ "$(request --fail "$base_url/")" == 'Hello wlua!' ]]
mv app/main.lua app/main.saved
printf 'this is invalid Lua\n' >app/main.lua
expect_failure "$cli" reload
[[ "$(request --fail "$base_url/")" == 'Hello wlua!' ]]
mv app/main.saved app/main.lua
"$cli" restart
"$cli" kill
expect_failure "$cli" status
"$cli" start
"$cli" stop
expect_failure "$cli" status
expect_failure curl --fail --silent --max-time 1 "$base_url/"
"$cli" start --foreground >"$work_dir/foreground.log" 2>&1 &
foreground=$!
for attempt in {1..50}; do
    if curl --fail --silent --max-time 1 "$base_url/" >/dev/null; then
        break
    fi
    sleep 0.1
done
"$cli" status
kill -TERM "$foreground"
foreground_status=0
wait "$foreground" || foreground_status=$?
[[ "$foreground_status" == 143 ]]
expect_failure "$cli" status
expect_failure curl --fail --silent --max-time 1 "$base_url/"
printf 'user data\n' >"$work_dir/wlua install/user-data"
"$work_dir/wlua install/skynet/3rd/lua/lua" "$work_dir/wlua install/wlua_cli.lua" \
    _uninstall "$work_dir/wlua install" "$cli"
[[ ! -e "$cli" && "$(cat "$work_dir/wlua install/user-data")" == "user data" ]]
echo 'Skynet Lua 5.5 HTTP smoke test passed'
