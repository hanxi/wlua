local native = require "wlua_os"
local M = {}

M.windows = package.config:sub(1, 1) == "\\"

function M.normalize(path)
    if M.windows then
        return (path:gsub("\\", "/"))
    end
    return path
end

function M.absolute(path)
    path = M.normalize(path)
    if path:sub(1, 1) == "/" or (M.windows and path:match("^%a:/")) then
        return path
    end
    return M.normalize(assert(native.cwd())) .. "/" .. path
end

function M.dirname(path)
    return path:match("^(.*)/[^/]+/?$") or "."
end

function M.basename(path)
    return path:match("([^/]+)/?$")
end

function M.kind(path, follow)
    local kind, err = native.kind(path, follow)
    assert(not err, err)
    return kind
end

function M.mkdir_p(path, private)
    if path == "." or path == "" or path:match("^%a:$") or M.kind(path, true) == "directory" then
        return
    end
    M.mkdir_p(M.dirname(path), private)
    local ok, err = native.mkdir(path, private)
    assert(ok or M.kind(path, true) == "directory", path .. ": " .. tostring(err))
end

function M.read(path)
    local file <close>, err = io.open(path, "rb")
    if not file then
        return nil, err
    end
    return file:read("a")
end

function M.write(path, data)
    local file <close> = assert(io.open(path, "wb"))
    assert(file:write(data))
    assert(file:flush())
end

function M.atomic_write(path, data, staging_parent)
    local staging = M.unique_dir(staging_parent or M.dirname(path), ".write")
    local temporary = staging .. "/value"
    local ok, err = pcall(function()
        M.write(temporary, data)
        assert(native.replace(temporary, path))
    end)
    M.remove_tree(staging)
    assert(ok, err)
end

function M.remove_tree(path)
    if M.kind(path) == "directory" then
        for _, name in ipairs(assert(native.list(path))) do
            M.remove_tree(path .. "/" .. name)
        end
        assert(native.rmdir(path))
    elseif M.kind(path) then
        assert(os.remove(path))
    end
end

function M.unique_dir(parent, prefix)
    local pid = assert(native.identity())
    for counter = 1, 100 do
        local name = ("%s-%d-%d-%d"):format(prefix, pid, math.floor(native.now() * 1000), counter)
        local path = parent .. "/" .. name
        local ok, err = native.mkdir(path, true)
        if ok then
            return path, name
        end
        assert(M.kind(path), err)
    end
    error("cannot create a unique directory in " .. parent)
end

return M
