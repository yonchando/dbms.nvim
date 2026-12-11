dofile('tests/helper.lua')
local fmt = require('dbms.format')

T(':DbmsFormat exists', vim.fn.exists(':DbmsFormat') == 2)

if not require('dbms.treesitter').has_parser() then
    T('dbml parser missing: formatter checks skipped', true)
    local out, err = fmt.format_text('Table a {}')
    T('missing parser reported', out == nil and err:find('not installed') ~= nil)
    DONE()
    return
end

---@param lines string[]
local function text(lines)
    return table.concat(lines, '\n') .. '\n'
end

---Named node types in document order: the formatter must not drop or add content.
local function shape(src)
    local root = vim.treesitter.get_string_parser(src, 'dbml'):parse()[1]:root()
    local acc = {}
    local function walk(n)
        if n:named() then
            local t = n:type()
            local s = vim.treesitter.get_node_text(n, src)
            table.insert(acc, n:child_count() == 0 and (t .. '=' .. s:gsub('%s+', ' ')) or t)
        end
        for c in n:iter_children() do
            walk(c)
        end
    end
    walk(root)
    return table.concat(acc, ' ')
end

local function check(name, input, expected, opts)
    local out, err = fmt.format_text(input, opts)
    T(name, out == expected)
    if out ~= expected then
        print('--- got (' .. tostring(err) .. ')\n' .. tostring(out) .. '--- want\n' .. expected)
        return
    end
    T(name .. ': idempotent', fmt.format_text(out, opts) == out)
    T(name .. ': same tree', shape(out) == shape(input))
end

check(
    'table: spacing and aligned columns',
    'Table   users as U[headercolor:#fff]{\nid integer[pk,increment]  // the key\n"full name"   varchar( 255 )[not null]\n tags text[]\n\n\n\nNote:\'Users\'}',
    text({
        'Table users as U [headercolor: #fff] {',
        '  id          integer      [pk, increment] // the key',
        '  "full name" varchar(255) [not null]',
        '  tags        text[]',
        '',
        "  Note: 'Users'",
        '}',
    })
)

check(
    'no alignment when disabled, tab indent',
    'Table t {\n  id int [pk]\n  long_name text\n}',
    text({ 'Table t {', '\tid int [pk]', '\tlong_name text', '}' }),
    { align = false, indent = '\t' }
)

check(
    'refs: inline, one-line runs, block',
    'Table posts {\n user_id int [ref:>users.id,not null]\n}\nRef:posts.user_id>users.id[delete:cascade]\nRef fk : a.(x,y) <>  b.(x,y)\nRef blk{\na.id<b.a_id\n}',
    text({
        'Table posts {',
        '  user_id int [ref: > users.id, not null]',
        '}',
        '',
        'Ref: posts.user_id > users.id [delete: cascade]',
        'Ref fk: a.(x, y) <> b.(x, y)',
        '',
        'Ref blk {',
        '  a.id < b.a_id',
        '}',
    })
)

check(
    'enum, indexes, checks, records, partial',
    table.concat({
        "enum s.status{ active  inactive[note:'old'] }",
        'TablePartial ts{created_at timestamp[default:`now()`]}',
        'Table p{',
        'id int',
        '~ts',
        'indexes{(a,b)[unique]',
        '`lower(x)`}',
        "checks{`id > 0`[name:'c']}",
        'records(id){1',
        '2}',
        '}',
        'records p(id,s)[x]{1,status.active}',
    }, '\n'),
    text({
        'enum s.status {',
        '  active',
        "  inactive [note: 'old']",
        '}',
        '',
        'TablePartial ts {',
        '  created_at timestamp [default: `now()`]',
        '}',
        '',
        'Table p {',
        '  id int',
        '  ~ts',
        '  indexes {',
        '    (a, b) [unique]',
        '    `lower(x)`',
        '  }',
        '  checks {',
        "    `id > 0` [name: 'c']",
        '  }',
        '  records (id) {',
        '    1',
        '    2',
        '  }',
        '}',
        '',
        'records p(id, s) [x] {',
        '  1, status.active',
        '}',
    })
)

