---SQL consoles and table queries, run through vim-dadbod (:DB).
---
---Consoles are files: <ui.console.dir>/<source>/<console>.sql. Any buffer read from
---there gets `b:db` (the source's url), filetype sql and the visual-mode run keymap.

local M = {}

---Per-source file naming the most recently opened console.
local RECENT_FILE = '.recent'

local function opts()
    return require('dbms.config').options.ui
end

---@param name string
---@return string
function M.sanitize(name)
    return (vim.trim(name):gsub('[/\\]', '_'))
end

---@return string
function M.root()
    return vim.fs.normalize(vim.fn.expand(opts().console.dir))
end

---@param source string source name
---@return string
function M.dir(source)
    return M.root() .. '/' .. M.sanitize(source)
end

---Consoles of a source, newest first (by mtime).
---@param source string
---@return string[] paths
function M.list(source)
    local items = {}
    for name, kind in vim.fs.dir(M.dir(source)) do
        if kind == 'file' and name:match('%.sql$') then
            local path = M.dir(source) .. '/' .. name
            local stat = vim.uv.fs_stat(path)
            local mtime = stat and (stat.mtime.sec + stat.mtime.nsec / 1e9) or 0
            table.insert(items, { path = path, mtime = mtime })
        end
    end
    table.sort(items, function(a, b)
        if a.mtime == b.mtime then
            return a.path < b.path
        end
        return a.mtime > b.mtime
    end)
    return vim.tbl_map(function(i)
        return i.path
    end, items)
end

---ui.console.result → command modifier put before :DB (dadbod opens results with pedit).
M.RESULT_MODS = {
    bottom = 'botright',
    top = 'topleft',
    right = 'vertical rightbelow',
    left = 'vertical leftabove',
    tab = 'tab',
}

local warned_result = false

---@return string modifier // e.g. 'botright'
function M.result_mods()
    local value = opts().console.result
    local mods = M.RESULT_MODS[value]
    if not mods then
        if not warned_result then
            warned_result = true
            vim.notify(
                ('dbms.nvim: ui.console.result = %s is not one of bottom, top, right, left, tab; using bottom'):format(
                    vim.inspect(value)
                ),
                vim.log.levels.WARN
            )
        end
        mods = M.RESULT_MODS.bottom
    end
    return mods
end

---Run `range` (e.g. "'<,'>" or "%") of the current buffer with :DB, results placed by
---ui.console.result. A query window must never be dadbod's preview window, or pedit would
---put the result over the query.
---@param range string
function M.run(range)
    if vim.fn.exists(':DB') ~= 2 then
        vim.notify('dbms.nvim: vim-dadbod is not loaded (:DB)', vim.log.levels.WARN)
        return
    end
    if vim.wo.previewwindow then
        vim.wo.previewwindow = false
    end
    local query_win = vim.api.nvim_get_current_win()
    local before = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        before[win] = true
    end
    local mods = M.result_mods()
    vim.cmd(mods .. ' ' .. range .. 'DB')
    -- A new side-by-side result window opens narrow: share the width with the query.
    if mods:find('vertical', 1, true) and vim.api.nvim_win_is_valid(query_win) then
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            if not before[win] and vim.wo[win].previewwindow then
                local total = vim.api.nvim_win_get_width(query_win)
                    + vim.api.nvim_win_get_width(win)
                vim.api.nvim_win_set_width(win, math.floor(total / 2))
            end
        end
    end
end

---Run the last visual selection.
function M.run_selection()
    M.run("'<,'>")
end

---Buffer-local run keymap: visual mode only, runs the selected lines with :DB.
---@param buf integer
function M.set_keymaps(buf)
    local key = opts().console.run
    if key then
        -- ':<C-u>' leaves visual mode first, so the '< '> marks are set.
        vim.keymap.set('x', key, ":<C-u>lua require('dbms.console').run_selection()<CR>", {
            buffer = buf,
            silent = true,
            desc = 'dbms: run selected queries',
        })
    end
end

---@param buf integer
---@param url string
local function bind(buf, url)
    vim.b[buf].db = url
    if vim.bo[buf].filetype ~= 'sql' then
        vim.bo[buf].filetype = 'sql'
    end
    M.set_keymaps(buf)
end

---Window to open a file in: the previous window if it is a normal one, else any
---normal window that is not the panel, else a new split left of the panel.
---@param exclude? integer window to skip (default: the panel window)
---@return integer winid
function M.target_window(exclude)
    local panel_win = exclude or require('dbms.ui.panel').winid()
    local function usable(win)
        return win
            and win ~= 0
            and vim.api.nvim_win_is_valid(win)
            and win ~= panel_win
            and vim.api.nvim_win_get_config(win).relative == ''
            -- never dadbod's result (preview) window: pedit would overwrite the query there
            and not vim.wo[win].previewwindow
            and vim.bo[vim.api.nvim_win_get_buf(win)].filetype ~= 'dbout'
    end
    local prev = vim.fn.win_getid(vim.fn.winnr('#'))
    if usable(prev) then
        return prev
    end
    local cur = vim.api.nvim_get_current_win()
    if usable(cur) then
        return cur
    end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if usable(win) then
            return win
        end
    end
    vim.cmd('topleft vnew')
    return vim.api.nvim_get_current_win()
end

---@param source dbms.Source
---@param path string
function M.open_file(source, path)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    if vim.fn.filereadable(path) == 0 then
        vim.fn.writefile({}, path)
    end
    -- Remember it as the source's most recent console (not via mtime: touching the file
    -- of an open buffer makes Neovim warn that it changed on disk).
    vim.fn.writefile({ vim.fs.basename(path) }, vim.fs.dirname(path) .. '/' .. RECENT_FILE)
    -- A new file shows up in the panel's Consoles section (no-op when the panel is closed).
    require('dbms.ui.tree').request_render()

    local buf = vim.fn.bufadd(path)
    -- Already visible in this tab: just go there (keeps unsaved changes, no :edit).
    local _, panel_win = require('dbms.ui.panel').handles()
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= panel_win and vim.api.nvim_win_get_buf(win) == buf then
            vim.api.nvim_set_current_win(win)
            bind(buf, source.url)
            return
        end
    end
    vim.fn.bufload(buf)
    vim.bo[buf].buflisted = true
    local win = M.target_window()
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_set_current_win(win)
    bind(buf, source.url)
