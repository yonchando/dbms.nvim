---Database panel lifecycle (nui.split), adapted from docker.nvim's panel.
---
---Open state is always derived from live window/buffer validity, never stored as a
---boolean. Closing the panel from outside (:bd, :q, <C-w>c, ...) drops our references,
---so the next :Dbms always mounts a fresh split.

local M = {}

local AUGROUP = 'DbmsPanel'

---Also passed to NuiTree, which would otherwise apply its own buffer defaults.
---bufhidden=hide (not wipe): when another buffer is shown in the panel window (bufferline,
---:e, :b ...) the panel buffer must survive so it can be put back (see redirect()).
---close() and on_external_close() delete it.
local BUF_OPTIONS = {
    buftype = 'nofile',
    bufhidden = 'hide',
    buflisted = false,
    swapfile = false,
    modifiable = false,
    readonly = true,
    filetype = 'dbms-panel',
}

local state = {
    ---@type NuiSplit|nil
    split = nil,
}

---@return boolean
function M.is_open()
    local split = state.split
    return split ~= nil
        and split.winid ~= nil
        and vim.api.nvim_win_is_valid(split.winid)
        and split.bufnr ~= nil
        and vim.api.nvim_buf_is_valid(split.bufnr)
        and vim.api.nvim_win_get_buf(split.winid) == split.bufnr
end

---@return integer|nil bufnr, integer|nil winid
function M.handles()
    if not M.is_open() then
        return nil, nil
    end
    return state.split.bufnr, state.split.winid
end

---The panel's window while it exists, even when it briefly shows another buffer
---(handles() reports the panel closed then).
---@return integer|nil
function M.winid()
    local split = state.split
    if split and split.winid and vim.api.nvim_win_is_valid(split.winid) then
        return split.winid
    end
    return nil
end

---Drop our references. Idempotent and safe to call from autocmds.
---@return NuiSplit|nil
local function detach()
    vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    require('dbms.ui.help').close()
    require('dbms.ui.tree').detach()
    local split = state.split
    state.split = nil
    return split
end

---@param bufnr integer
local function on_external_close(bufnr)
    if not detach() then
        return
    end
    -- `:bd` only unloads a buffer; wipe it so no stale panel buffer lingers.
    vim.schedule(function()
        if vim.api.nvim_buf_is_valid(bufnr) then
            pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
        end
    end)
end

---@param split NuiSplit
local function attach(split)
    state.split = split
    local bufnr, winid = split.bufnr, split.winid
    local group = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    vim.api.nvim_create_autocmd({ 'BufWipeout', 'BufDelete', 'BufUnload' }, {
        group = group,
        buffer = bufnr,
        callback = function()
            on_external_close(bufnr)
        end,
    })
    vim.api.nvim_create_autocmd('WinClosed', {
        group = group,
        pattern = tostring(winid),
        callback = function()
            on_external_close(bufnr)
        end,
    })
    -- The title's right-aligned help hint follows the width.
    -- Another buffer shown in the panel window: move it to the editor window and put the
    -- panel back, instead of blocking the switch (winfixbuf would raise E1513).
    vim.api.nvim_create_autocmd('BufWinEnter', {
        group = group,
        callback = function(ev)
            if ev.buf ~= bufnr and vim.api.nvim_get_current_win() == winid then
                vim.schedule(function()
                    M.redirect(ev.buf)
                end)
            end
        end,
    })
    vim.api.nvim_create_autocmd('WinResized', {
        group = group,
        callback = function()
            if vim.tbl_contains(vim.v.event.windows or {}, winid) then
                require('dbms.ui.tree').render()
            end
        end,
    })
end

---@class dbms.Keymap
---@field keys string[]
---@field desc string
---@field fn fun()

local function actions()
    return require('dbms.ui.actions')
end

---Panel keymaps: the single source for both the mappings and the `?` help.
---@type dbms.Keymap[]
local KEYMAPS = {
    {
        keys = { '<Tab>' },
        desc = 'Expand / collapse',
        fn = function()
            require('dbms.ui.tree').toggle_node()
        end,
    },
    {
        keys = { '<CR>' },
        desc = 'Query table/view, open console/diagram / expand',
        fn = function()
            actions().enter()
        end,
    },
    {
        keys = { 'o' },
        desc = 'Open recent console',
        fn = function()
            actions().open_console()
        end,
    },
    {
        keys = { 'n' },
        desc = 'New console / diagram',
        fn = function()
            actions().new_console()
        end,
    },
    {
        keys = { 'A' },
        desc = 'Add source',
        fn = function()
            actions().add_source()
        end,
    },
    {
        keys = { 'r' },
        desc = 'Rename source / console / diagram',
        fn = function()
            actions().rename_source()
        end,
    },
    {
        keys = { 'd' },
        desc = 'Delete source / console / diagram',
        fn = function()
            actions().delete_source()
        end,
    },
    {
        keys = { 'R' },
        desc = 'Refresh',
        fn = function()
            require('dbms.ui.tree').refresh_node()
        end,
    },
    {
        keys = { '?' },
        desc = 'Show this help',
        fn = function()
            require('dbms.ui.help').toggle()
        end,
    },
    {
        keys = { 'q' },
        desc = 'Close panel',
        fn = function()
            M.close()
        end,
    },
}

---@return dbms.Keymap[]
function M.keymaps()
    return KEYMAPS
end

---Show `buf` in the editor window, restore the panel buffer in the panel window and
---focus the editor window.
---@param buf integer
function M.redirect(buf)
    local split = state.split
    if not split or not vim.api.nvim_win_is_valid(split.winid) then
        return
    end
    if not vim.api.nvim_buf_is_valid(split.bufnr) then
        return
    end
    if vim.api.nvim_win_get_buf(split.winid) ~= buf or not vim.api.nvim_buf_is_valid(buf) then
        return
    end
    -- Leave the panel first, so a new split (when there is no editor window) opens outside it.
    local target = require('dbms.console').target_window(split.winid)
    if target == split.winid then
        return
    end
    vim.api.nvim_win_set_buf(split.winid, split.bufnr)
    vim.api.nvim_win_set_buf(target, buf)
    vim.api.nvim_set_current_win(target)
end

---Mount a fresh split. No-op if the panel is already open.
function M.open()
    if M.is_open() then
        return
    end
    detach()

    local ok, Split = pcall(require, 'nui.split')
    if not ok then
        vim.notify('dbms.nvim: nui.nvim is required (MunifTanjim/nui.nvim)', vim.log.levels.ERROR)
        return
    end

    local opts = require('dbms.config').options.ui
    local split = Split({
        relative = 'editor',
        position = opts.position,
        size = opts.width,
        enter = true,
        buf_options = BUF_OPTIONS,
        win_options = {
            number = false,
            relativenumber = false,
            signcolumn = 'no',
            foldcolumn = '0',
            wrap = false,
            spell = false,
            list = false,
            cursorline = true,
            winfixwidth = true,
        },
    })
    split:mount()
    attach(split)
    for _, km in ipairs(KEYMAPS) do
        split:map('n', km.keys, km.fn, { noremap = true, nowait = true })
    end
    require('dbms.ui.tree').create(split.bufnr, BUF_OPTIONS)
    -- Line 1 is the title, line 2 is blank, sources start on line 3.
    local last = vim.api.nvim_buf_line_count(split.bufnr)
    vim.api.nvim_win_set_cursor(split.winid, { math.min(3, last), 0 })
end

function M.close()
    local split = detach()
    if split then
        pcall(split.unmount, split)
    end
end

function M.toggle()
    if M.is_open() then
        M.close()
    else
        M.open()
    end
end

return M
