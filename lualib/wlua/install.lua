local fs = require "wlua.platform"
local native = require "wlua_os"
local control = require "wlua.control"
local M = {}

local manifest_name = "/.wlua-install"
local cli_name = "wlua_cli.lua"

local function collect(source, name, files, filter)
    local path = source .. "/" .. name
    if fs.kind(path) == "directory" then
        for _, entry in ipairs(assert(native.list(path))) do
            collect(source, name .. "/" .. entry, files, filter)
        end
    elseif not filter or name:match(filter) then
        assert(fs.kind(path) == "file", "required install file missing: " .. path)
        files[#files + 1] = name
    end
end

local function manifest(home)
    local entries = {}
    for name in (fs.read(home .. manifest_name) or ""):gmatch("[^\n]+") do
        assert(not name:match("^/") and not name:find("..", 1, true)
            and not name:find("[:\\]"), "invalid install manifest entry")
        entries[name] = true
    end
    return entries
end

local function launcher(home, windows, entry)
    entry = entry or cli_name
    if windows then
        return '@echo off\r\n"%~dp0..\\skynet\\3rd\\lua\\lua.exe" "%~dp0..\\' .. entry .. '" %*\r\n'
    end
    local quoted = "'" .. home:gsub("'", "'\\''") .. "'"
    return '#!/bin/sh\nwlua_home=' .. quoted
        .. '\nexec "$wlua_home/skynet/3rd/lua/lua" "$wlua_home/' .. entry .. '" "$@"\n'
end

local function launcher_path(home, bin, windows)
    return windows and (home .. "/bin/wlua.cmd") or fs.absolute(assert(bin, "missing launcher path"))
end

local function remove_file(home, name)
    local path = home .. "/" .. name
    if fs.kind(path) == "file" then
        assert(os.remove(path))
        local dir = fs.dirname(path)
        while dir ~= home and native.rmdir(dir) do
            dir = fs.dirname(dir)
        end
    end
end

function M.install(source, home, bin, windows)
    home = fs.absolute(home):gsub("/+$", "")
    assert(home ~= "" and not home:match("^%a:$"), "installation requires a dedicated directory")
    bin = launcher_path(home, bin, windows)
    assert(source ~= home, "the installation directory must differ from the source directory")
    local files = {
        cli_name, "LICENSE", "skynet/LICENSE", "skynet/3rd/lua/lua.h",
        "3rd/lua-cjson/LICENSE", "3rd/lua-rax/LICENSE",
    }
    if not windows then
        files[#files + 1] = "skynet/3rd/jemalloc/COPYING"
    end
    for _, dir in ipairs({ "conf", "service", "templates", "lualib", "skynet/lualib", "skynet/service" }) do
        collect(source, dir, files)
    end
    for _, dir in ipairs({ "luaclib", "skynet/luaclib", "skynet/cservice" }) do
        collect(source, dir, files, "%.so$")
    end
    local extension = windows and ".exe" or ""
    for _, program in ipairs({ "skynet/skynet", "skynet/3rd/lua/lua" }) do
        files[#files + 1] = program .. extension
    end
    if windows then
        for _, dll in ipairs({ "skynet/lua54.dll", "skynet/skynet.dll", "skynet/3rd/lua/lua54.dll" }) do
            files[#files + 1] = dll
        end
    end
    table.sort(files)

    for _, name in ipairs(files) do
        assert(fs.kind(source .. "/" .. name) == "file", "required install file missing: " .. name)
    end
    fs.mkdir_p(home)
    local _ <close> = control.acquire(home .. "/.wlua-install.lock", control.timeout)
    local previous = manifest(home)
    local script = launcher(home, windows)
    local bin_kind = fs.kind(bin)
    local current_launcher = bin_kind == "file" and fs.read(bin)
    local previous_launcher = previous.wlua and current_launcher == launcher(home, windows, "wlua")
    assert(not bin_kind or current_launcher == script or previous_launcher, "launcher already exists: " .. bin)
    for _, name in ipairs(files) do
        local path = home .. "/" .. name
        assert(not fs.kind(path) or (previous[name] and fs.kind(path) == "file"),
            "install path already exists: " .. path)
    end
    -- Record ownership before copying so an interrupted install can be retried.
    local combined = {}
    for _, name in ipairs(files) do
        previous[name] = nil
        combined[#combined + 1] = name
    end
    for name in pairs(previous) do
        combined[#combined + 1] = name
    end
    fs.atomic_write(home .. manifest_name, table.concat(combined, "\n") .. "\n")
    for _, name in ipairs(files) do
        local path = home .. "/" .. name
        fs.mkdir_p(fs.dirname(path))
        fs.atomic_write(path, assert(fs.read(source .. "/" .. name)))
        if name == "skynet/skynet" or name == "skynet/3rd/lua/lua" then
            assert(native.executable(path))
        end
    end
    fs.mkdir_p(fs.dirname(bin))
    fs.atomic_write(bin, script)
    if not windows then
        assert(native.executable(bin))
    end
    for name in pairs(previous) do
        remove_file(home, name)
    end
    fs.atomic_write(home .. manifest_name, table.concat(files, "\n") .. "\n")
end

function M.uninstall(home, bin)
    home = fs.absolute(home):gsub("/+$", "")
    if not fs.kind(home .. manifest_name) then
        return
    end
    bin = launcher_path(home, bin, fs.windows)
    do
        local _ <close> = control.acquire(home .. "/.wlua-install.lock", control.timeout)
        local files = manifest(home)
        if fs.kind(bin) == "file" then
            local current_launcher = fs.read(bin)
            local previous_launcher = files.wlua and current_launcher == launcher(home, fs.windows, "wlua")
            if current_launcher == launcher(home, fs.windows) or previous_launcher then
                assert(os.remove(bin))
            end
        end
        for name in pairs(files) do
            remove_file(home, name)
        end
        assert(os.remove(home .. manifest_name))
    end
    os.remove(home .. "/.wlua-install.lock")
    if fs.windows then
        native.rmdir(fs.dirname(bin))
    end
    native.rmdir(home)
end

return M