end

---Path of the source's most recent console: the one recorded in .recent if it still
---exists, else the newest file.
---@param source string
---@return string|nil
function M.recent(source)
    local marker = M.dir(source) .. '/' .. RECENT_FILE
    if vim.fn.filereadable(marker) == 1 then
        local name = vim.fn.readfile(marker)[1]
        local path = name and (M.dir(source) .. '/' .. name)
        if path and vim.fn.filereadable(path) == 1 then
            return path
        end
    end
    return M.list(source)[1]
end

---Open the source's most recent console (creates console.sql when there is none).
---@param source dbms.Source
function M.open_recent(source)
    local recent = M.recent(source.name)
    M.open_file(source, recent or (M.dir(source.name) .. '/console.sql'))
end

---Create (or open, if it exists) the console `name` of the source.
---@param source dbms.Source
---@param name string|nil
function M.open_named(source, name)
    name = M.sanitize(name or ''):gsub('%.sql$', '')
    if name == '' then
        return
    end
    M.open_file(source, M.dir(source.name) .. '/' .. name .. '.sql')
end

---@param source dbms.Source
function M.new(source)
    vim.ui.input({ prompt = 'Console name: ' }, function(name)
        if name then
            M.open_named(source, name)
        end
    end)
end

---Open a scratch buffer with SELECT * FROM <object> LIMIT n and run it.
---@param source dbms.Source
---@param schema string|nil
---@param object string
function M.query(source, schema, object)
    local driver = require('dbms.drivers').get(source.url)
    if not driver then
        return
    end
    if vim.fn.exists(':DB') ~= 2 then
        vim.notify('dbms.nvim: vim-dadbod is not loaded (:DB)', vim.log.levels.WARN)
        return
    end
    local sql = driver.select(schema, object, opts().query_limit)
    local name = 'dbms://'
        .. source.name
        .. '/'
        .. (schema and (schema .. '.') or '')
        .. object
        .. '.sql'
    local buf = vim.fn.bufnr('^' .. vim.fn.escape(name, '\\^$.*~[]') .. '$')
    if buf == -1 then
        buf = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_buf_set_name(buf, name)
        vim.bo[buf].buftype = 'nofile'
        vim.bo[buf].bufhidden = 'hide'
        vim.bo[buf].swapfile = false
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { sql })
    vim.api.nvim_set_current_win(M.target_window())
    vim.api.nvim_win_set_buf(0, buf)
    bind(buf, source.url)
    M.run('%')
