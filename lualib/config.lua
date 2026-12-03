local skynet = require "skynet"
local util_table = require "util.table"

local M = {}
local conf = {}
local config_result

function M.get(key, default)
    if conf[key] ~= nil then
        return conf[key]
    end

    local value = config_result[key]
    if value == nil then
        return default
    end

    local tmp = tonumber(value)
    if tmp ~= nil then
        value = tmp
    end

    if value == "true" then
        value = true
    elseif value == "false" then
        value = false
    end

    conf[key] = value
    return conf[key]
end

local log
function M.get_tbl(key)
    local s = M.get(key)
    if type(s) == "string" then
        if not log then
            log = require "log"
        end
        log.debug("try get_tbl. key:", key)
        local f, err = load("return " .. s)
        if not f then
            log.error("get_tbl failed. key:", key, ", err:", err, ", s:", s)
        end
        s = f()
        conf[key] = s
    end
    return s
end

function M.do_load_config()
    local snapshot = skynet.getenv("wlua_config")
    if snapshot then
        local values = {}
        assert(loadfile(snapshot, "t", values))()
        config_result = values
    else
        config_result = setmetatable({}, { __index = function(_, key) return skynet.getenv(key) end })
    end
    conf = {}
end

function M.dump_all_config()
    skynet.error("Begin dump_all_config.")
    for k,v in util_table.sort_pairs(config_result) do
        skynet.error(k, "=", v)
    end
    skynet.error("End dump_all_config.")
end

M.do_load_config()
return M
