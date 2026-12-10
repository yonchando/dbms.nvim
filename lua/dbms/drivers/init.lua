---Driver registry: url scheme → driver module that knows how to browse it.
---
---A driver module has:
---  has_schemas  boolean: pgsql lists schemas under the source; mysql/sqlite list objects directly
---  check(url)   string|nil: why this url cannot be browsed (e.g. mysql without a database)
---  argv(url, sql) string[]: CLI command printing tab-separated rows without headers
---  schemas()                 SQL → rows { name }
---  objects(schema)           SQL → rows { kind ('table'|'view'|'sequence'), name }
---  columns(schema, table)    SQL → rows { name, type, nullable ('YES'|'NO'), default }
---  keys(schema, table)       SQL → rows { name, definition }
---  indexes(schema, table)    SQL → rows { name, columns, unique ('1'|'0') }
---  select(schema, name, limit) SQL to preview a table or view

local M = {}

local SCHEMES = {
    postgresql = 'postgresql',
    postgres = 'postgresql',
    mysql = 'mysql',
    mariadb = 'mysql',
    sqlite = 'sqlite',
    sqlite3 = 'sqlite',
}

---@param url string
---@return string|nil
function M.scheme(url)
    return (url or ''):match('^([%w+.-]+):')
end

---@param url string
---@return table|nil driver module, nil when browsing is not supported
function M.get(url)
    local name = SCHEMES[(M.scheme(url) or ''):lower()]
    return name and require('dbms.drivers.' .. name) or nil
end

---SQL string literal.
---@param s string
---@param backslash? boolean also double backslashes (MySQL)
---@return string
function M.literal(s, backslash)
    s = tostring(s)
    if backslash then
        s = s:gsub('\\', '\\\\')
    end
    return "'" .. s:gsub("'", "''") .. "'"
end

---@param s string
---@param q string quote character
---@return string
function M.ident(s, q)
    return q .. tostring(s):gsub(vim.pesc(q), q .. q) .. q
end

return M
