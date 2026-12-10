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

vim.api.nvim_create_user_command('Dbms', function()
    if not require('dbms.config').options.ui.enabled then
        vim.notify('dbms.nvim: the database panel is disabled (ui.enabled)', vim.log.levels.WARN)
        return
    end
    require('dbms.ui.panel').toggle()
end, {
    desc = 'dbms.nvim: toggle the database panel',
})
