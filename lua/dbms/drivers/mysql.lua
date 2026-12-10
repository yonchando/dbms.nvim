local util = require('dbms.drivers')

local M = {}

M.has_schemas = false

local function lit(s)
    return util.literal(s, true)
end

---@param url string
---@return string|nil
function M.check(url)
    local ok, parsed = pcall(vim.fn['db#url#parse'], url)
    if ok and type(parsed) == 'table' and (parsed.path or '/'):gsub('^/', '') == '' then
        return 'add a database to the url, e.g. mysql://user@host/dbname'
    end
    return nil
end

---@param url string
---@param sql string
---@return string[]
function M.argv(url, sql)
    local base = vim.fn['db#adapter#dispatch'](url, 'interactive')
    return vim.list_extend(vim.deepcopy(base), { '-N', '-B', '-e', sql })
end

function M.objects()
    return [[
select case table_type when 'VIEW' then 'view' else 'table' end, table_name
from information_schema.tables
where table_schema = database()
order by 1, 2]]
end

function M.columns(_, table)
    return ([[
select column_name, column_type, is_nullable, coalesce(column_default, '')
from information_schema.columns
where table_schema = database() and table_name = %s
order by ordinal_position]]):format(lit(table))
end

function M.keys(_, table)
    return ([[
select tc.constraint_name,
       concat(tc.constraint_type, ' (',
              group_concat(k.column_name order by k.ordinal_position separator ', '), ')',
              coalesce(concat(' REFERENCES ', max(k.referenced_table_name), '(',
                  group_concat(k.referenced_column_name order by k.ordinal_position separator ', '),
                  ')'), ''))
from information_schema.table_constraints tc
join information_schema.key_column_usage k
  on k.constraint_schema = tc.constraint_schema
 and k.constraint_name = tc.constraint_name
 and k.table_name = tc.table_name
where tc.table_schema = database() and tc.table_name = %s
  and tc.constraint_type in ('PRIMARY KEY', 'FOREIGN KEY', 'UNIQUE')
group by tc.constraint_name, tc.constraint_type
order by tc.constraint_type, tc.constraint_name]]):format(lit(table))
end

function M.indexes(_, table)
    return ([[
select index_name,
       group_concat(column_name order by seq_in_index separator ', '),
       if(max(non_unique) = 0, '1', '0')
from information_schema.statistics
where table_schema = database() and table_name = %s
group by index_name
order by index_name]]):format(lit(table))
end

function M.select(_, name, limit)
    return ('SELECT * FROM %s LIMIT %d;'):format(util.ident(name, '`'), limit)
end

return M
