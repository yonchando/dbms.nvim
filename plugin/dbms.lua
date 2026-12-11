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

vim.api.nvim_create_user_command('DbmsFormat', function(cmd)
    local range = cmd.range > 0 and { cmd.line1, cmd.line2 } or nil
    require('dbms.format').format_buf(0, range)
end, {
    range = true,
    desc = 'dbms.nvim: format the DBML buffer (or the definitions in the range)',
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
