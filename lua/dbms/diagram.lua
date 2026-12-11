---DBML diagrams: <ui.diagram.dir>/<name>.dbml, listed in the panel's Diagrams section.

local M = {}

local EXT = '.dbml'

---@return string
function M.root()
    return vim.fs.normalize(vim.fn.expand(require('dbms.config').options.ui.diagram.dir))
end

---Diagram files, newest first (by mtime).
---@return string[] paths
function M.list()
    local root = M.root()
    local items = {}
    for name, kind in vim.fs.dir(root) do
        if kind == 'file' and name:match('%.dbml$') then
            local path = root .. '/' .. name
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

---Open a diagram file in the editor window (created when missing).
---@param path string
function M.open_file(path)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    if vim.fn.filereadable(path) == 0 then
        vim.fn.writefile({}, path)
    end
    require('dbms.ui.tree').request_render()

    local buf = vim.fn.bufadd(path)
    local _, panel_win = require('dbms.ui.panel').handles()
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= panel_win and vim.api.nvim_win_get_buf(win) == buf then
            vim.api.nvim_set_current_win(win)
            return
        end
    end
    vim.fn.bufload(buf)
    vim.bo[buf].buflisted = true
    local win = require('dbms.console').target_window()
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_set_current_win(win)
end

---Create (or open, if it exists) the diagram `name`.
---@param name string|nil
function M.open_named(name)
    name = require('dbms.console').sanitize(name or ''):gsub('%.dbml$', '')
    if name == '' then
        return
    end
    M.open_file(M.root() .. '/' .. name .. EXT)
end

---Ask for a name, then create and open the diagram.
function M.new()
    vim.ui.input({ prompt = 'Diagram name: ' }, function(name)
        if name then
            M.open_named(name)
        end
    end)
end

---@param path string
---@param name string
---@return string|nil new_path, string|nil err
function M.rename_file(path, name)
    return require('dbms.console').rename_file(path, name, EXT)
end

---@param path string
---@return boolean ok, string|nil err
function M.delete_file(path)
    return require('dbms.console').delete_file(path)
end

return M
