local test = require "testlib"
local response = require "wlua.response"

local function capture(method)
    local chunks = {}
    local res = response:new(1, { write = function(chunk) chunks[#chunks + 1] = chunk end }, method)
    return res, chunks
end

test.case("GET response includes body and length", function()
    local res, chunks = capture("GET")
    res:send("hello", 201)
    local message = table.concat(chunks)
    assert(message:match("^HTTP/1%.1 201 Created\r\n"))
    assert(message:lower():find("content-length: 5\r\n", 1, true))
    test.equal(message:match("\r\n\r\n(.*)$"), "hello")
end)

test.case("HEAD response includes the JSON representation length and no body", function()
    local res, chunks = capture("HEAD")
    res:send_json({ value = 42 })
    local message = table.concat(chunks)
    assert(message:find("Content-Type: application/json\r\n", 1, true))
    assert(message:lower():find("content-length: 12\r\n", 1, true))
    test.equal(message:match("\r\n\r\n(.*)$"), "")
end)

test.case("HEAD skips stream generation and preserves an explicit length", function()
    local res, chunks = capture("HEAD")
    local called = false
    res:set_header("content-length", "20")
    res:write(function()
        called = true
        return nil
    end)
    local message = table.concat(chunks)
    test.equal(called, false)
    assert(message:find("content-length: 20\r\n", 1, true))
    test.equal(message:match("\r\n\r\n(.*)$"), "")
end)

test.case("HEAD does not add a length when transfer encoding is explicit", function()
    local res, chunks = capture("HEAD")
    res:set_header("Transfer-Encoding", "chunked")
    res:send("hello")
    local message = table.concat(chunks):lower()
    assert(message:find("transfer-encoding: chunked\r\n", 1, true))
    test.equal(message:find("\r\ncontent-length:", 1, true), nil)
    test.equal(message:match("\r\n\r\n(.*)$"), "")
end)

test.case("informational and 204 responses omit both framing headers and body", function()
    local cases = {
        { "GET", 101, "Transfer-Encoding", "chunked" },
        { "GET", 204, "content-length", "5" },
        { "HEAD", 204, "Transfer-Encoding", "chunked" },
    }
    for _, example in ipairs(cases) do
        local method, status, header, value = table.unpack(example)
        local res, chunks = capture(method)
        res:set_header(header, value)
        res:set_header("X-Test", "kept")
        res:send("hello", status)
        local message = table.concat(chunks):lower()
        test.equal(message:find("\r\ntransfer-encoding:", 1, true), nil)
        test.equal(message:find("\r\ncontent-length:", 1, true), nil)
        test.equal(message:match("\r\n\r\n(.*)$"), "")
        assert(message:find("\r\nx-test: kept\r\n", 1, true))
    end
end)

test.case("304 responses use an explicit representation length when supplied", function()
    local res, chunks = capture("GET")
    res:set_header("Content-Length", "5")
    res:send("", 304)
    local message = table.concat(chunks):lower()
    assert(message:find("content-length: 5\r\n", 1, true))
    test.equal(message:find("\r\ncontent-length: 0", 1, true), nil)
    test.equal(message:match("\r\n\r\n(.*)$"), "")

    res, chunks = capture("HEAD")
    res:send("", 304)
    message = table.concat(chunks):lower()
    test.equal(message:find("\r\ncontent-length:", 1, true), nil)
    test.equal(message:match("\r\n\r\n(.*)$"), "")
end)
