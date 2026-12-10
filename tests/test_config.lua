dofile('tests/helper.lua')
local c = require('dbms.config')

local o = c.setup()
T('nil opts = defaults', vim.deep_equal(o, c.defaults))

o = c.setup({ ui = { config = { winwidth = 60 } } })
T('ui.config merged', o.ui.config.winwidth == 60 and o.ui.config.win_position == 'left')

o = c.setup({ dadbod = { enabled = false } })
T('dadbod off ignores ui and completion', not o.ui.enabled and not o.completion.enabled)

o = c.setup({
    dadbod = { enabled = false },
    ui = { enabled = true },
    completion = { enabled = true },
})
T('dadbod off wins over explicit ui/completion', not o.ui.enabled and not o.completion.enabled)

o = c.setup({ ui = { enabled = false } })
T('ui off keeps dadbod and completion', o.dadbod.enabled and o.completion.enabled)

o = c.setup({
    dadbod = { enabled = false },
    ui = { enabled = false },
    completion = { enabled = false },
})
T('all off stays off', o.dadbod.enabled == false)

o = c.setup({ completion = { filetypes = { 'sql' } } })
T('filetypes list replaced', vim.deep_equal(o.completion.filetypes, { 'sql' }))

T('defaults untouched', c.defaults.ui.config.winwidth == 40 and c.defaults.dadbod.enabled == true)
DONE()
