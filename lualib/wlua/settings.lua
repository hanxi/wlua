local fs = require "wlua.platform"
local M = {}

function M.load(home, app, instance, foreground)
    local env = {
        WLUA_DIR = home,
        WLUA_APP_DIR = app,
        WLUA_APP_NAME = fs.basename(app),
        WLUA_APP_RUN_DIR = app .. "/run",
        WLUA_APP_LOG_DIR = app .. "/log",
        WLUA_APP_CONFIG = app .. "/conf/wlua.conf",
    }
    local settings = {
        wlua_dir = home,
        app_dir = app,
    }
    local current_dir
    local function include(path)
        local prev = current_dir
        path = fs.normalize(path)
        if path:sub(1, 1) ~= "/" and not (fs.windows and path:match("^%a:/")) then
            path = current_dir .. "/" .. path
        end
        current_dir = fs.dirname(path)
        local source = assert(fs.read(path))
        source = source:gsub("%$([%w_]+)", function(name)
            local value = assert(env[name] or os.getenv(name), "undefined configuration variable " .. name)
            return string.format("%q", value):sub(2, -2)
        end)
        assert(load(source, "@" .. path, "t", settings))()
        current_dir = prev
    end
    setmetatable(settings, { __index = { include = include } })
    include(home .. "/conf/wlua.conf")
    include(env.WLUA_APP_CONFIG)
    setmetatable(settings, nil)

    assert(not fs.windows or not settings.wlua_app_https_port, "HTTPS is unavailable on Windows")
    assert(type(settings.wlua_app_agent_cnt) == "number" and settings.wlua_app_agent_cnt >= 1
        and settings.wlua_app_agent_cnt % 1 == 0, "wlua_app_agent_cnt must be a positive integer")
    settings.daemon = nil
    if fs.windows then
        settings.enablessl = false
    end
    settings.wlua_instance = instance
    settings.wlua_config = instance .. "/skynet.conf"
    settings.wlua_foreground = foreground
    return settings
end

function M.serialize(settings)
    local lines = {}
    for key, value in pairs(settings) do
        assert(type(key) == "string", "configuration keys must be strings")
        local kind = type(value)
        assert(kind == "boolean" or kind == "number" or kind == "string",
            "invalid configuration value for " .. key)
        lines[#lines + 1] = ("_ENV[%q] = %q"):format(key, value)
    end
    table.sort(lines)
    -- Skynet substitutes dollar-prefixed variables before loading the file.
    return (table.concat(lines, "\n"):gsub("%$", "\\036")) .. "\n"
end

return M
