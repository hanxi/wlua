local script = arg[0]:gsub("\\", "/")
local root = script:match("^(.*)/[^/]+$") or "."
package.path = root .. "/lualib/?.lua"
package.cpath = root .. "/luaclib/?.so"

local fs = require "wlua.platform"
local native = require "wlua_os"
local control = require "wlua.control"
local home = fs.absolute(root)
local version = "0.0.2"

local function usage()
    print([[
Usage: wlua COMMAND [OPTIONS]

  new <name>          Create an application
  start              Start the server in the background
  start --foreground Keep the server in this terminal
  stop               Stop the server
  restart            Stop and start the server
  reload             Reload application code
  status             Check whether the server is running
  cutlog             Rotate the server log
  kill               Force-stop the server
  version            Print the version
  help               Show this help]])
end

local function scaffold(name)
    local source = home .. "/templates/app"
    local path = fs.absolute(name)
    assert(native.mkdir(path))
    local ok, err = pcall(function()
        for _, file in ipairs({ "app/main.lua", "conf/wlua.conf" }) do
            local target = path .. "/" .. file
            fs.mkdir_p(fs.dirname(target))
            fs.write(target, assert(fs.read(source .. "/" .. file)))
        end
    end)
    if not ok then
        fs.remove_tree(path)
        error(err, 0)
    end
end

local function clear_instance(run)
    local instance, pid, birth = control.active(run)
    if instance then
        control.wait_until(function()
            local alive, err = native.alive(pid, birth)
            assert(alive ~= nil, err)
            return not alive
        end, "server still owns its runtime files")
        fs.remove_tree(instance)
        assert(os.remove(run .. "/active"))
    end
end

local function start(app, run, foreground)
    assert(not control.running(run), "server is already running")
    clear_instance(run)
    fs.mkdir_p(app .. "/log")
    local instance = fs.unique_dir(run, "launch")
    local logpath = app .. "/log/server.log"
    local child
    local ok, err = pcall(function()
        local settings = require "wlua.settings"
        local config = settings.load(home, app, instance, foreground)
        fs.write(config.wlua_config, settings.serialize(config))
        local program = home .. "/skynet/skynet" .. (fs.windows and ".exe" or "")
        -- Skynet resolves its top-level configuration filename relative to cwd.
        local config_path = config.wlua_config:sub(#app + 2)
        if fs.windows then
            config_path = config_path:gsub("/", "\\")
        end
        local output
        if not foreground then
            output = logpath
        end
        child = assert(native.spawn(program, config_path, output))
        control.wait_until(function()
            local status, wait_error = native.wait(child)
            assert(not wait_error, wait_error)
            assert(status == nil, "server exited during startup (exit " .. tostring(status) .. ")")
            return control.active(run) == instance and control.running(run)
        end, "server did not become ready")
    end)
    if not ok then
        if child then
            native.cancel(child)
            native.wait(child, true)
        end
        if control.active(run) == instance then
            clear_instance(run)
        else
            fs.remove_tree(instance)
        end
        error(("%s\nSee %s and %s/log/wlua.log"):format(err, logpath, app), 0)
    end
    print("wlua is running")
    return child
end

local function command_locked(command, app, run, foreground)
    if command == "start" then
        return start(app, run, foreground)
    end
    local running = control.running(run)
    if command == "status" then
        if not running then
            print("wlua is stopped")
            return false
        end
        local _, pid = control.active(run)
        print(pid and ("wlua is running (PID %d)"):format(pid) or "wlua is starting")
        return true
    end
    if running then
        local instance, pid, birth = control.active(run)
        assert(instance, "server is still starting")
        if command == "kill" then
            assert(native.kill(pid, birth))
        else
            control.request(run, instance, command == "restart" and "stop" or command)
        end
        if command == "stop" or command == "kill" or command == "restart" then
            local shutdown_deadline = native.now() + 2
            control.wait_until(function()
                local alive, err = native.alive(pid, birth)
                assert(alive ~= nil, err)
                if alive and fs.windows and command ~= "kill" and native.now() >= shutdown_deadline then
                    -- The app acknowledged shutdown. Skynet's MinGW socket thread can
                    -- still block during teardown, so finish the verified process.
                    native.kill(pid, birth, 0)
                end
                return not alive and not control.running(run)
            end, "server did not stop")
        end
    else
        assert(command == "stop" or command == "restart", "server is stopped")
    end
    if command == "stop" or command == "kill" or command == "restart" then
        clear_instance(run)
        if command == "restart" then
            return start(app, run, false)
        end
        print("wlua is stopped")
    end
    return true
end

local function run()
    local command = arg[1]
    if command == "help" or command == "--help" then
        usage()
        return 0
    elseif command == "version" or command == "--version" then
        print(version)
        return 0
    elseif command == "_install" or command == "_install-windows" or command == "_uninstall" then
        local installer = require "wlua.install"
        local destination = assert(arg[2], "missing install directory")
        if command == "_uninstall" then
            installer.uninstall(destination, arg[3])
        else
            installer.install(home, destination, arg[3], fs.windows or command == "_install-windows")
        end
        return 0
    elseif command == "new" then
        assert(arg[2] and arg[2] ~= "" and not arg[3], "usage: wlua new <name>")
        scaffold(arg[2])
        return 0
    end
    local lifecycle = { start = true, stop = true, status = true,
        reload = true, restart = true, cutlog = true, kill = true }
    if not lifecycle[command] then
        usage()
        return 1
    end
    local foreground = command == "start" and arg[2] == "--foreground"
    assert(not arg[2] or (foreground and not arg[3]), "invalid command options")
    local app = fs.normalize(assert(native.cwd()))
    assert(fs.kind(app .. "/conf/wlua.conf") == "file",
        "run wlua in an application directory containing conf/wlua.conf")
    local run_dir = app .. "/run"
    if not fs.kind(run_dir) and (command == "status" or command == "stop") then
        print("wlua is stopped")
        return command == "status" and 1 or 0
    end
    fs.mkdir_p(run_dir, true)
    local result
    do
        local _ <close> = control.acquire(run_dir .. "/command.lock", control.timeout)
        result = command_locked(command, app, run_dir, foreground)
    end
    if foreground then
        return assert(native.wait(result, true))
    end
    return result == false and 1 or 0
end

local ok, status = pcall(run)
if not ok then
    io.stderr:write("wlua: ", tostring(status), "\n")
    status = 1
end
os.exit(status, true)
