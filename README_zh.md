# wlua

[![Build](https://github.com/hanxi/wlua/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/hanxi/wlua/actions/workflows/test.yml)
[![GitHub release](https://img.shields.io/github/release/hanxi/wlua.svg)](https://github.com/hanxi/wlua/releases/latest)
[![License](https://img.shields.io/github/license/hanxi/wlua.svg)](LICENSE)

[English](README.md)

wlua 是基于 [Skynet](https://github.com/cloudwu/skynet) 的 Lua Web 框架，提供 HTTP 路由、路由分组、中间件，以及处理 JSON、Cookie 和静态文件的接口。

## 安装

wlua 使用固定版本的 [Skynet 子模块](https://github.com/cloudwu/skynet/tree/a2c00da0ac206cbcc11793fd0e8fd7ea459aa70f)内置的 Lua 5.5.1。在 Linux 上需要安装 Git、C 工具链、Make、Autoconf 和 OpenSSL 开发头文件。构建时使用 Skynet 的 Lua 头文件编译自带的 C 模块。升级前，请用 Lua 5.5 重新编译应用自己的 Lua C 模块。

```sh
git clone https://github.com/hanxi/wlua.git
cd wlua
sudo make install
```

默认值为 `WLUA_HOME=/usr/local/wlua` 和 `WLUA_BIN=/usr/local/bin/wlua`。可以通过这两个 Make 变量自定义安装路径，并将 `wlua` 命令所在目录加入 `PATH`。

```sh
make install WLUA_HOME=/usr/local/wlua WLUA_BIN=/usr/local/bin/wlua
```

## 快速开始

创建应用并发送请求。脚手架默认监听 `8081` 端口，返回 `Hello wlua!`。

```sh
wlua new wlua_demo
cd wlua_demo
wlua start
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8081/
wlua stop
```

脚手架中的 `app/main.lua` 注册路由并启动 HTTP agent。`wlua:default()` 自带日志中间件。应用配置位于 `conf/wlua.conf`。

```lua
local wlua = require "wlua"
local app = wlua:default()

app:get("/", function(c)
    c:send("Hello wlua!")
end)

app:run()
```

路由使用 [lua-rax](3rd/lua-rax)。例如，`/users/:id` 会把捕获的路径段放在 `c.params.id` 中。通配符写法和匹配顺序见 [lua-rax 路由规则](https://github.com/hanxi/lua-rax/blob/main/README.md)。

## 示例

在 wlua 仓库根目录初始化 [examples](examples) 子模块，然后运行 hello 应用。

```sh
git submodule update --init examples
cd examples/hello
wlua start
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8081/
wlua stop
```

每个示例都监听 `127.0.0.1:8081`，请逐个运行。如果使用了自定义安装路径，请在启动示例前将 `WLUA_DIR` 导出为安装时的 `WLUA_HOME` 值。

| 目录 | 内容 |
| --- | --- |
| `hello` | 最小应用、重载与停止 |
| `methods` | GET、POST、PUT、PATCH、DELETE、HEAD 和 OPTIONS |
| `request` | 路径与查询参数、URL 编码表单、JSON 和文件上传 |
| `routing` | 无默认中间件的应用、路由分组与自定义中间件 |
| `files` | 静态路由与文件响应 |
| `cookies` | 设置与读取 Cookie |
| `skynet` | 原生 Skynet 服务与周期定时任务 |

示例指南提供源码入口和可运行的 `curl` 命令。[简体中文](https://github.com/hanxi/wlua-examples/blob/main/README_zh.md) · [English](https://github.com/hanxi/wlua-examples/blob/main/README.md)

维护者可在 wlua 仓库根目录执行以下命令更新示例，核对新版本后在 wlua 提交更新后的 `examples` 引用。

```sh
git submodule update --remote examples
git add examples
```

## 测试

安装 Luacheck 后运行 `make check`。安装 curl 后运行 `make test`，检查 Lua 5.5 语法、执行 wlua 和 lua-rax 测试，并通过 HTTP 验证安装后的 wlua 应用。每个 `tests/*.test.lua` 文件都在独立进程中使用 Skynet 自带的 Lua 解释器运行。[测试工作流](.github/workflows/test.yml)

## 相关项目

- [wlua-demo](https://github.com/hanxi/wlua-demo)
- [Docker Compose 示例](https://github.com/hanxi/docker-compose-wlua)
- [wlua 博客文章](http://blog.hanxi.cc/p/74/)
- [skynet-admin](https://github.com/hanxi/skynet-admin)
