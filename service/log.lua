local skynet = require "skynet.manager"
local config = require "config"
local date = require "util.date"

local logpath = config.get("wlua_logpath")
local foreground = config.get("wlua_foreground", not config.get("daemon"))
local logfile = assert(io.open(logpath, "a"))
local last_time
local time_string

local function rotate()
    local archive = logpath .. "." .. os.date("%Y%m%d%H%M%S", date.now())
    local suffix = 0
    local target = archive
    while true do
        local existing <close> = io.open(target, "r")
        if not existing then
            break
        end
        suffix = suffix + 1
        target = archive .. "." .. suffix
    end
    assert(logfile:close())
    local ok, err = os.rename(logpath, target)
    logfile = assert(io.open(logpath, "a"))
    return ok, err
end

local function rotate_daily()
    skynet.timeout((date.get_next_zero() - date.now()) * 100, rotate_daily)
    local ok, err = rotate()
    if not ok then
        skynet.error(err)
    end
end

skynet.register_protocol {
    name = "text",
    id = skynet.PTYPE_TEXT,
    unpack = skynet.tostring,
    dispatch = function(_, addr, message)
        local now = date.now()
        if now ~= last_time then
            last_time = now
            time_string = os.date("%Y-%m-%d %H:%M:%S", now)
        end
        local line = string.format("[%08x][%s] %s", addr, time_string, message)
        if foreground then
            print(line)
        end
        logfile:write(line, "\n")
        logfile:flush()
    end
}

skynet.register_protocol {
    name = "SYSTEM",
    id = skynet.PTYPE_SYSTEM,
    unpack = function() end,
    dispatch = function()
        local ok, err = rotate()
        if not ok then
            skynet.error(err)
        end
    end,
}

skynet.start(function()
    skynet.register ".log"
    skynet.dispatch("lua", function(_, _, cmd)
        assert(cmd == "cutlog", "unknown log command")
        local ok, err = rotate()
        skynet.retpack(ok, err)
    end)
    if config.get("wlua_auto_cutlog", true) then
        skynet.timeout((date.get_next_zero() - date.now()) * 100, rotate_daily)
    end
end)
