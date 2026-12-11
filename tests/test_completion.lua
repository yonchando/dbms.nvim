dofile('tests/helper.lua')
local dbml = require('dbms.completion.dbml')
local has_parser = require('dbms.treesitter').has_parser()

local SCHEMA = {
    'enum core.status {',
    '  active',
    '  inactive',
    '}',
    'TablePartial stamps {',
    '  created_at timestamp',
    '}',
    'Table core.users as U {',
    '  id int [pk]',
    '  "full name" varchar',
    '  ~stamps',
    '}',
    'Table posts {',
    '  id int',
    '  user_id int',
    '}',
}

---Items at the `|` in `tail` (appended after SCHEMA).
---@param tail string[]
---@return table<string, table> by label, integer start, string[] labels
local function at(tail)
    local lines = vim.list_extend(vim.deepcopy(SCHEMA), tail)
    local row, col
    for i, l in ipairs(lines) do
        local c = l:find('|', 1, true)
        if c then
            row, col = i - 1, c - 1
            lines[i] = l:sub(1, c - 1) .. l:sub(c + 1)
        end
    end
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    local items, start = dbml.items(buf, row, col)
    local by, labels = {}, {}
    for _, it in ipairs(items) do
        by[it.label] = it
        table.insert(labels, it.label)
    end
    return by, start, labels
end

local function has(by, list)
    for _, l in ipairs(list) do
        if not by[l] then
            print('  missing: ' .. l)
            return false
        end
    end
    return true
end

local by, start, labels

-- Keywords, types, settings: no parser needed.
by = at({ 'Ta|' })
T(
    'top-level keywords',
    has(by, { 'Table', 'Ref', 'enum', 'TableGroup', 'Project', 'TablePartial' })
)
T('keyword snippet', by.Table and by.Table.snippet:find('Table ${1:name}', 1, true) ~= nil)

by = at({ 'Table t {', '  |' })
T('table body keywords', has(by, { 'indexes', 'checks', 'Note', 'records' }) and not by.Table)

