# wlua

[![Build](https://github.com/hanxi/wlua/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/hanxi/wlua/actions/workflows/test.yml)
[![GitHub release](https://img.shields.io/github/release/hanxi/wlua.svg)](https://github.com/hanxi/wlua/releases/latest)
[![License](https://img.shields.io/github/license/hanxi/wlua.svg)](LICENSE)

[简体中文](README_zh.md)

wlua is a Lua web framework built on [Skynet](https://github.com/cloudwu/skynet). It provides HTTP routing, route groups, middleware, and helpers for JSON, cookies, and static files.

## Installation

### Linux

wlua uses Lua 5.5.1 from the pinned [Skynet submodule](https://github.com/cloudwu/skynet/tree/a2c00da0ac206cbcc11793fd0e8fd7ea459aa70f). On Linux, install Git, a C toolchain, Make, Autoconf, and the OpenSSL development headers. The build uses Skynet's Lua headers for the bundled C modules. Rebuild any Lua C modules in your application for Lua 5.5 before upgrading.

```sh
git clone https://github.com/hanxi/wlua.git
cd wlua
sudo make install
```

The defaults are `WLUA_HOME=/usr/local/wlua` and `WLUA_BIN=/usr/local/bin/wlua`. Set these Make variables to use custom paths, and put the directory containing the `wlua` command on your `PATH`.

```sh
make install WLUA_HOME=/usr/local/wlua WLUA_BIN=/usr/local/bin/wlua
```

Use the same installation paths with `make uninstall` to remove the launcher and installed files. An installation from the old Bash CLI has no file manifest. Stop its applications using the old CLI, then install into a fresh directory and use a new launcher path or remove the old launcher first.

### Windows x64

Download `wlua-windows-x64.zip` from [Releases](https://github.com/hanxi/wlua/releases), extract it, and add the extracted `bin` directory to your user `PATH`. Open a new PowerShell or Command Prompt and run `wlua version`. The bundle includes Skynet and its Lua 5.5 interpreter. Windows supports HTTP.

The `wlua` command runs `wlua_cli.lua` with Skynet’s Lua interpreter.

To build the bundle contents yourself, install `git`, `make`, and `mingw-w64-ucrt-x86_64-gcc` in MSYS2 UCRT64, then run `make windows-install` in a clean Windows checkout. The result is in `dist/wlua`. Use a separate checkout from any Linux build. To uninstall, remove the extracted `bin` from `PATH` and delete the extracted bundle.

## Quick start

Generate an app and send it a request. The scaffold listens on port `8081` and returns `Hello wlua!`.

```sh
wlua new hello_app
cd hello_app
wlua start
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8081/
wlua stop
```

The scaffold's `app/main.lua` registers a route and starts an HTTP agent. `wlua:default()` includes logging middleware. App settings live in `conf/wlua.conf`.

```lua
local wlua = require "wlua"
local app = wlua:default()

app:get("/", function(c)
    c:send("Hello wlua!")
end)

app:run()
```

Routes use [lua-rax](3rd/lua-rax). A route like `/users/:id` captures a path segment in `c.params.id`. See the [lua-rax routing rules](https://github.com/hanxi/lua-rax/blob/main/README_en.md) for wildcard syntax and matching order.

The same commands work in PowerShell. Use `curl.exe http://127.0.0.1:8081/` to send the request on Windows.

| Command | Behavior |
| --- | --- |
| `wlua start` | Start in the background and wait for the server to listen. |
| `wlua start --foreground` | Keep the server attached to the terminal. |
| `wlua status` | Show the current state and return a nonzero exit code when stopped. |
| `wlua reload` | Replace the app agents with the current code. |
| `wlua restart` | Stop and start the server to apply configuration changes. |
| `wlua stop` | Stop the server and wait for it to exit. |
| `wlua cutlog` | Archive `log/wlua.log` and reopen the log. |
| `wlua kill` | Force-stop the verified server process. Linux requires pidfd support. |

Run server commands from a directory with `conf/wlua.conf`. Startup errors go to `log/server.log` or the foreground terminal. Runtime logs go to `log/wlua.log`. To migrate an existing app, stop its old process first and use the new CLI in the same app directory. Keep the existing application files and configuration.
On Windows, if Skynet hangs after acknowledging a stop request, wlua verifies the process identity and finishes shutting it down.

## Examples

From the wlua repository root, initialize the [examples](examples) submodule and run the hello app.

```sh
git submodule update --init examples
cd examples/hello
wlua start
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8081/
wlua stop
```

Each example listens on `127.0.0.1:8081`. Run one at a time.

| Directory | Topics |
| --- | --- |
| `hello` | Minimal app, reload, and stop |
| `methods` | GET, POST, PUT, PATCH, DELETE, HEAD, and OPTIONS |
| `request` | Path and query parameters, URL-encoded forms, JSON, and file uploads |
| `routing` | An app without default middleware, route groups, and custom middleware |
| `files` | Static routes and file responses |
| `cookies` | Setting and reading a cookie |
| `skynet` | A native Skynet service and a periodic timer |

The example guides include the source and `curl` commands. [English](https://github.com/hanxi/wlua-examples/blob/c1724ad43ae687542081ed780cf5177483a9365e/README.md) · [简体中文](https://github.com/hanxi/wlua-examples/blob/c1724ad43ae687542081ed780cf5177483a9365e/README_zh.md)

To adopt a newer revision, run the following from the wlua repository root. Review the new revision, then commit the updated `examples` reference in wlua.

```sh
git submodule update --remote examples
git add examples
```

## Tests

Install Luacheck and run `make check`. With curl installed, run `make test` to check Lua 5.5 syntax, run the wlua and lua-rax tests, and exercise an installed wlua app over HTTP. Each `tests/*.test.lua` file runs in a separate process using Skynet's Lua interpreter. The Windows job tests the extracted bundle from native PowerShell and Command Prompt. [Test workflow](.github/workflows/test.yml)

## Related projects

- [wlua-demo](https://github.com/hanxi/wlua-demo)
- [Docker Compose example](https://github.com/hanxi/docker-compose-wlua)
- [wlua blog post](http://blog.hanxi.cc/p/74/)
- [skynet-admin](https://github.com/hanxi/skynet-admin)
