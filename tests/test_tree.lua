dofile('tests/helper.lua')
TMP_CONFIG()
local sources = require('dbms.sources')
local runner = require('dbms.runner')
local tree = require('dbms.ui.tree')
local panel = require('dbms.ui.panel')

-- Canned metadata: answer by looking at the SQL (last argv element).
local calls = {}
runner.run = function(argv, cb)
    local sql = argv[#argv]
    table.insert(calls, sql)
    local res
    if sql:find('information_schema.schemata', 1, true) then
        res = { ok = true, rows = { { 'public' }, { 'sales' } } }
    elseif
        sql:find('pg_matviews', 1, true)
        or sql:find('sqlite_master', 1, true)
        or sql:find('table_schema = database()\norder', 1, true)
    then
        res = {
            ok = true,
            rows = {
                { 'sequence', 'users_id_seq' },
                { 'table', 'orders' },
                { 'table', 'users' },
                { 'view', 'active_users' },
            },
        }
    elseif
        sql:find('information_schema.columns', 1, true)
        or sql:find('pragma_table_info', 1, true) and not sql:find('pk > 0', 1, true)
    then
        res = {
            ok = true,
            rows = {
                { 'id', 'integer', 'NO', "nextval('users_id_seq')" },
                { 'email', 'text', 'YES', '' },
            },
        }
    elseif
        sql:find('pg_constraint', 1, true)
        or sql:find('pk > 0', 1, true)
        or sql:find('table_constraints', 1, true)
    then
        res = { ok = true, rows = { { 'users_pkey', 'PRIMARY KEY (id)' } } }
    elseif
        sql:find('pg_indexes', 1, true)
        or sql:find('pragma_index_list', 1, true)
        or sql:find('statistics', 1, true)
    then
        res = { ok = true, rows = {} }
    else
        res = { ok = false, err = 'unexpected sql' }
    end
    vim.schedule(function()
        cb(res)
    end)
end

local function lines()
    local buf = panel.handles()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end
local function has_line(pat)
    for _, l in ipairs(lines()) do
        if l:find(pat, 1, true) then
            return true
        end
    end
    return false
end
local function node(id)
    return tree._state().tree:get_node(id)
end
local function expand(id)
    tree.toggle(node(id))
    SETTLE(80)
end

panel.open()
T('line 3 is the Database root', lines()[3]:find('Database', 1, true) ~= nil)
T('no sources hint under root', lines()[4]:find('No sources: press A to add one', 1, true) ~= nil)
panel.close()

sources.add('pg', 'postgresql://u@h/db')
sources.add('lite', 'sqlite:/tmp/x.db')
sources.add('ora', 'oracle://u@h/x')
sources.add('my', 'mysql://u@h/shop')
panel.open()
T(
    'title has Help <?>',
    lines()[1]:find('Help <?>', 1, true) ~= nil and lines()[1]:find('Database', 1, true) ~= nil
)
T('line 2 blank', lines()[2] == '')
T(
    'line 3 Database root',
    vim.trim(lines()[3]):find('Database$') ~= nil and node('db'):is_expanded()
)
T(
    'line 4 first source, indented under root',
    lines()[4]:find('pg', 1, true) ~= nil
        and lines()[4]:find('postgresql', 1, true) ~= nil
        and node('src:pg'):get_depth() == 2
)

-- collapsing the root hides sources and stays collapsed after reopen
tree.toggle(node('db'))
T('root collapse hides sources', lines()[4]:find('Consoles', 1, true) ~= nil)
panel.close()
panel.open()
T('root stays collapsed after reopen', lines()[4]:find('Consoles', 1, true) ~= nil)
tree.toggle(node('db'))
T('root expands again', LINE_OF('lite') ~= nil)

-- pgsql: source -> schemas -> groups -> table -> columns/keys/indexes
expand('src:pg')
T('pg schemas listed', has_line('public') and has_line('sales'))
expand('src:pg/s:public')
T(
    'pg groups with counts',
    has_line('Tables (2)') and has_line('Views (1)') and has_line('Sequences (1)')
)
expand('src:pg/s:public/g:tables')
T('pg tables listed', has_line('orders') and has_line('users'))
expand('src:pg/s:public/g:tables/users')
T('table groups', has_line('Columns (2)') and has_line('Keys (1)') and has_line('Indexes'))
expand('src:pg/s:public/g:tables/users/g:columns')
T(
    'column detail',
    has_line("id integer NOT NULL = nextval('users_id_seq')") and has_line('email text')
)
expand('src:pg/s:public/g:tables/users/g:keys')
T('key line', has_line('PRIMARY KEY (id) users_pkey'))
expand('src:pg/s:public/g:tables/users/g:indexes')
T('empty indexes', has_line('(none)'))

-- collapse hides children; expand state is kept on reopen
tree.toggle(node('src:pg/s:public/g:tables/users/g:columns'))
T('collapse hides columns', not has_line('email text'))
local n = #calls
panel.close()
panel.open()
T('reopen keeps expanded nodes', has_line('Columns (2)') and has_line('PRIMARY KEY (id)'))
T('reopen uses cache (no new queries)', #calls == n)

-- refresh reloads the table only
vim.api.nvim_win_set_cursor(
    select(2, panel.handles()),
    { select(2, tree._state().tree:get_node('src:pg/s:public/g:tables/users')), 0 }
)
tree.refresh_node()
SETTLE(80)
T('refresh runs 3 table queries', #calls == n + 3)

-- sqlite: no schema level
expand('src:lite')
T(
    'sqlite groups directly under source',
    node('src:lite/g:tables') ~= nil and node('src:lite/s:main') == nil
)

-- mysql: stub argv (needs vim-dadbod otherwise)
require('dbms.drivers.mysql').argv = function(_, sql)
    return { 'mysql', sql }
end
expand('src:my')
T('mysql groups directly under source', node('src:my/g:tables') ~= nil)

-- oracle: unsupported
expand('src:ora')
T('oracle unsupported message', has_line('browsing not supported yet'))

-- Consoles section: source → console files
local console = require('dbms.console')
vim.fn.mkdir(console.dir('lite'), 'p')
vim.fn.writefile({ 'select 1;' }, console.dir('lite') .. '/a.sql')
vim.fn.writefile({}, console.dir('lite') .. '/b.sql')
tree.render()
T('consoles root after database', node('consoles') ~= nil and (LINE_OF('Consoles') or 0) > (LINE_OF('Database') or 99))
expand('con:lite')
T(
    'console files listed',
    node('con:lite/a.sql') ~= nil
        and node('con:lite/b.sql') ~= nil
        and node('con:lite/a.sql').path == console.dir('lite') .. '/a.sql'
)
T('source without consoles shows hint', node('con:my') ~= nil)
expand('con:my')
T('empty consoles hint', has_line('none: press n'))
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('a.sql'), 0 })
require('dbms.ui.actions').enter()
T(
    'enter opens console file',
    vim.api.nvim_buf_get_name(0) == console.dir('lite') .. '/a.sql' and vim.b.db == 'sqlite:/tmp/x.db'
)
-- r on a console file renames it (and its open buffer)
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('a.sql'), 0 })
local input = vim.ui.input
vim.ui.input = function(_, cb)
    cb('renamed')
