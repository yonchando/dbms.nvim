---Saved database sources: a JSON list of { name, url } in config.ui.sources_file.

local M = {}

---@class dbms.Source
---@field name string
---@field url string

---@return string
local function file()
    return vim.fn.expand(require('dbms.config').options.ui.sources_file)
end

---@return dbms.Source[]
function M.list()
    local path = file()
    if vim.fn.filereadable(path) == 0 then
        return {}
    end
    local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
    if not ok or type(data) ~= 'table' then
        return {}
    end
    local list = {}
    for _, s in ipairs(data) do
        if type(s) == 'table' and type(s.name) == 'string' and type(s.url) == 'string' then
            table.insert(list, { name = s.name, url = s.url })
        end
    end
    return list
end

---@param list dbms.Source[]
local function write(list)
    local path = file()
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    vim.fn.writefile({ vim.json.encode(list) }, path)
end

---@param name string
---@return dbms.Source|nil, integer|nil index
function M.get(name)
    for i, s in ipairs(M.list()) do
        if s.name == name then
            return s, i
        end
    end
end

---@param name string
---@param url string
---@return boolean ok, string|nil err
function M.add(name, url)
    name = vim.trim(name or '')
    if name == '' then
        return false, 'name is empty'
    end
    if M.get(name) then
        return false, 'a source named "' .. name .. '" already exists'
    end
    local list = M.list()
    table.insert(list, { name = name, url = url })
    write(list)
    return true
end

---@param old string
---@param new string
---@return boolean ok, string|nil err
function M.rename(old, new)
    new = vim.trim(new or '')
    if new == '' then
        return false, 'name is empty'
    end
    if new == old then
        return true
    end
    if M.get(new) then
        return false, 'a source named "' .. new .. '" already exists'
    end
    local list = M.list()
    for _, s in ipairs(list) do
        if s.name == old then
            s.name = new
            write(list)
            return true
        end
    end
    return false, 'no source named "' .. old .. '"'
end

---@param name string
---@return boolean ok
function M.delete(name)
    local list = M.list()
    for i, s in ipairs(list) do
        if s.name == name then
            table.remove(list, i)
            write(list)
            return true
        end
    end
    return false
end

return M
