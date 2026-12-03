assert(_VERSION == "Lua 5.5", _VERSION)
local wlua = require "wlua"
local cookie = require "wlua.cookie"
local app = wlua:default()

app:use(function(c)
    c.middleware_calls = (c.middleware_calls or 0) + 1
    c:set_res_header("X-Middleware-Calls", tostring(c.middleware_calls))
end)

app:get("/", function(c)
    c:send("Hello wlua!")
end)

app:post("/echo/:id", function(c)
    c:send_json({ result = c.params.id .. ":" .. c.req.body.value .. ":" .. c.req.query.name })
end)

app:get("/cookies", function(c)
    local jar = cookie:new(c)
    assert(jar:set({ key = "one", value = "1" }))
    assert(jar:set({ key = "two", value = "2" }))
    assert(jar:set({ key = "three", value = "3" }))
    c:send("cookies")
end)

local api = app:group("/api", function(c)
    c.steps = { "before" }
    c:next()
    table.insert(c.steps, "after")
    c:send(table.concat(c.steps, ","))
end)

api:use(function(c)
    table.insert(c.steps, "first")
end, function(c)
    table.insert(c.steps, "second")
end)

api:get("/items/:id", function(c)
    table.insert(c.steps, c.params.id)
end)

api:get("/blocked", function(c)
    c:abort()
end, function(c)
    table.insert(c.steps, "unexpected")
end)

app:static_file("/asset.txt", "example.txt")
app:static_dir("/files", ".")
app:get("/files/recovered", function(c)
    c:file("missing.txt")
    c:send("recovered asset", 200)
end)
app:set_no_route(function(c)
    if c.req.path:match("^/files/") or c.req.path == "/custom-missing" then
        c:send("custom 404")
    end
end)

app:run()