end
require('dbms.ui.actions').rename_source()
local renamed = console.dir('lite') .. '/renamed.sql'
T(
    'r renames console file',
    vim.fn.filereadable(renamed) == 1
        and vim.fn.filereadable(console.dir('lite') .. '/a.sql') == 0
        and node('con:lite/renamed.sql') ~= nil
)
T('open buffer follows rename', vim.fn.bufnr(renamed) ~= -1 and vim.fn.bufnr(console.dir('lite') .. '/a.sql') == -1)
vim.api.nvim_win_set_cursor(0, { LINE_OF('b.sql'), 0 })
require('dbms.ui.actions').rename_source()
T('rename onto existing name refused', vim.fn.filereadable(console.dir('lite') .. '/b.sql') == 1)
vim.ui.input = input

-- d on a console file deletes it and wipes its buffer
local confirm = vim.fn.confirm
vim.fn.confirm = function()
    return 1
end
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('renamed.sql'), 0 })
require('dbms.ui.actions').delete_source()
vim.fn.confirm = confirm
T(
    'd deletes console file',
    vim.fn.filereadable(renamed) == 0 and vim.fn.bufnr(renamed) == -1 and node('con:lite/renamed.sql') == nil
)
T('d on console keeps the source', require('dbms.sources').get('lite') ~= nil and node('con:lite/b.sql') ~= nil)
T('source rename untouched', require('dbms.sources').get('lite') ~= nil)

