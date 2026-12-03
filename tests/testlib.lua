local M = {}

-- The standalone interpreter has no running Skynet service.
package.loaded.skynet = { error = function() end }
package.loaded["skynet.socket"] = {}
package.loaded.config = {
    get = function(key, default)
        if key == "wlua_max_request_body_size" then
            return 64
        end
        return default
    end,
}

function M.case(name, run)
    local ok, err = xpcall(run, debug.traceback)
    if not ok then
        error(name .. "\n" .. err, 0)
    end
    print("ok - " .. name)
end

function M.equal(actual, expected)
    assert(actual == expected,
        ("expected %q, got %q"):format(tostring(expected), tostring(actual)))
end

return M
