---DBML completion core: what to offer at a cursor position, without any engine.
---
---Symbols (tables, columns, enums, partials) come from the tree-sitter-dbml
---parse tree; the cursor context comes from the text, so half-typed lines work.

local M = {}

---@alias DbmsDbmlKind 'keyword'|'type'|'table'|'column'|'enum'|'enum_value'|'partial'|'setting'|'value'

---@class DbmsDbmlItem
---@field label string
---@field kind DbmsDbmlKind
---@field detail? string
---@field insert_text? string  text to insert when it differs from label
---@field snippet? string      LSP snippet body, used by engines that expand snippets

M.TYPES = {
    'integer',
    'int',
    'bigint',
    'smallint',
    'serial',
    'bigserial',
    'decimal',
    'numeric',
    'real',
    'float',
    'double',
    'money',
    'varchar',
    'char',
    'text',
    'string',
    'boolean',
    'bool',
    'date',
    'time',
    'timestamp',
    'timestamptz',
    'datetime',
    'interval',
    'uuid',
    'json',
    'jsonb',
    'blob',
    'bytea',
    'binary',
    'enum',
}

local TOP_KEYWORDS = {
    { 'Table', 'Table ${1:name} {\n\t$0\n}' },
    { 'TablePartial', 'TablePartial ${1:name} {\n\t$0\n}' },
    { 'Ref', 'Ref: ${1:table}.${2:column} ${3|>,<,-,<>|} ${4:table}.${5:column}' },
    { 'enum', 'enum ${1:name} {\n\t$0\n}' },
    { 'Project', 'Project ${1:name} {\n\t$0\n}' },
    { 'TableGroup', 'TableGroup ${1:name} {\n\t$0\n}' },
    { 'Note', "Note ${1:name} {\n\t'$0'\n}" },
    { 'records', 'records ${1:table}(${2:columns}) {\n\t$0\n}' },
}

local TABLE_KEYWORDS = {
    { 'indexes', 'indexes {\n\t$0\n}' },
    { 'checks', 'checks {\n\t$0\n}' },
    { 'Note', "Note: '$0'" },
    { 'records', 'records {\n\t$0\n}' },
}

-- Settings per host; a trailing ':' means the setting takes a value.
local SETTINGS = {
    column = {
        'pk',
        'primary key',
        'increment',
        'not null',
        'null',
        'unique',
        'default:',
        'note:',
        'ref:',
        'check:',
    },
    index = { 'pk', 'unique', 'name:', 'type:', 'note:' },
    ref = { 'delete:', 'update:', 'color:' },
    table = { 'headercolor:', 'note:' },
    group = { 'color:', 'note:' },
    note = { 'color:' },
    enum = { 'note:' },
}

local VALUES = {
    delete = { 'cascade', 'restrict', 'set null', 'set default', 'no action' },
    update = { 'cascade', 'restrict', 'set null', 'set default', 'no action' },
    type = { 'btree', 'hash' },
}

-- First words of table-body lines that are not columns.
local KEYWORD_LINES = { indexes = true, checks = true, note = true, records = true }

-------------------------------------------------------------------- symbols

---@class DbmsDbmlTable
---@field name string      as written (quotes kept)
---@field schema? string
---@field alias? string
---@field columns string[]
---@field partials string[] names injected with ~

---@class DbmsDbmlSymbols
---@field tables DbmsDbmlTable[]
---@field partials table<string, DbmsDbmlTable>
---@field enums { name: string, schema?: string, values: string[] }[]

---@param s string
---@return string
local function unquote(s)
    return (s:gsub('^"(.*)"$', '%1'))
end

---@param node TSNode
---@param src integer|string
---@return DbmsDbmlTable
local function read_table(node, src)
    local function field(name)
        local n = node:field(name)[1]
        return n and vim.treesitter.get_node_text(n, src) or nil
    end
    local t = {
        name = field('name') or '',
        schema = field('schema'),
        alias = field('alias'),
        columns = {},
        partials = {},
    }
    for child in node:iter_children() do
        local ct = child:type()
        if ct == 'column' then
            local n = child:field('name')[1]
            if n then
                table.insert(t.columns, vim.treesitter.get_node_text(n, src))
            end
        elseif ct == 'partial_injection' then
            local n = child:field('name')[1]
            if n then
                table.insert(t.partials, vim.treesitter.get_node_text(n, src))
            end
        end
    end
    return t
end

