local test = require "testlib"
local cookie = require "wlua.cookie"
local response = require "wlua.response"

test.case("cookie parser preserves empty values and equals signs", function()
    local jar = cookie:new({ req = { headers = { cookie = "id=42;\tblank=; token=a=b" } } })
    local values = jar:get_all()
    test.equal(values.id, "42")
    test.equal(values.blank, "")
    test.equal(values.token, "a=b")
    test.equal(jar:get("missing"), nil)
end)

test.case("cookie setter preserves earlier headers and suppresses exact duplicates", function()
    local res = response:new(1, {})
    local jar = cookie:new({ req = { headers = {} }, res = res })
    assert(jar:set({ key = "id", value = "42", path = "/", httponly = true }))
    assert(jar:set({ key = "mode", value = "dark", samesite = "Lax" }))
    assert(jar:set({ key = "lang", value = "zh", max_age = 60 }))
    assert(jar:set({ key = "mode", value = "dark", samesite = "Lax" }))

    local headers = res:get_header("Set-Cookie")
    test.equal(#headers, 3)
    test.equal(headers[1], "id=42; Path=/; HttpOnly")
    test.equal(headers[2], "mode=dark; SameSite=Lax")
    test.equal(headers[3], "lang=zh; Max-Age=60")
end)
