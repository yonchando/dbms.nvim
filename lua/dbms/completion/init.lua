---DBML completion: hooks lua/dbms/completion/dbml.lua into blink.cmp, nvim-cmp or 'omnifunc'.

local dbml = require('dbms.completion.dbml')

local M = {}

M.trigger_characters = { '.', '[', '~', ',', ':' }

local Kind = vim.lsp.protocol.CompletionItemKind
local KINDS = {
    keyword = Kind.Keyword,
    type = Kind.TypeParameter,
    table = Kind.Struct,
    column = Kind.Field,
    enum = Kind.Enum,
    enum_value = Kind.EnumMember,
    partial = Kind.Module,
    setting = Kind.Property,
    value = Kind.Value,
}

---LSP completion items at (row, col), 0-based, for blink.cmp and nvim-cmp.
---@param buf integer
---@param row integer
---@param col integer
---@return lsp.CompletionItem[]
function M.lsp_items(buf, row, col)
    local items, start = dbml.items(buf, row, col)
    local range = {
        start = { line = row, character = start },
        ['end'] = { line = row, character = col },
    }
    return vim.tbl_map(function(item)
        local text = item.snippet or item.insert_text or item.label
        return {
            label = item.label,
            kind = KINDS[item.kind],
            detail = item.detail,
            filterText = item.label,
            insertTextFormat = item.snippet and 2 or 1,
            textEdit = { range = range, newText = text },
        }
    end, items)
end

---'omnifunc' for dbml buffers.
---@param findstart integer
---@param base string
---@return integer|table
function M.omnifunc(findstart, base)
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    local items, start = dbml.items(0, row - 1, col)
    if findstart == 1 then
        return start
    end
    local words = {}
    local lower = base:lower()
    for _, item in ipairs(items) do
        if item.label:lower():sub(1, #lower) == lower then
            table.insert(words, {
                word = item.insert_text or item.label,
                abbr = item.label,
                kind = item.kind,
                menu = item.detail,
            })
        end
    end
    return words
end

---nvim-cmp source.
local cmp_source = {}

function cmp_source.new()
    return setmetatable({}, { __index = cmp_source })
end

function cmp_source:is_available()
    return vim.bo.filetype == 'dbml'
end

function cmp_source:get_debug_name()
    return 'dbml'
end

function cmp_source:get_trigger_characters()
    return M.trigger_characters
end

function cmp_source:complete(params, callback)
    local ctx = params.context
    local row, col = ctx.cursor.row - 1, ctx.cursor.col - 1
    callback({ items = M.lsp_items(ctx.bufnr, row, col), isIncomplete = false })
end

local registered = false

---@return boolean
local function setup_blink()
    local ok, blink = pcall(require, 'blink.cmp')
    if not ok or type(blink.add_source_provider) ~= 'function' then
        return false
    end
    if not registered then
        local cfg_ok, cfg = pcall(require, 'blink.cmp.config')
        local exists = cfg_ok
            and cfg.sources
            and cfg.sources.providers
            and cfg.sources.providers.dbml
        if not exists then
            blink.add_source_provider('dbml', { name = 'DBML', module = 'dbms.completion.blink' })
        end
        blink.add_filetype_source('dbml', 'dbml')
        registered = true
    end
    return true
end

---@return boolean
local function setup_cmp()
    local ok, cmp = pcall(require, 'cmp')
    if not ok then
        return false
    end
    if not registered then
        cmp.register_source('dbml', cmp_source.new())
        cmp.setup.filetype('dbml', { sources = { { name = 'dbml' }, { name = 'buffer' } } })
        registered = true
    end
    return true
end

---@return "blink"|"cmp"|"omni" engine in use
function M.setup()
    local engine = require('dbms.dadbod').engine()
    if engine == 'blink' and not setup_blink() then
        engine = 'omni'
    elseif engine == 'cmp' and not setup_cmp() then
        engine = 'omni'
    end
    local group = vim.api.nvim_create_augroup('dbms_dbml_completion', { clear = true })
    if engine == 'omni' then
        vim.api.nvim_create_autocmd('FileType', {
            group = group,
            pattern = 'dbml',
            callback = function(ev)
                vim.bo[ev.buf].omnifunc = "v:lua.require'dbms.completion'.omnifunc"
            end,
        })
    end
    return engine
end

return M