local cache = {} ---@type table<integer, { tick: integer, symbols: DbmsDbmlSymbols }>

---Tables, partials and enums defined in `buf` (empty without the dbml parser).
---@param buf integer
---@return DbmsDbmlSymbols
function M.symbols(buf)
    local tick = vim.b[buf].changedtick
    local hit = cache[buf]
    if hit and hit.tick == tick then
        return hit.symbols
    end
    local symbols = { tables = {}, partials = {}, enums = {} } ---@type DbmsDbmlSymbols
    local ok, parser = pcall(vim.treesitter.get_parser, buf, 'dbml', { error = false })
    if ok and parser then
        local root = parser:parse()[1]:root()
        local function walk(node)
            for child in node:iter_children() do
                local ct = child:type()
                if ct == 'table' then
                    table.insert(symbols.tables, read_table(child, buf))
                elseif ct == 'table_partial' then
                    local p = read_table(child, buf)
                    symbols.partials[unquote(p.name)] = p
                elseif ct == 'enum' then
                    local e = read_table(child, buf)
                    local values = {}
                    for v in child:iter_children() do
                        if v:type() == 'enum_value' then
                            local n = v:field('name')[1]
                            if n then
                                table.insert(values, vim.treesitter.get_node_text(n, buf))
                            end
                        end
                    end
                    table.insert(
                        symbols.enums,
                        { name = e.name, schema = e.schema, values = values }
                    )
                elseif ct == 'ERROR' then
                    -- Definitions around the text being typed still count.
                    walk(child)
                end
            end
        end
        walk(root)
    end
    cache[buf] = { tick = tick, symbols = symbols }
    return symbols
end

---Columns of a table (or partial), partial columns included.
---@param symbols DbmsDbmlSymbols
---@param t DbmsDbmlTable
---@return string[]
local function columns_of(symbols, t)
    local cols = vim.list_extend({}, t.columns)
    for _, name in ipairs(t.partials) do
        local p = symbols.partials[unquote(name)]
        if p and p ~= t then
            vim.list_extend(cols, p.columns)
        end
    end
    return cols
end

---The table called `ref` (name, schema.name or alias; quotes optional).
---@param symbols DbmsDbmlSymbols
---@param ref string
---@return DbmsDbmlTable|nil
local function find_table(symbols, ref)
    ref = ref:gsub('"', '')
    for _, t in ipairs(symbols.tables) do
        local name = unquote(t.name)
        local full = t.schema and (unquote(t.schema) .. '.' .. name) or nil
        if ref == name or ref == full or (t.alias and ref == unquote(t.alias)) then
            return t
        end
    end
    return symbols.partials[ref]
end

-------------------------------------------------------------------- context

---@class DbmsDbmlBlock
---@field kind string   lowercase first word of the header: table, indexes, ref, ...
---@field header string
---@field row integer  1-based line of the `{`

---Enclosing blocks at (row, col), outermost first, or nil inside a string/comment.
---@param lines string[] lines 1..row+1, the last one cut at the cursor
---@return DbmsDbmlBlock[]|nil
local function scan(lines)
    local stack = {}
    local state = nil -- nil | 'block' | 'ml' | "'" | '`' | '"'
    local prev_header = ''
    for idx, line in ipairs(lines) do
        local last_line = idx == #lines
        local i, n = 1, #line
        local line_comment = false
        while i <= n do
            local c = line:sub(i, i)
            if state == 'block' then
                if line:sub(i, i + 1) == '*/' then
                    state, i = nil, i + 1
                end
            elseif state == 'ml' then
                if line:sub(i, i + 2) == "'''" then
                    state, i = nil, i + 2
                elseif c == '\\' then
                    i = i + 1
                end
            elseif state then
                if c == '\\' then
                    i = i + 1
                elseif c == state then
                    state = nil
                end
            elseif line:sub(i, i + 1) == '//' then
                line_comment = true
                break
            elseif line:sub(i, i + 1) == '/*' then
                state, i = 'block', i + 1
            elseif line:sub(i, i + 2) == "'''" then
                state, i = 'ml', i + 2
            elseif c == "'" or c == '`' or c == '"' then
                state = c
            elseif c == '{' then
                local header = vim.trim(line:sub(1, i - 1))
                if header == '' then
                    header = prev_header
                end
                table.insert(stack, {
                    kind = (header:match('^(%a+)') or ''):lower(),
                    header = header,
                    row = idx,
                })
            elseif c == '}' then
                table.remove(stack)
            end
            i = i + 1
        end
        if state == "'" or state == '`' or state == '"' then
            -- Single-line strings end at the line end (unterminated while typing).
            if not last_line then
                state = nil
            end
        end
        if last_line and line_comment then
            return nil
        end
        local trimmed = vim.trim(line)
        if trimmed ~= '' then
            prev_header = trimmed
        end
    end
    if state then
        return nil
    end
    return stack