by, start = at({ 'Table t {', '  name var|' })
T('column types', has(by, { 'varchar', 'integer', 'timestamp' }))
T('type start col', start == #'  name ')

by = at({ 'Table t {', '  "my col" |' })
T('types after quoted column', has(by, { 'text' }))

by, start = at({ 'Table t {', '  id int [pk, not n|' })
T(
    'column settings',
    has(by, { 'not null', 'unique', 'default:', 'ref:' }) and not by['headercolor:']
)
T('multi-word setting replaces from segment start', start == #'  id int [pk, ')
T('valued setting inserts colon', by['default:'] and by['default:'].insert_text == 'default: ')

by = at({ 'Table t [|' })
T('table header settings', has(by, { 'headercolor:', 'note:' }) and not by.pk)

by = at({ 'Table t {', '  indexes {', '    (a, b) [|' })
T('index settings', has(by, { 'unique', 'name:', 'type:' }) and not by.increment)

by = at({ 'Ref: posts.user_id > users.id [|' })
T('ref settings', has(by, { 'delete:', 'update:' }))

by, start = at({ 'Ref: posts.user_id > users.id [delete: set n|' })
T('delete actions', has(by, { 'cascade', 'set null', 'no action' }))
T('action start col', start == #'Ref: posts.user_id > users.id [delete: ')

by = at({ 'Table t {', '  indexes {', '    (a) [type: |' })
T('index types', has(by, { 'btree', 'hash' }))

by = at({ "Table t { note text [note: 'a|" })
T('nothing inside a string', next(by) == nil)
by = at({ 'Table t {', '  id int // a |' })
T('nothing inside a comment', next(by) == nil)

if not has_parser then
    T('dbml parser missing: symbol checks skipped', true)
else
    by = at({ 'Ref: posts.user_id > |' })
    T('ref tables', has(by, { 'posts', 'core.users', 'U' }))

    by, start, labels = at({ 'Ref: posts.user_id > core.users.|' })
    T(
        'columns after schema.table.',
        has(by, { 'id', '"full name"', 'created_at' }) and not by.user_id
    )
    T('column start after the dot', start == #'Ref: posts.user_id > core.users.')

    by = at({ 'Ref: U.|' })
    T('columns after alias', has(by, { 'id', 'created_at' }))

    by = at({ 'Ref {', '  posts.|' })
    T('ref block columns', has(by, { 'id', 'user_id' }))

    by = at({ 'Table c {', '  post_id int [ref: > posts.|' })
    T('inline ref columns', has(by, { 'id', 'user_id' }))

    by = at({ 'Table c {', '  post_id int [ref: > |' })
    T('inline ref tables', has(by, { 'posts', 'U' }))

    by = at({ 'Table c {', '  ~|' })
    T('partials after ~', has(by, { 'stamps' }))

    by = at({ 'Table c {', '  s core.|' })
    T('enum types', has(by, { 'core.status' }))

    by = at({ 'Table posts2 {', '  id int', '  title text', '  indexes {', '    (|' })
    T('index columns of enclosing table', has(by, { 'id', 'title' }))

    by = at({ 'TableGroup g {', '  |' })
    T('table group tables', has(by, { 'posts', 'core.users', 'Note' }))

    by = at({ 'records posts(|' })
    T('records columns', has(by, { 'id', 'user_id' }))

    by = at({ 'records core.users(id) {', '  1, status.|' })
    T('enum values in records', has(by, { 'active', 'inactive' }))
end

-- Engines.
local completion = require('dbms.completion')
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'Table t {', '  id int [not n' })
local items = completion.lsp_items(buf, 1, 15)
local nn
for _, it in ipairs(items) do
    if it.label == 'not null' then
        nn = it
    end
end
T(
    'lsp item: textEdit over the typed words',
    nn
        and nn.textEdit.range.start.character == 10
        and nn.textEdit.range['end'].character == 15
        and nn.kind == vim.lsp.protocol.CompletionItemKind.Property
)

-- blink.cmp (fake)
local providers, ft_sources = {}, {}
package.loaded['blink.cmp'] = {
    add_source_provider = function(id, cfg)
        providers[id] = cfg
    end,
    add_filetype_source = function(ft, id)
        ft_sources[ft] = id
    end,
}
require('dbms.config').setup({ completion = { engine = 'auto' } })
T('blink picked', completion.setup() == 'blink')
T('blink provider added', providers.dbml and providers.dbml.module == 'dbms.completion.blink')
T('blink filetype source', ft_sources.dbml == 'dbml')
local got
require('dbms.completion.blink')
    .new()
    :get_completions({ bufnr = buf, cursor = { 2, 15 } }, function(r)
        got = r
    end)
T('blink v1 context (cursor)', got and #got.items > 0 and got.is_incomplete_forward == false)
got = nil
require('dbms.completion.blink')
    .new()
    :get_completions({ bufnr = buf, pos = { row = 1, col = 15 } }, function(r)
        got = r
    end)
T('blink v2 context (pos)', got and #got.items > 0)
package.loaded['blink.cmp'] = nil

-- omnifunc
require('dbms.config').setup({ completion = { engine = 'omni' } })
T('omni picked', completion.setup() == 'omni')
vim.cmd('filetype on')
local path = vim.fn.tempname() .. '.dbml'
vim.fn.writefile({ 'Table t {', '  id int [un' }, path)
vim.cmd.edit(path)
T('omnifunc set', vim.bo.omnifunc:find('dbms.completion') ~= nil)
vim.api.nvim_win_set_cursor(0, { 2, 13 })
local s = completion.omnifunc(1, '')
local words = completion.omnifunc(0, 'un')
T('omni findstart', s == 10)
T('omni filters by base', #words == 1 and words[1].word == 'unique')
vim.fn.delete(path)

-- dadbod off keeps DBML completion.
local o = require('dbms.config').setup({ dadbod = { enabled = false } })
T('dadbod off keeps dbml completion', not o.completion.enabled and o.completion.dbml.enabled)

DONE()
