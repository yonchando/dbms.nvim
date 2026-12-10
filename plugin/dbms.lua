if vim.g.loaded_dbms_nvim then
    return
end
vim.g.loaded_dbms_nvim = true

vim.filetype.add({ extension = { dbml = 'dbml' } })

require('dbms.treesitter').register()

vim.api.nvim_create_user_command('DbmsInstallParser', function()
    require('dbms.treesitter').install()
end, {
    desc = 'dbms.nvim: install the tree-sitter-dbml parser with nvim-treesitter',
})
