local fs = require "wlua.platform"
local native = require "wlua_os"
local M = {}

M.timeout = 10

function M.acquire(path, timeout)
    local deadline = native.now() + timeout
    repeat
        local lock, err = native.lock(path)
        assert(lock ~= nil, err)
        if lock then
            return lock
        end
        if native.now() >= deadline then
            break
        end
        native.sleep(50)
    until false
    error("timed out waiting for " .. path)
end

function M.running(run)
    local lock <close>, err = native.lock(run .. "/instance.lock")
    assert(lock ~= nil, err)
    return lock == false
end

function M.active(run)
    local data = fs.read(run .. "/active") or ""
    local name, pid, birth = data:match("^(launch%-%d+%-%d+%-%d+) (%d+) (%d+)\n$")
    if name then
        return run .. "/" .. name, tonumber(pid), tonumber(birth)
    end
end

function M.wait_until(predicate, message)
    local deadline = native.now() + M.timeout
    repeat
        local value = predicate()
        if value then
            return value
        end
        if native.now() >= deadline then
            error(message)
        end
        native.sleep(50)
    until false
end

function M.request(run, instance, command)
    local request, name = fs.unique_dir(instance, "request")
    fs.atomic_write(instance .. "/request", name .. " " .. command .. "\n")
    local response = M.wait_until(function()
        local reply = fs.read(request .. "/reply")
        if reply or M.running(run) then
            return reply
        end
        return assert(fs.read(request .. "/reply"), "server exited during " .. command)
    end, "server did not acknowledge " .. command)
    fs.remove_tree(request)
    assert(response == "ok", response)
end

function M.serve(instance, instance_lock, commands)
    local skynet = require "skynet"
    local run = fs.dirname(instance)
    local pid, birth = native.identity()
    assert(pid, birth)
    fs.atomic_write(run .. "/active", ("%s %d %d\n"):format(fs.basename(instance), pid, birth))
    local pending = instance .. "/request"
    local claimed = instance .. "/processing"
    local function process_request()
        if not native.replace(pending, claimed) then
            return
        end
        local message = assert(fs.read(claimed))
        assert(os.remove(claimed))
        local name, command = message:match("^(request%-%d+%-%d+%-%d+) (%a+)\n$")
        local handler = commands[command]
        if name and handler then
            local ok, err = pcall(handler)
            fs.atomic_write(instance .. "/" .. name .. "/reply", ok and "ok" or tostring(err), instance)
            if ok and command == "stop" then
                skynet.abort()
            end
        end
    end
    skynet.fork(function()
        local _ <close> = instance_lock
        local ok, err = xpcall(function()
            while true do
                skynet.sleep(10)
                process_request()
            end
        end, debug.traceback)
        if not ok then
            skynet.error(err)
            skynet.abort()
        end
    end)
end

return M
