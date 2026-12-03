# wlua

[![Build](https://github.com/hanxi/wlua/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/hanxi/wlua/actions/workflows/test.yml)
[![GitHub release](https://img.shields.io/github/release/hanxi/wlua.svg)](https://github.com/hanxi/wlua/releases/latest)
[![License](https://img.shields.io/github/license/hanxi/wlua.svg)](LICENSE)

[简体中文](README_zh.md)

wlua is a Lua web framework built on [Skynet](https://github.com/cloudwu/skynet). It provides HTTP routing, route groups, middleware, and helpers for JSON, cookies, and static files.

## Installation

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

## Quick start

Generate an app and send it a request. The scaffold listens on port `8081` and returns `Hello wlua!`.

```sh
wlua new wlua_demo
cd wlua_demo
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

## Examples

From the wlua repository root, initialize the [examples](examples) submodule and run the hello app.

```sh
git submodule update --init examples
cd examples/hello
wlua start
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8081/
wlua stop
```

Each example listens on `127.0.0.1:8081`. Run one at a time. If you used a custom installation path, export `WLUA_DIR` with the value you used for `WLUA_HOME` before starting an example.

| Directory | Topics |
| --- | --- |
| `hello` | Minimal app, reload, and stop |
| `methods` | GET, POST, PUT, PATCH, DELETE, HEAD, and OPTIONS |
| `request` | Path and query parameters, URL-encoded forms, JSON, and file uploads |
| `routing` | An app without default middleware, route groups, and custom middleware |
| `files` | Static routes and file responses |
| `cookies` | Setting and reading a cookie |
| `skynet` | A native Skynet service and a periodic timer |

The example guides include the source and `curl` commands. [English](https://github.com/hanxi/wlua-examples/blob/main/README.md) · [简体中文](https://github.com/hanxi/wlua-examples/blob/main/README_zh.md)

To adopt a newer revision, run the following from the wlua repository root. Review the new revision, then commit the updated `examples` reference in wlua.

```sh
git submodule update --remote examples
git add examples
```

## Tests

Install Luacheck and run `make check`. With curl installed, run `make test` to check Lua 5.5 syntax, run the wlua and lua-rax tests, and exercise an installed wlua app over HTTP. Each `tests/*.test.lua` file runs in a separate process using Skynet's Lua interpreter. [Test workflow](.github/workflows/test.yml)

## Related projects

- [wlua-demo](https://github.com/hanxi/wlua-demo)
- [Docker Compose example](https://github.com/hanxi/docker-compose-wlua)
- [wlua blog post](http://blog.hanxi.cc/p/74/)
- [skynet-admin](https://github.com/hanxi/skynet-admin)