end

---@param list string[]
---@param kind DbmsDbmlKind
---@param acc DbmsDbmlItem[]
---@param detail? string
local function add(acc, list, kind, detail)
    for _, label in ipairs(list) do
        table.insert(acc, { label = label, kind = kind, detail = detail })
    end
end

---@param acc DbmsDbmlItem[]
local function add_keywords(acc, list)
    for _, k in ipairs(list) do
        table.insert(acc, { label = k[1], kind = 'keyword', snippet = k[2] })
    end
end

---@param acc DbmsDbmlItem[]
---@param symbols DbmsDbmlSymbols
local function add_tables(acc, symbols)
    for _, t in ipairs(symbols.tables) do
        local full = t.schema and (t.schema .. '.' .. t.name) or t.name
        table.insert(
            acc,
            { label = full, kind = 'table', detail = t.alias and ('as ' .. t.alias) or 'table' }
        )
        if t.alias then
            table.insert(acc, { label = t.alias, kind = 'table', detail = 'alias of ' .. full })
        end
    end
end

---@param acc DbmsDbmlItem[]
---@param symbols DbmsDbmlSymbols
---@param t DbmsDbmlTable|nil
local function add_columns(acc, symbols, t)
    if t then
        add(acc, columns_of(symbols, t), 'column', t.name)
    end
end

---@param acc DbmsDbmlItem[]
---@param list string[]
local function add_settings(acc, list)
    for _, s in ipairs(list) do
        if s:sub(-1) == ':' then
            table.insert(acc, { label = s, kind = 'setting', insert_text = s .. ' ' })
        else
            table.insert(acc, { label = s, kind = 'setting' })
        end
    end
end

---Ref endpoint `fragment` (`users`, `core.users.`, `U.i`): tables, or columns after `table.`.
---@return DbmsDbmlItem[] items, integer offset of the completed part in fragment
local function endpoint(symbols, fragment)
    local acc = {}
    local tbl, last = fragment:match('^(.*)%.([^.]*)$')
    if tbl then
        local t = find_table(symbols, tbl)
        if t then
            add_columns(acc, symbols, t)
            return acc, #fragment - #last
        end
    end
    add_tables(acc, symbols)
    return acc, 0
end

