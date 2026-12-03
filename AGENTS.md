# Repository Guidelines

## Project Structure

wlua is a Lua web framework built on Skynet. The public API lives in `lualib/wlua.lua`, with routing, request handling, responses, and cookies in `lualib/wlua/`. Shared helpers and bundled middleware live in `lualib/util/` and `lualib/middleware/`. Skynet startup and logging services live in `service/`, and framework defaults and module paths live in `conf/`.

The root `wlua_cli.lua` CLI runs under Skynet’s bundled Lua and scaffolds apps from `templates/app/`. The scaffold includes an example route in `templates/app/app/main.lua` and app-specific settings in `templates/app/conf/wlua.conf`. The default static asset path is `static/` under the application directory. Skynet, lua-cjson, and lua-rax are Git submodules under `skynet/` and `3rd/`.

## Build and Development

- `make 3rd` initializes the submodules and builds Skynet and the native Lua modules. On Linux, install a C toolchain, Autoconf, and OpenSSL development headers.
- `make` builds the dependencies and runs lint. `make check` runs Luacheck on project Lua files and excludes the dependency directories.
- For Windows x64, run `make windows-install` on Debian 13 with `gcc-mingw-w64-x86-64` to stage the portable bundle. Run the staged `bin/wlua.cmd` from PowerShell or Command Prompt.
- On Linux, `make install` builds and installs the framework and CLI. Set `WLUA_HOME` and `WLUA_BIN` to choose installation paths, and ensure the CLI directory is on your `PATH`.

## Coding Style

Use four spaces for Lua indentation and follow adjacent code for spacing and quoting. Use lowercase module filenames and `snake_case` for local names and methods, such as `add_route`. Preserve colon syntax for methods that take `self`. Use tabs for Makefile recipes.

## Testing

Run `make check` and `make test`, as GitHub Actions does. The tests use the Lua 5.5 runtime bundled with Skynet, run the lua-rax suite, and exercise an installed wlua app over HTTP with curl. To verify app-specific changes, run `wlua new hello_app`, enter `hello_app/`, and run `wlua start`. Use `curl -i http://localhost:8081/` to check for HTTP 200. Run `wlua stop` when finished.

## Commits and Pull Requests

Use short, descriptive commit subjects, following examples such as `update lua-rax`. Reference issue numbers when relevant. In the pull request, explain the change, link related issues, and list the lint and runtime checks you ran. Include reproduction steps for bug fixes.
