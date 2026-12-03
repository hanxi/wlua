local skynet = require "skynet.manager"
local socket = require "skynet.socket"
local config = require "config"
local log = require "log"
local control = require "wlua.control"

local app_agents = {
    http = {},
    https = {},
}

local function open_agent(agents, protocol, agent_id)
    local app_agent_start = config.get("wlua_app_agent_start", "app/main")
    local agent = skynet.newservice(app_agent_start, protocol, agent_id)
    agents[agent_id] = agent
    skynet.call(agent, "lua", "open", protocol, agent_id)
end

local function start(protocol)
    local port_config_key = string.format("wlua_app_%s_port", protocol)
    local port = config.get(port_config_key)
    if not port then
        log.warn("Disable", protocol, "server.")
        return
    end

    local app_agent_cnt = config.get("wlua_app_agent_cnt", 3)
    local agents = app_agents[protocol]
    for agent_id = 1, app_agent_cnt do
        open_agent(agents, protocol, agent_id)
    end

    local host_config_key = string.format("wlua_app_%s_host", protocol)
    local host = config.get(host_config_key, "0.0.0.0")
    local balance = 1
    local listen_id = socket.listen(host, port)
    log.info("Start web. host:", host, ",port:", port)
    socket.start(listen_id , function(id, addr)
        skynet.send(agents[balance], "lua", "socket", "request", id, addr)
        balance = balance + 1
        if balance > #agents then
            balance = 1
        end
    end)
end

local CMD = {}

function CMD.reload()
    skynet.cache.clear()
    local replacements = { http = {}, https = {} }
    local ok, err = pcall(function()
        for protocol, agents in pairs(app_agents) do
            for agent_id in ipairs(agents) do
                open_agent(replacements[protocol], protocol, agent_id)
            end
        end
    end)
    if not ok then
        for _, agents in pairs(replacements) do
            for _, agent in ipairs(agents) do
                skynet.kill(agent)
            end
        end
        error(err)
    end
    for protocol, agents in pairs(app_agents) do
        for agent_id, agent in ipairs(agents) do
            agents[agent_id] = replacements[protocol][agent_id]
            skynet.send(agent, "lua", "close")
        end
    end
end

local function start_app()
    skynet.register(".main")
    local debug_port = config.get("wlua_debug_port")
    if debug_port then
        skynet.newservice("debug_console", debug_port)
    end

    skynet.dispatch("lua", function(_, _, cmd, ...)
        local handler = assert(CMD[cmd])
        skynet.ret(skynet.pack(handler(...)))
    end)

    start("http")
    if config.get("wlua_app_https_port") then
        require "ltls.c"
        start("https")
    end
    log.info("Hello wlua.")
    config.dump_all_config()
end

skynet.start(function()
    local instance = config.get("wlua_instance")
    local ok, err = xpcall(function()
        local instance_lock
        if instance then
            local native = require "wlua_os"
            local fs = require "wlua.platform"
            instance_lock = assert(native.lock(fs.dirname(instance) .. "/instance.lock"), "app is already running")
        end
        start_app()
        if instance_lock then
            control.serve(instance, instance_lock, {
                reload = CMD.reload,
                cutlog = function() assert(skynet.call(".log", "lua", "cutlog")) end,
                stop = function() log.info("Stopping wlua") end,
            })
        end
    end, debug.traceback)
    if not ok then
        log.error(err)
        skynet.abort()
    end
end)