-- Diagrams section: .dbml files, after Consoles
local diagram = require('dbms.diagram')
tree.render()
T('diagrams root after consoles', node('diagrams') ~= nil and (LINE_OF('Diagrams') or 0) > (LINE_OF('Consoles') or 99))
T('empty diagrams hint', node('diagrams/empty') ~= nil)
vim.fn.mkdir(diagram.root(), 'p')
vim.fn.writefile({ 'Table users {}' }, diagram.root() .. '/a.dbml')
vim.fn.writefile({}, diagram.root() .. '/notes.txt')
tree.render()
T(
    'diagram files listed',
    node('diagrams/a.dbml') ~= nil
        and node('diagrams/a.dbml').path == diagram.root() .. '/a.dbml'
        and node('diagrams/notes.txt') == nil
)
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('a.dbml'), 0 })
require('dbms.ui.actions').enter()
T('enter opens diagram file', vim.api.nvim_buf_get_name(0) == diagram.root() .. '/a.dbml')

-- n in the Diagrams section creates a .dbml file
input = vim.ui.input
vim.ui.input = function(_, cb)
    cb('erd')
end
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('Diagrams'), 0 })
require('dbms.ui.actions').new_console()
SETTLE()
local erd = diagram.root() .. '/erd.dbml'
T('n on diagrams creates file', vim.fn.filereadable(erd) == 1 and vim.api.nvim_buf_get_name(0) == erd)
T('new diagram listed', node('diagrams/erd.dbml') ~= nil)

-- r / d on a diagram file
vim.ui.input = function(_, cb)
    cb('schema')
end
vim.api.nvim_set_current_win(select(2, panel.handles()))
vim.api.nvim_win_set_cursor(0, { LINE_OF('erd.dbml'), 0 })
require('dbms.ui.actions').rename_source()
local schema = diagram.root() .. '/schema.dbml'
T('r renames diagram', vim.fn.filereadable(schema) == 1 and vim.fn.filereadable(erd) == 0 and node('diagrams/schema.dbml') ~= nil)
vim.ui.input = input
confirm = vim.fn.confirm
vim.fn.confirm = function()
    return 1
end
vim.api.nvim_win_set_cursor(0, { LINE_OF('schema.dbml'), 0 })
require('dbms.ui.actions').delete_source()
vim.fn.confirm = confirm
T('d deletes diagram', vim.fn.filereadable(schema) == 0 and node('diagrams/schema.dbml') == nil)

tree.forget_source('lite')
T('forget clears console expand state', not tree._state().expanded['con:lite'])

-- errors become error nodes
runner.run = function(_, cb)
    vim.schedule(function()
        cb({ ok = false, err = 'connection refused' })
    end)
end
tree.forget_source('pg')
expand('src:pg')
T('error node', has_line('connection refused'))

-- forget + render after delete
sources.delete('pg')
tree.forget_source('pg')
tree.render()
T('deleted source gone', not has_line('connection refused') and node('src:pg') == nil)
panel.close()
DONE()
