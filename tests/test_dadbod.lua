dofile('tests/helper.lua')
local c = require('dbms.config')
local d = require('dbms.dadbod')

local added
local function stub(specs, opts)
    added = { specs = specs, opts = opts }
end

c.setup({
    ui = { config = { use_nerd_fonts = 0, save_location = '/tmp/x' } },
    completion = { engine = 'omni' },
    dbs = { dev = 'sqlite:/tmp/dev.db' },
})
d.setup(stub)
T('all three specs added', added and #added.specs == 3)
T('vim.pack confirm=false', added and added.opts.confirm == false)
T('db_ui_use_nerd_fonts set', vim.g.db_ui_use_nerd_fonts == 0)
T('db_ui_save_location set', vim.g.db_ui_save_location == '/tmp/x')
T('db_ui_winwidth default', vim.g.db_ui_winwidth == 40)
T('vim.g.dbs set', vim.g.dbs and vim.g.dbs.dev == 'sqlite:/tmp/dev.db')

vim.cmd('enew | setfiletype sql')
T('omnifunc set for sql', vim.bo.omnifunc == 'vim_dadbod_completion#omni')

added = nil
c.setup({ ui = { enabled = false }, completion = { enabled = false } })
d.setup(stub)
T('only dadbod added', added and #added.specs == 1 and added.specs[1]:find('vim%-dadbod$') ~= nil)

added = nil
c.setup({ dadbod = { enabled = false } })
d.setup(stub)
T('nothing added when dadbod off', added == nil)

-- lazy.nvim: never install, warn about missing plugins.
local notes = {}
vim.notify = function(msg, level)
    table.insert(notes, { msg = msg, level = level })
end
local pack_calls = 0
vim.pack = vim.pack or {}
local real_add = vim.pack.add
vim.pack.add = function()
    pack_calls = pack_calls + 1
end
package.loaded['lazy'] = {}

c.setup({ completion = { engine = 'omni' } })
d.setup()
T('lazy: vim.pack.add not called', pack_calls == 0)
T('lazy: one warning', #notes == 1 and notes[1].level == vim.log.levels.WARN)
T(
    'lazy: warning lists missing repos',
    notes[1]
        and notes[1].msg:find("'tpope/vim-dadbod'", 1, true)
        and notes[1].msg:find("'kristijanhusak/vim-dadbod-ui'", 1, true)
        and notes[1].msg:find("'kristijanhusak/vim-dadbod-completion'", 1, true)
)

-- Fake installed plugins on the rtp: no warning.
local dir = vim.fn.tempname()
for _, f in pairs(d.runtime_files) do
    vim.fn.mkdir(vim.fs.dirname(dir .. '/' .. f), 'p')
    vim.fn.writefile({}, dir .. '/' .. f)
end
vim.opt.rtp:append(dir)
notes = {}
d.setup()
T('lazy: installed -> no warning', #notes == 0 and pack_calls == 0)
T('lazy: missing() empty', #d.missing() == 0)

package.loaded['lazy'] = nil
d.setup()
T('no lazy: vim.pack.add called', pack_calls == 1)
vim.pack.add = real_add
vim.fn.delete(dir, 'rf')
DONE()
