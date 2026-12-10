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
vim.api.nvim_win_set_cursor(pwin, { LINE_OF('dev'), 0 })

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
T(
    'visual keymap runs the selection',
    vim.fn.maparg('<CR>', 'x'):find('run_selection', 1, true) ~= nil
)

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

-- o again on a modified, visible console: no E37, same window, changes kept
local cwin = vim.api.nvim_get_current_win()
vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'select 42;' })
vim.api.nvim_set_current_win(pwin)
local ok_reopen, err_reopen = pcall(require('dbms.ui.actions').open_console)
T('reopen modified console: no error', ok_reopen)
if not ok_reopen then
    print(err_reopen)
end
T('reopen goes to the same window', vim.api.nvim_get_current_win() == cwin)
T(
    'unsaved changes kept',
    vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'select 42;' and vim.bo.modified
)
T(
    'recent recorded in .recent',
    vim.fn.readfile(dir .. '/console/dev/.recent')[1] == 'reports_q1.sql'
)
vim.cmd('silent write')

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
vim.cmd(
    [[command! -range=% DB let g:dbms_ran = getline(<line1>, <line2>) | let g:dbms_mods = <q-mods>]]
)
sources.add('lite', 'sqlite:/tmp/x.db')
console.query(sources.get('lite'), nil, 'users')
T('query buffer name', vim.api.nvim_buf_get_name(0):find('dbms://lite/users.sql', 1, true) ~= nil)
T('query runs select', vim.g.dbms_ran and vim.g.dbms_ran[1] == 'SELECT * FROM "users" LIMIT 100;')
T('query results at the bottom (botright)', vim.g.dbms_mods == 'botright')
T('query buffer bound', vim.b.db == 'sqlite:/tmp/x.db' and vim.bo.filetype == 'sql')
console.query(sources.get('lite'), nil, 'users')
T('query reuses buffer', #vim.tbl_filter(function(b)
    return vim.api.nvim_buf_get_name(b):find('dbms://lite/users.sql', 1, true) ~= nil
end, vim.api.nvim_list_bufs()) == 1)

-- run_selection: selected lines, botright, clears a stale previewwindow flag
local qbuf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(qbuf, 0, -1, false, { 'select 1;', 'select 2;', 'select 3;' })
vim.wo.previewwindow = true
vim.fn.setpos("'<", { qbuf, 2, 1, 0 })
vim.fn.setpos("'>", { qbuf, 3, 1, 0 })
console.run_selection()
T('selection runs selected lines', vim.deep_equal(vim.g.dbms_ran, { 'select 2;', 'select 3;' }))
T('selection uses botright', vim.g.dbms_mods == 'botright')
T('stale previewwindow cleared', vim.wo.previewwindow == false)

-- every ui.console.result value maps to a modifier; bad values fall back to bottom
local cfg = require('dbms.config').options.ui.console
local want = {
    bottom = 'botright',
    top = 'topleft',
    right = 'vertical rightbelow',
    left = 'vertical leftabove',
    tab = 'tab',
}
for value, mods in pairs(want) do
    cfg.result = value
    T('result ' .. value .. ' -> ' .. mods, console.result_mods() == mods)
end
local notes = {}
local real_notify = vim.notify
vim.notify = function(m)
    table.insert(notes, m)
end
cfg.result = 'sideways'
T('bad result falls back to bottom', console.result_mods() == 'botright' and #notes == 1)
console.result_mods()
T('bad result warns once', #notes == 1)
vim.notify = real_notify
cfg.result = 'bottom'

-- target_window never picks a preview (result) window or a dbout buffer
vim.cmd('only')
local main = vim.api.nvim_get_current_win()
vim.cmd('split')
local res_win = vim.api.nvim_get_current_win()
vim.wo[res_win].previewwindow = true
T('target skips preview window', console.target_window() == main)
vim.wo[res_win].previewwindow = false
local out = vim.api.nvim_create_buf(false, true)
vim.bo[out].filetype = 'dbout'
vim.api.nvim_win_set_buf(res_win, out)
vim.api.nvim_set_current_win(res_win)
T('target skips dbout window', console.target_window() == main)

-- query from the panel while the previous window is the result window: query not put there
vim.wo[res_win].previewwindow = true
panel.open()
local _, pw = panel.handles()
vim.api.nvim_set_current_win(res_win)
vim.api.nvim_set_current_win(pw)
console.query(sources.get('lite'), nil, 'orders')
T(
    'query not opened in the result window',
    vim.api.nvim_get_current_win() ~= res_win and vim.api.nvim_win_get_buf(res_win) == out
)
panel.close()
DONE()
