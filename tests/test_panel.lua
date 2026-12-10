dofile('tests/helper.lua')
TMP_CONFIG()
local panel = require('dbms.ui.panel')
local sources = require('dbms.sources')

sources.add('dev', 'postgresql://u@h/dev')
local editor_win = vim.api.nvim_get_current_win()

vim.cmd('Dbms')
local buf, win = panel.handles()
T(':Dbms opens panel', panel.is_open() and win ~= editor_win)
T('panel on the right', vim.fn.win_screenpos(win)[2] > vim.fn.win_screenpos(editor_win)[2])
T('panel width', vim.api.nvim_win_get_width(win) == 40)
T('filetype', vim.bo[buf].filetype == 'dbms-panel')
T('cursor on line 3', vim.api.nvim_win_get_cursor(win)[1] == 3)
T('not modifiable', vim.bo[buf].modifiable == false)

-- every keymap is mapped
local mapped = true
for _, km in ipairs(panel.keymaps()) do
    for _, key in ipairs(km.keys) do
        local m = vim.fn.maparg(key, 'n', false, true)
        if vim.tbl_isempty(m) or m.buffer ~= 1 then
            mapped = false
            print('unmapped ' .. key)
        end
    end
end
T('all keymaps mapped', mapped)
local keys = {}
for _, km in ipairs(panel.keymaps()) do
    vim.list_extend(keys, km.keys)
end
for _, k in ipairs({ '<Tab>', '<CR>', 'o', 'n', 'A', 'r', 'd', 'R', '?', 'q' }) do
    T('keymap ' .. k, vim.tbl_contains(keys, k))
end

-- help popup lists every key
require('dbms.ui.help').open()
local help = require('dbms.ui.help')
T('help opens', help.is_open())
local hbuf = vim.api.nvim_get_current_buf()
local text = table.concat(vim.api.nvim_buf_get_lines(hbuf, 0, -1, false), '\n')
T(
    'help lists keys',
    text:find('Add source', 1, true) ~= nil and text:find('New console', 1, true) ~= nil
)
help.close(true)
T('help closes', not help.is_open())

-- switching buffer inside the panel (bufferline go_to, :b, :e) goes to the editor window
local other = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(other, 'other-file.txt')
vim.api.nvim_set_current_win(win)
local ok, err = pcall(vim.api.nvim_set_current_buf, other)
T('set_current_buf in panel does not error', ok)
if not ok then
    print(err)
end
SETTLE()
T('panel keeps its buffer', vim.api.nvim_win_get_buf(win) == buf and panel.is_open())
T('buffer moved to editor window', vim.api.nvim_win_get_buf(editor_win) == other)
T('editor window focused', vim.api.nvim_get_current_win() == editor_win)
vim.api.nvim_set_current_win(win)
vim.cmd('edit dbms-edit-test.txt')
SETTLE()
T(
    ':e in panel opens in editor window',
    vim.api.nvim_win_get_buf(win) == buf
        and vim.api
                .nvim_buf_get_name(vim.api.nvim_win_get_buf(editor_win))
                :find('dbms-edit-test.txt', 1, true)
            ~= nil
)
T(
    'panel still renders',
    vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]:find('Help <?>', 1, true) ~= nil
)

-- toggle closes
vim.cmd('Dbms')
T(':Dbms toggles closed', not panel.is_open() and not vim.api.nvim_buf_is_valid(buf))

-- :bd in the panel detaches cleanly, and :Dbms reopens
vim.cmd('Dbms')
buf = panel.handles()
vim.cmd('bdelete ' .. buf)
SETTLE()
T(':bd detaches', not panel.is_open())
vim.cmd('Dbms')
T('reopens after :bd', panel.is_open())

-- A: add source flow with stubbed pickers
local real_select, real_input = vim.ui.select, vim.ui.input
local prompts = {}
vim.ui.select = function(items, opts, cb)
    T(
        'driver picker shows 5 drivers',
        #items == 5 and opts.format_item(items[2]) == 'pgsql  postgresql://'
    )
    cb(items[4]) -- sqlite
end
local answers = { '/tmp/shop.db', nil }
vim.ui.input = function(opts, cb)
    table.insert(prompts, opts)
    if opts.prompt:find('url', 1, true) then
        cb(opts.default .. '/tmp/shop.db')
    else
        cb(opts.default)
    end
end
require('dbms.ui.actions').add_source()
T('url prompt prefilled', prompts[1] and prompts[1].default == 'sqlite:')
T('name default from url', prompts[2] and prompts[2].default == 'shop')
T('source saved', sources.get('shop') and sources.get('shop').url == 'sqlite:/tmp/shop.db')
local lines = vim.api.nvim_buf_get_lines(panel.handles(), 0, -1, false)
T('new source rendered', table.concat(lines, '\n'):find('shop', 1, true) ~= nil)

-- r: rename source under cursor
local _, pwin = panel.handles()
vim.api.nvim_win_set_cursor(pwin, { 4, 0 }) -- dev is line 3, shop line 4
vim.ui.input = function(_, cb)
    cb('store')
end
require('dbms.ui.actions').rename_source()
T('renamed', sources.get('store') ~= nil and sources.get('shop') == nil)

-- d: delete with confirm stubbed
local real_confirm = vim.fn.confirm
vim.fn.confirm = function()
    return 1
end
vim.api.nvim_win_set_cursor(pwin, { 4, 0 })
require('dbms.ui.actions').delete_source()
T('deleted', sources.get('store') == nil and #sources.list() == 1)
vim.fn.confirm = real_confirm
-- A encodes the password, and rejects urls dadbod cannot parse
local warned = {}
local real_notify = vim.notify
vim.notify = function(msg)
    table.insert(warned, msg)
end
-- fake db#url#parse on the rtp: opaque + fragment when the url has a raw #, else a host
local fake = vim.fn.tempname()
vim.fn.mkdir(fake .. '/autoload/db', 'p')
vim.fn.writefile({
    'function! db#url#parse(url) abort',
    "  if a:url =~# '#'",
    "    return {'scheme': 'postgresql', 'opaque': '//x', 'fragment': 'y'}",
    '  endif',
    "  return {'scheme': 'postgresql', 'host': 'localhost'}",
    'endfunction',
}, fake .. '/autoload/db/url.vim')
vim.opt.rtp:append(fake)
local typed
vim.ui.select = function(items, _, cb)
    cb(items[2]) -- pgsql
end
vim.ui.input = function(opts, cb)
    if opts.prompt:find('url', 1, true) then
        cb(typed)
    else
        cb('enc')
    end
end
typed = 'postgresql://user:p@ss@localhost/db'
require('dbms.ui.actions').add_source()
T(
    'password encoded on add',
    sources.get('enc') and sources.get('enc').url == 'postgresql://user:p%40ss@localhost/db'
)
sources.delete('enc')
-- normalize encodes a # in the password, so put the # in the host part instead
typed = 'postgresql://localhost#bad/db'
require('dbms.ui.actions').add_source()
T(
    'unparsable url rejected',
    sources.get('enc') == nil and #warned == 1 and warned[1]:find('invalid url', 1, true) ~= nil
)
vim.notify = real_notify
vim.fn.delete(fake, 'rf')
vim.ui.select, vim.ui.input = real_select, real_input

T(
    'default name helper',
    require('dbms.ui.actions').default_name('mysql://root@localhost', 'mysql') == 'mysql'
        and require('dbms.ui.actions').default_name('postgresql://u@h:5432/app?ssl=1', 'pgsql')
            == 'app'
)

vim.cmd('Dbms')
DONE()
