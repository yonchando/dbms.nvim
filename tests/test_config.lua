dofile('tests/helper.lua')
local c = require('dbms.config')

local o = c.setup()
T('nil opts = defaults', vim.deep_equal(o, c.defaults))
T(
    'ui defaults',
    o.ui.enabled and o.ui.position == 'right' and #o.ui.drivers == 5 and o.ui.console.run == '<CR>'
)

o = c.setup({ dadbod = { enabled = false } })
T('dadbod off ignores ui and completion', not o.ui.enabled and not o.completion.enabled)

o = c.setup({
    dadbod = { enabled = false },
    ui = { enabled = true },
    completion = { enabled = true },
})
T('dadbod off wins over explicit ui/completion', not o.ui.enabled and not o.completion.enabled)

o = c.setup({ completion = { enabled = false } })
T('completion off keeps dadbod', o.dadbod.enabled)

o = c.setup({ completion = { filetypes = { 'sql' } } })
T('filetypes list replaced', vim.deep_equal(o.completion.filetypes, { 'sql' }))

o = c.setup({ ui = { drivers = { { name = 'pg', url = 'postgres://' } } } })
T('drivers list replaced', #o.ui.drivers == 1 and o.ui.drivers[1].name == 'pg')

T('defaults untouched', #c.defaults.completion.filetypes == 3 and c.defaults.dadbod.enabled == true)
DONE()
