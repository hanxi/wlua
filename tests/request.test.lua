local test = require "testlib"
local request = require "wlua.request"
local sockethelper = require "http.sockethelper"

local function post(path, content_type, body)
    local raw = ("POST %s HTTP/1.1\r\nContent-Type: %s\r\nContent-Length: %d\r\n\r\n%s")
        :format(path, content_type, #body, body)
    return request:new(1, { read = function() return raw end })
end

test.case("request decodes query and form values and keeps the last duplicate", function()
    local req = assert(post("/echo?name=first&name=last+one", "application/x-www-form-urlencoded",
        "value=one&value=two%2Bthree"))
    test.equal(req.path, "/echo")
    test.equal(req.query.name, "last one")
    test.equal(req.body.value, "two+three")
    test.equal(req.body_raw, "value=one&value=two%2Bthree")
end)

test.case("request recognizes a JSON media type with mixed case and parameters", function()
    local req = assert(post("/", "Application/JSON; charset=utf-8", '{"value":42}'))
    test.equal(type(req.body), "table")
    test.equal(req.body.value, 42)
end)

test.case("request decodes JSON Patch media types", function()
    local req = assert(post("/", "application/json-patch+json", '[{"op":"remove","path":"/item"}]'))
    test.equal(type(req.body), "table")
    test.equal(req.body[1].op, "remove")
end)

test.case("request keeps other media types as raw text", function()
    local req = assert(post("/", "application/jsonp", "callback()"))
    test.equal(req.body, "callback()")
end)

test.case("request reports invalid JSON as 400", function()
    local req, status = post("/", "application/json", "{")
    test.equal(req, nil)
    test.equal(status, 400)
end)

test.case("request preserves Skynet's 413 when the body limit is exceeded", function()
    local req, status = post("/", "text/plain", string.rep("a", 65))
    test.equal(req, nil)
    test.equal(status, 413)
end)

test.case("request suppresses a response when the socket is already closed", function()
    local req, status = request:new(1, { read = function() error(sockethelper.socket_error) end })
    test.equal(req, nil)
    test.equal(status, nil)
end)
