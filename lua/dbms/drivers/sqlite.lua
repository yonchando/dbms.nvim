local util = require('dbms.drivers')

local M = {}

M.has_schemas = false

local function lit(s)
    return util.literal(s)
end

---File path of a sqlite: url (sqlite:/abs/path, sqlite:rel/path, sqlite:///abs/path).
---@param url string
---@return string
function M.path(url)
    local path = url:gsub('^[%w+.-]+:', ''):gsub('%?.*$', '')
    path = path:gsub('^//', '')
    return vim.fn.expand(path)
end

---@param url string
---@return string|nil
function M.check(url)
    if M.path(url) == '' then
        return 'add a file path to the url, e.g. sqlite:/path/to/app.db'
    end
    return nil
end

---@param url string
---@param sql string
---@return string[]
function M.argv(url, sql)
    return { 'sqlite3', '-batch', '-noheader', '-separator', '\t', M.path(url), sql }
end

function M.objects()
    return [[
select type, name from sqlite_master
where type in ('table', 'view') and name not like 'sqlite\_%' escape '\'
order by 1, 2]]
end

function M.columns(_, table)
    return ([[
select name, type, case "notnull" when 1 then 'NO' else 'YES' end, coalesce(dflt_value, '')
from pragma_table_info(%s)
order by cid]]):format(lit(table))
end

function M.keys(_, table)
    local t = lit(table)
    return ([[
select '', 'PRIMARY KEY (' || cols || ')'
from (select group_concat(name, ', ') as cols
      from (select name from pragma_table_info(%s) where pk > 0 order by pk))
where cols is not null
union all
select 'fk_' || id,
       'FOREIGN KEY (' || group_concat("from", ', ') || ') REFERENCES ' || "table"
       || '(' || group_concat("to", ', ') || ')'
from pragma_foreign_key_list(%s)
group by id]]):format(t, t)
end

function M.indexes(_, table)
    return ([[
select il.name, group_concat(ii.name, ', '), il."unique"
from pragma_index_list(%s) il
join pragma_index_info(il.name) ii
group by il.name
order by il.name]]):format(lit(table))
end

function M.select(_, name, limit)
    return ('SELECT * FROM %s LIMIT %d;'):format(util.ident(name, '"'), limit)
end

return M
