local util = require('dbms.drivers')

local M = {}

M.has_schemas = true

local function lit(s)
    return util.literal(s)
end

function M.check()
    return nil
end

---@param url string
---@param sql string
---@return string[]
function M.argv(url, sql)
    return { 'psql', '-w', '--no-psqlrc', '-X', '-A', '-t', '-F', '\t', '--dbname', url, '-c', sql }
end

function M.schemas()
    return [[
select schema_name from information_schema.schemata
where schema_name not in ('pg_catalog', 'information_schema')
  and schema_name not like 'pg\_toast%' and schema_name not like 'pg\_temp%'
order by 1]]
end

function M.objects(schema)
    local s = lit(schema)
    return ([[
select case table_type when 'VIEW' then 'view' else 'table' end, table_name
  from information_schema.tables where table_schema = %s
union all
select 'view', matviewname from pg_matviews where schemaname = %s
union all
select 'sequence', sequence_name from information_schema.sequences where sequence_schema = %s
order by 1, 2]]):format(s, s, s)
end

function M.columns(schema, table)
    return ([[
select column_name, data_type, is_nullable, coalesce(column_default, '')
from information_schema.columns
where table_schema = %s and table_name = %s
order by ordinal_position]]):format(lit(schema), lit(table))
end

function M.keys(schema, table)
    return ([[
select c.conname, pg_get_constraintdef(c.oid)
from pg_constraint c
join pg_class t on t.oid = c.conrelid
join pg_namespace n on n.oid = t.relnamespace
where n.nspname = %s and t.relname = %s and c.contype in ('p', 'f', 'u')
order by c.contype, c.conname]]):format(lit(schema), lit(table))
end

function M.indexes(schema, table)
    return ([[
select indexname,
       coalesce(substring(indexdef from 'USING \w+ \((.+?)\)'), ''),
       case when indexdef like 'CREATE UNIQUE%%' then '1' else '0' end
from pg_indexes
where schemaname = %s and tablename = %s
order by 1]]):format(lit(schema), lit(table))
end

function M.select(schema, name, limit)
    return ('SELECT * FROM %s.%s LIMIT %d;'):format(
        util.ident(schema, '"'),
        util.ident(name, '"'),
        limit
    )
end

return M
