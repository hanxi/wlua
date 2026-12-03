local httpd = require "http.httpd"
local sockethelper = require "http.sockethelper"
local util_json = require "util.json"
local config = require "config"
local urllib = require "http.url"
local log = require "log"

local setmetatable = setmetatable

local function parse_query(value)
    local params = urllib.parse_query(value)
    -- wlua exposes the last value when a query or form field occurs more than once.
    for key, field in pairs(params) do
        if type(field) == "table" then
            params[key] = field[#field]
        end
    end
    return params
end

-- limit request body size
local max_request_body_size = config.get("wlua_max_request_body_size", 1024 * 1024)

local M = {}
local mt = { __index = M }

local function parse_request(url, headers, body_raw)
    local path, query_str = urllib.parse(url)
    local query = query_str and parse_query(query_str) or {}

    local body = body_raw
    local content_type = headers['content-type']
    local media_type = content_type and content_type:lower():match("^%s*([^;%s]+)")
    if not content_type or media_type == "application/x-www-form-urlencoded" then
        body = parse_query(body_raw)
    elseif media_type and (media_type == "application/json" or media_type:match("^[^/]+/[^/]+%+json$")) then
        body = util_json.decode(body_raw)
    end
    return path, query, body
end

-- new request: init args/body etc from http request
function M:new(id, interface)
    local code, url, method, headers, body_raw = httpd.read_request(interface.read, max_request_body_size)
    if not code then
        if url == sockethelper.socket_error then
            log.warn("Socket closed. id:", id)
            return
        end
        log.warn("Request error. id:", id, ",err:", url)
        return nil, 400
    end
    if code ~= 200 then
        return nil, code
    end

    log.debug("req. url:", url, ", method:", method, ", headers:", headers)

    local ok, path, query, body = pcall(parse_request, url, headers, body_raw)
    if not ok then
        log.warn("Request parsing error. id:", id, ",err:", path)
        return nil, 400
    end

    return setmetatable({
        path = path, -- uri
        method = method,
        query = query,
        body = body,
        body_raw = body_raw,
        url = url,
        origin_uri = url,
        headers = headers, -- request headers
        code = code,

        id = id,
        interface = interface,
    }, mt)
end

return M
