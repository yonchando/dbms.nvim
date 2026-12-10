---Connection url helpers.

local M = {}

---Percent-encode every byte outside RFC 3986 "unreserved" (A-Z a-z 0-9 - . _ ~).
---@param s string
---@return string
function M.encode(s)
    return (s:gsub('[^%w%-%._~]', function(c)
        return ('%%%02X'):format(c:byte())
    end))
end

---True when `s` is already valid percent-encoding: only unreserved chars and %XX.
---@param s string
---@return boolean
function M.is_encoded(s)
    return s:gsub('%%%x%x', ''):find('[^%w%-%._~]') == nil
end

---@param s string
---@return string
local function encode_part(s)
    return M.is_encoded(s) and s or M.encode(s)
end

---Percent-encode the user name and password of `scheme://user:password@host/...`, so
---characters like @ : / # ? % in a password don't break the url. The userinfo runs to the
---last `@` (passwords may contain `@`, hosts don't); user and password split at the first `:`.
---Already-encoded parts and urls without credentials are returned unchanged.
---@param url string
---@return string
function M.normalize(url)
    local scheme, rest = url:match('^([%w+.-]+://)(.*)$')
    if not scheme then
        return url
    end
    local at = rest:match('^.*()@')
    if not at then
        return url
    end
    local userinfo, hostpart = rest:sub(1, at - 1), rest:sub(at + 1)
    local user, password = userinfo:match('^([^:]*):(.*)$')
    if not user then
        return scheme .. encode_part(userinfo) .. '@' .. hostpart
    end
    return scheme .. encode_part(user) .. ':' .. encode_part(password) .. '@' .. hostpart
end

return M