check(
    'notes and comments kept verbatim',
    "// header\n/* block\n   comment */\nProject x {\n    Note: '''\n    # Title\n      body\n    '''\n}\nNote sticky {'hi'}\nTable e { } // empty",
    text({
        '// header',
        '/* block',
        '   comment */',
        'Project x {',
        "  Note: '''",
        '    # Title',
        '      body',
        "    '''",
        '}',
        '',
        'Note sticky {',
        "  'hi'",
        '}',
        '',
        'Table e {} // empty',
    })
)

check(
    'comment inside a column is left as written',
    'Table t {\n  id int [pk, // why\n    increment]\n  b text\n}',
    text({ 'Table t {', '  id int [pk, // why', '    increment]', '  b text', '}' })
)

-- The grammar's example covers every construct.
local example = vim.fn.expand('~/code/lua/tree-sitter-dbml/examples/example.dbml')
if vim.fn.filereadable(example) == 1 then
    local src = table.concat(vim.fn.readfile(example), '\n')
    local out = fmt.format_text(src)
    T('example: formats', out ~= nil)
    T('example: idempotent', out and fmt.format_text(out) == out)
    T('example: same tree', out and shape(out) == shape(src))
end

local out, err = fmt.format_text('Table a {\n  id int [\n}')
T('syntax error: not formatted', out == nil and err:find('line') ~= nil)
T('empty input', fmt.format_text('') == '')

-- Buffers.
require('dbms.config').setup({ format = { indent = 2 } })
local buf = vim.api.nvim_create_buf(true, false)
local bad = { 'Table a {', '  id int [', '}' }
vim.api.nvim_buf_set_lines(buf, 0, -1, false, bad)
local notified
local notify = vim.notify
vim.notify = function(msg)
    notified = msg
end
T('format_buf: syntax error fails', fmt.format_buf(buf) == false)
vim.notify = notify
T('format_buf: syntax error notified', notified and notified:find('syntax error') ~= nil)
T(
    'format_buf: buffer untouched',
    vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), bad)
)

vim.api.nvim_buf_set_lines(
    buf,
    0,
    -1,
    false,
    { 'Table a{', 'id int', '}', 'Table b{', 'id int', '}' }
)
T('format_buf: range', fmt.format_buf(buf, { 5, 5 }))
T(
    'format_buf: only the touched definition',
    vim.deep_equal(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false),
        { 'Table a{', 'id int', '}', 'Table b {', '  id int', '}' }
    )
)
T('format_buf: whole buffer', fmt.format_buf(buf))
T(
    'format_buf: formatted',
    vim.deep_equal(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false),
        { 'Table a {', '  id int', '}', '', 'Table b {', '  id int', '}' }
    )
)

-- gq through 'formatexpr', set on FileType.
vim.cmd('filetype on')
require('dbms.treesitter').setup()
local path = vim.fn.tempname() .. '.dbml'
vim.fn.writefile({ 'Table c{', 'id int', '}' }, path)
vim.cmd.edit(path)
T('formatexpr set', vim.bo.formatexpr:find('dbms.format') ~= nil)
vim.cmd('normal! gggqG')
T(
    'gq formats',
    vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { 'Table c {', '  id int', '}' })
)
vim.cmd('silent! undo')
T('one undo step', vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'Table c{')

vim.cmd('%DbmsFormat')
T(':DbmsFormat formats', vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'Table c {')
vim.cmd('silent! undo')

require('dbms.config').setup({ format = { indent = 2, on_save = true } })
vim.cmd.edit()
vim.cmd('silent write')
T('on_save formats', vim.deep_equal(vim.fn.readfile(path), { 'Table c {', '  id int', '}' }))
vim.fn.delete(path)

DONE()
