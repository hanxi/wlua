local httpd = require "http.httpd"
local sockethelper = require "http.sockethelper"
local log = require "log"
local util_json = require "util.json"

local M = {}
local mt = { __index = M }

function M:new(id, interface, method)
    local instance = {
        id = id,
        interface = interface,
        method = method,
        resp_header = {}, -- TODO:
        status = 200,
        written = false,
    }
    return setmetatable(instance, mt)
end

function M:get_header(header_key)
    return self.resp_header[header_key]
end

function M:set_header(header_key, header_value)
    self.resp_header[header_key] = header_value
end

function M:set_content_type(content_type)
    self:set_header("Content-Type", content_type)
end

function M:send(text, status, content_type)
    self.status = status or self.status
    content_type = content_type or "text/plain"
    self:set_content_type(content_type)
    self:write(text)
end

function M:send_json(lua_table)
    local text = util_json.encode(lua_table)
    log.debug("send_json:", text)
    self:set_content_type("application/json")
    self:write(text)
end

function M:write(data)
    self.written = true
    local headers = self.resp_header
    local status = tonumber(self.status)
    local forbids_framing = status and (status < 200 or status == 204)
    if forbids_framing or status == 304 or self.method == "HEAD" then
        local has_framing = false
        for key in pairs(headers) do
            local name = tostring(key):lower()
            if name == "content-length" or name == "transfer-encoding" then
                has_framing = true
                if forbids_framing then
                    headers[key] = nil
                end
            end
        end
        if not forbids_framing and status ~= 304 and not has_framing and type(data) == "string" then
            headers["Content-Length"] = #data
        end
        data = nil
    end
    log.debug("write. resp_header:", headers)
    local ok, err = httpd.write_response(self.interface.write, self.status, data, headers)
    if not ok then
        if err ~= sockethelper.socket_error then
            log.warn("Error in response. fd:", self.id, ",status:", self.status, ",err:", err)
        end
    end
end

return M