end

---Rename a console file to `name` (`ext` added, default .sql). An open buffer of the
---file follows it; the file must not have unsaved changes there.
---@param path string
---@param name string
---@param ext? string e.g. '.sql' (default) or '.dbml'
---@return string|nil new_path, string|nil err
function M.rename_file(path, name, ext)
    ext = ext or '.sql'
    name = M.sanitize(name):gsub(vim.pesc(ext) .. '$', '')
    if name == '' then
        return nil, 'empty name'
    end
    local dir = vim.fs.dirname(path)
    local new_path = dir .. '/' .. name .. ext
    if new_path == path then
        return new_path
    end
    if vim.fn.filereadable(new_path) == 1 then
        return nil, name .. ext .. ' already exists'
    end
    local buf = vim.fn.bufnr('^' .. vim.fn.escape(path, '\\^$.*~[]') .. '$')
    if buf ~= -1 and vim.bo[buf].modified then
        return nil, vim.fs.basename(path) .. ' has unsaved changes'
    end
    local ok, err = vim.uv.fs_rename(path, new_path)
    if not ok then
        return nil, err
    end
    if buf ~= -1 then
        vim.api.nvim_buf_set_name(buf, new_path)
        -- Re-read under the new name (clears "not edited", so :w works without !),
        -- and drop the alternate buffer :file left with the old name.
        if vim.api.nvim_buf_is_loaded(buf) then
            vim.api.nvim_buf_call(buf, function()
                vim.cmd('silent keepalt edit!')
            end)
        end
        local old = vim.fn.bufnr('^' .. vim.fn.escape(path, '\\^$.*~[]') .. '$')
        if old ~= -1 and old ~= buf then
            pcall(vim.api.nvim_buf_delete, old, { force = true })
        end
    end
    local marker = dir .. '/' .. RECENT_FILE
    if vim.fn.filereadable(marker) == 1 and vim.fn.readfile(marker)[1] == vim.fs.basename(path) then
        vim.fn.writefile({ vim.fs.basename(new_path) }, marker)
    end
    return new_path
end

---Delete a console file and wipe its buffer (windows showing it get an empty buffer).
---@param path string
---@return boolean ok, string|nil err
function M.delete_file(path)
    local buf = vim.fn.bufnr('^' .. vim.fn.escape(path, '\\^$.*~[]') .. '$')
    if vim.fn.delete(path) ~= 0 then
        return false, 'cannot delete ' .. path
    end
    if buf ~= -1 then
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            vim.api.nvim_win_call(win, function()
                vim.cmd('enew')
            end)
        end
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    return true
end

---Rename a source's console folder (if it has one and the new name is free).
---@param old string
---@param new string
function M.rename_dir(old, new)
    local from, to = M.dir(old), M.dir(new)
    if vim.fn.isdirectory(from) == 1 and vim.fn.isdirectory(to) == 0 then
        vim.uv.fs_rename(from, to)
    end
end

---Bind console files to their source when they are read.
function M.setup()
    local group = vim.api.nvim_create_augroup('dbms_console', { clear = true })
    vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufNewFile' }, {
        group = group,
        pattern = '*.sql',
        callback = function(ev)
            local path = vim.fs.normalize(vim.api.nvim_buf_get_name(ev.buf))
            local root = M.root() .. '/'
            if not vim.startswith(path, root) then
                return
            end
            local folder = path:sub(#root + 1):match('^([^/]+)/[^/]+%.sql$')
            if not folder then
                return
            end
            for _, src in ipairs(require('dbms.sources').list()) do
                if M.sanitize(src.name) == folder then
                    bind(ev.buf, src.url)
                    return
                end
            end
        end,
    })
end

return M
