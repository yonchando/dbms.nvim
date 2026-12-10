dofile('tests/helper.lua')
T('dbml filetype detected', vim.filetype.match({ filename = 'schema.dbml' }) == 'dbml')
T(':DbmsInstallParser exists', vim.fn.exists(':DbmsInstallParser') == 2)

-- Fake nvim-treesitter (main) parser table.
package.loaded['nvim-treesitter.parsers'] = {}
local ts = require('dbms.treesitter')
ts.register()
local p = package.loaded['nvim-treesitter.parsers'].dbml
T('parser registered', p and p.install_info.url == 'https://github.com/yonchando/tree-sitter-dbml')
T('queries dir set', p and p.install_info.queries == 'queries')

-- TSUpdate reload re-adds the entry.
package.loaded['nvim-treesitter.parsers'] = {}
vim.api.nvim_exec_autocmds('User', { pattern = 'TSUpdate' })
T('re-registered on TSUpdate', package.loaded['nvim-treesitter.parsers'].dbml ~= nil)

-- Fake nvim-treesitter master.
local configs = {}
package.loaded['nvim-treesitter.parsers'] = {
    get_parser_configs = function()
        return configs
    end,
}
ts.register()
T('master branch config', configs.dbml and configs.dbml.install_info.files[1] == 'src/parser.c')
DONE()
