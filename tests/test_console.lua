dofile('tests/helper.lua')
local dir = TMP_CONFIG()
local console = require('dbms.console')
local sources = require('dbms.sources')
local panel = require('dbms.ui.panel')

sources.add('dev', 'postgresql://u@h/dev')
local src = sources.get('dev')
console.setup()

panel.open()
local _, pwin = panel.handles()
vim.api.nvim_win_set_cursor(pwin, { 3, 0 })

-- o with no consoles creates console.sql in the editor window, not the panel
require('dbms.ui.actions').open_console()
local path = vim.api.nvim_buf_get_name(0)
T(
    'o creates console.sql',
    path == dir .. '/console/dev/console.sql' and vim.fn.filereadable(path) == 1
)
T('opened outside the panel', vim.api.nvim_get_current_win() ~= pwin)
T('b:db set', vim.b.db == 'postgresql://u@h/dev')
T('filetype sql', vim.bo.filetype == 'sql')
T('run keymap in visual mode', not vim.tbl_isempty(vim.fn.maparg('<CR>', 'x', false, true)))
T('no run keymap in normal mode', vim.tbl_isempty(vim.fn.maparg('<CR>', 'n', false, true)))
T('visual keymap runs :DB on the range', vim.fn.maparg('<CR>', 'x') == ':DB<CR>')

-- n: new console with a name
vim.api.nvim_set_current_win(pwin)
local real_input = vim.ui.input
vim.ui.input = function(opts, cb)
    T('n asks for a console name', opts.prompt == 'Console name: ')
    cb('reports/q1')
end
require('dbms.ui.actions').new_console()
vim.ui.input = real_input
T('n creates named console', vim.api.nvim_buf_get_name(0) == dir .. '/console/dev/reports_q1.sql')
T('named console bound', vim.b.db == 'postgresql://u@h/dev')

-- o now opens the most recently opened console
vim.uv.fs_utime(dir .. '/console/dev/console.sql', os.time() - 100, os.time() - 100)
vim.api.nvim_set_current_win(pwin)
require('dbms.ui.actions').open_console()
T('o opens most recent', vim.api.nvim_buf_get_name(0) == dir .. '/console/dev/reports_q1.sql')
T(
    'list newest first',
    console.list('dev')[1]:find('reports_q1', 1, true) ~= nil and #console.list('dev') == 2
)

-- n cancelled / empty does nothing
vim.ui.input = function(_, cb)
    cb('')
end
local before = #console.list('dev')
console.new(src)
vim.ui.input = real_input
T('empty name does nothing', #console.list('dev') == before)

-- re-reading a console file binds it again (BufReadPost)
vim.cmd('bwipeout! ' .. vim.fn.bufnr(dir .. '/console/dev/console.sql'))
vim.cmd('edit ' .. dir .. '/console/dev/console.sql')
T('reopened file rebound', vim.b.db == 'postgresql://u@h/dev')

-- rename moves the console folder
console.rename_dir('dev', 'prod')
T(
    'rename_dir',
    vim.fn.isdirectory(dir .. '/console/prod') == 1
        and vim.fn.isdirectory(dir .. '/console/dev') == 0
)

-- <CR> query: fake :DB to capture what would run
vim.cmd([[command! -range=% DB let g:dbms_ran = getline(<line1>, <line2>)]])
sources.add('lite', 'sqlite:/tmp/x.db')
console.query(sources.get('lite'), nil, 'users')
T('query buffer name', vim.api.nvim_buf_get_name(0):find('dbms://lite/users.sql', 1, true) ~= nil)
T('query runs select', vim.g.dbms_ran and vim.g.dbms_ran[1] == 'SELECT * FROM "users" LIMIT 100;')
T('query buffer bound', vim.b.db == 'sqlite:/tmp/x.db' and vim.bo.filetype == 'sql')
console.query(sources.get('lite'), nil, 'users')
T('query reuses buffer', #vim.tbl_filter(function(b)
    return vim.api.nvim_buf_get_name(b):find('dbms://lite/users.sql', 1, true) ~= nil
end, vim.api.nvim_list_bufs()) == 1)
panel.close()
DONE()
