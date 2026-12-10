---Panel actions on the node under the cursor.

local M = {}

local function tree()
    return require('dbms.ui.tree')
end

---Source of the node under the cursor.
---@return dbms.Source|nil
local function current_source()
    local node = tree().node_under_cursor()
    if not node or not node.source then
        return nil
    end
    return require('dbms.sources').get(node.source)
end

---@param msg string
local function warn(msg)
    vim.notify('dbms.nvim: ' .. msg, vim.log.levels.WARN)
end

---<CR>: query a table or view; anything else expands / collapses.
function M.enter()
    local node = tree().node_under_cursor()
    if node and (node.kind == 'table' or node.kind == 'view') then
        local src = require('dbms.sources').get(node.source)
        if src then
            require('dbms.console').query(src, node.schema, node.object)
        end
        return
    end
    tree().toggle(node)
end

function M.open_console()
    local src = current_source()
    if not src then
        return warn('move the cursor to a source first')
    end
    require('dbms.console').open_recent(src)
end

function M.new_console()
    local src = current_source()
    if not src then
        return warn('move the cursor to a source first')
    end
    require('dbms.console').new(src)
end

---Default source name from a url: the database / file name, else the driver.
---@param url string
---@param driver string
---@return string
function M.default_name(url, driver)
    local rest = url:gsub('^[%w+.-]+:', ''):gsub('[?#].*$', ''):gsub('/+$', '')
    local last = rest:match('([^/]+)$') or ''
    last = last:gsub('%.[%w]+$', '')
    if last == '' or last:find('@') or last:find(':') then
        return driver
    end
    return last
end

---@param url string
---@return string|nil err
local function validate(url)
    if vim.fn.exists('*db#url#parse') == 0 then
        pcall(vim.cmd, 'runtime autoload/db/url.vim')
    end
    if vim.fn.exists('*db#url#parse') == 1 then
        local ok, parsed = pcall(vim.fn['db#url#parse'], url)
        if not ok then
            return (tostring(parsed):gsub('^.-DB: ', ''))
        end
        if type(parsed) ~= 'table' or vim.tbl_isempty(parsed) then
            return 'cannot parse ' .. url
        end
        -- A scheme:// url that dadbod reads as opaque or with a #fragment was split in the
        -- wrong place (e.g. an unencoded # in the host part).
        if url:match('^[%w+.-]+://') and (parsed.opaque or parsed.fragment) then
            return 'cannot parse ' .. url
        end
    end
    return nil
end

---A: pick a driver, enter the url (prefilled with its prefix), then a name.
function M.add_source()
    local drivers = require('dbms.config').options.ui.drivers
    vim.ui.select(drivers, {
        prompt = 'Database driver',
        format_item = function(d)
            return d.name .. '  ' .. d.url
        end,
    }, function(driver)
        if not driver then
            return
        end
        vim.ui.input({ prompt = 'Connection url: ', default = driver.url }, function(url)
            url = vim.trim(url or '')
            if url == '' or url == driver.url then
                return
            end
            -- Encode special characters in the user name / password (p@ss -> p%40ss).
            url = require('dbms.url').normalize(url)
            local err = validate(url)
            if err then
                return warn('invalid url: ' .. err)
            end
            vim.ui.input(
                { prompt = 'Name: ', default = M.default_name(url, driver.name) },
                function(name)
                    if not name then
                        return
                    end
                    local ok, add_err = require('dbms.sources').add(name, url)
                    if not ok then
                        return warn(add_err)
                    end
                    tree().render()
                end
            )
        end)
    end)
end

function M.rename_source()
    local src = current_source()
    if not src then
        return warn('move the cursor to a source first')
    end
    vim.ui.input({ prompt = 'Rename source: ', default = src.name }, function(name)
        if not name or vim.trim(name) == src.name then
            return
        end
        local ok, err = require('dbms.sources').rename(src.name, name)
        if not ok then
            return warn(err)
        end
        require('dbms.console').rename_dir(src.name, vim.trim(name))
        tree().forget_source(src.name)
        tree().render()
    end)
end

function M.delete_source()
    local src = current_source()
    if not src then
        return warn('move the cursor to a source first')
    end
    if vim.fn.confirm('Delete source "' .. src.name .. '"?', '&Yes\n&No', 2) ~= 1 then
        return
    end
    require('dbms.sources').delete(src.name)
    local console = require('dbms.console')
    local consoles = console.list(src.name)
    if
        #consoles > 0
        and vim.fn.confirm(('Also delete its %d console(s)?'):format(#consoles), '&Yes\n&No', 2)
            == 1
    then
        vim.fn.delete(console.dir(src.name), 'rf')
    end
    tree().forget_source(src.name)
    tree().render()
end

return M