---Completion items at (row, col), 0-based; `col` is the byte column of the cursor.
---@param buf integer
---@param row integer
---@param col integer
---@return DbmsDbmlItem[] items, integer start_col  byte column where the replaced text starts
function M.items(buf, row, col)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, row + 1, false)
    if #lines == 0 then
        return {}, col
    end
    local before = lines[#lines]:sub(1, col)
    lines[#lines] = before
    local word = before:match('[%w_]*$')
    local start = col - #word
    local stack = scan(lines)
    if not stack then
        return {}, start
    end
    local block = stack[#stack]
    local kind = block and block.kind or ''
    local symbols = M.symbols(buf)
    local acc = {}

    ---The nearest enclosing table or partial. A table still being typed may not
    ---parse: then its columns are read from its lines.
    local function enclosing_table()
        for i = #stack, 1, -1 do
            local b = stack[i]
            if b.kind == 'table' or b.kind == 'tablepartial' then
                local name = b.header:match('^%a+%s+([%w_."]+)')
                local t = name and find_table(symbols, name)
                if t and #t.columns > 0 then
                    return t
                end
                t = { name = name or '', columns = {}, partials = {} }
                local depth = 0
                for r = b.row + 1, #lines - 1 do
                    local l = lines[r]
                    if depth == 0 then
                        local col_name = l:match('^%s*("[^"]+")%s+%S')
                            or l:match('^%s*([%w_]+)%s+[%w_"]')
                        local partial = l:match('^%s*~([%w_]+)')
                        if partial then
                            table.insert(t.partials, partial)
                        elseif col_name and not KEYWORD_LINES[col_name:lower()] then
                            table.insert(t.columns, col_name)
                        end
                    end
                    local _, opens = l:gsub('{', '')
                    local _, closes = l:gsub('}', '')
                    depth = depth + opens - closes
                end
                return t
            end
        end
    end

    -- Inside [ ... ] on this line.
    local open = before:match('^.*()%[')
    if open and not before:sub(open):find(']', 1, true) then
        local seg = before:sub(open + 1):match('([^,]*)$')
        local lead = seg:match('^%s*')
        local seg_start = col - #seg + #lead
        seg = seg:sub(#lead + 1)
        local key, value = seg:match('^([%a_]+)%s*:%s*(.*)$')
        if key then
            key = key:lower()
            if key == 'ref' then
                local fragment = value:gsub('^[<>%-?]+%s*', '')
                local items, off = endpoint(symbols, fragment)
                return items, col - #fragment + off
            elseif VALUES[key] then
                add(acc, VALUES[key], 'value')
                return acc, col - #value
            end
            return {}, start
        end
        local line = vim.trim(before)
        local host
        if line:match('^[Rr][Ee][Ff][%s:]') or kind == 'ref' then
            host = 'ref'
        elseif line:match('^[Tt]able[Gg]roup%s') then
            host = 'group'
        elseif line:match('^[Tt]able[Pp]artial%s') or line:match('^[Tt][Aa][Bb][Ll][Ee]%s') then
            host = 'table'
        elseif line:match('^[Nn]ote%s') then
            host = 'note'
        elseif kind == 'indexes' then
            host = 'index'
        elseif kind == 'enum' then
            host = 'enum'
        elseif kind == 'table' or kind == 'tablepartial' then
            host = 'column'
        end
        if host then
            add_settings(acc, SETTINGS[host])
        end
        return acc, seg_start
    end

    local trimmed = before:match('^%s*(.-)$')

    -- ~partial
    if before:match('~[%w_]*$') then
        for name in pairs(symbols.partials) do
            table.insert(acc, { label = name, kind = 'partial', detail = 'TablePartial' })
        end
        return acc, start
    end

    -- Ref: a.b > c.d (one line) or a Ref { } block.
    local ref_rest = trimmed:match('^[Rr][Ee][Ff][^:{]*:(.*)$')
    if ref_rest or kind == 'ref' then
        local fragment = before:match('([%w_."]*)$') or ''
        local items, off = endpoint(symbols, fragment)
        return items, col - #fragment + off
    end

    -- records table(col, ...) / records (col, ...)
    local rec_table = trimmed:match('^[Rr][Ee][Cc][Oo][Rr][Dd][Ss]%s+([%w_."]+)%s*%([^)]*$')
    if rec_table then
        add_columns(acc, symbols, find_table(symbols, rec_table))
        return acc, start
    end
    if trimmed:match('^[Rr][Ee][Cc][Oo][Rr][Dd][Ss]%s*%([^)]*$') then
        add_columns(acc, symbols, enclosing_table())
        return acc, start
    end
    if kind == 'records' then
        local enum = before:match('([%w_]+)%.[%w_]*$')
        if enum then
            for _, e in ipairs(symbols.enums) do
                if unquote(e.name) == enum then
                    add(acc, e.values, 'enum_value', e.name)
                end
            end
        end
        return acc, start
    end

    if kind == 'indexes' then
        add_columns(acc, symbols, enclosing_table())
        return acc, start
    end

    if kind == 'tablegroup' then
        add_tables(acc, symbols)
        if not trimmed:find('%s') then
            table.insert(acc, { label = 'Note', kind = 'keyword', insert_text = 'Note: ' })
        end
        return acc, start
    end

    if kind == 'table' or kind == 'tablepartial' then
        if trimmed == word then
            add_keywords(acc, TABLE_KEYWORDS)
            return acc, start
        end
        local typed = trimmed:match('^[%w_]+%s+([%w_.]*)$')
            or trimmed:match('^"[^"]*"%s+([%w_.]*)$')
        if typed then
            add(acc, M.TYPES, 'type')
            local cfg = require('dbms.config').options.completion
            add(acc, (cfg.dbml and cfg.dbml.types) or {}, 'type')
            for _, e in ipairs(symbols.enums) do
                local full = e.schema and (e.schema .. '.' .. e.name) or e.name
                table.insert(acc, { label = full, kind = 'enum', detail = 'enum' })
            end
            return acc, col - #typed
        end
        return {}, start
    end

    if #stack == 0 and trimmed == word then
        add_keywords(acc, TOP_KEYWORDS)
    end
    return acc, start
end

return M
