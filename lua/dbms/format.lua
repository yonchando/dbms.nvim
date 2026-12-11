---DBML formatter: a pretty-printer over the tree-sitter-dbml parse tree.
---
---Blocks get one item per line, inline nodes get normalized spacing, table
---columns are aligned. Strings, expressions, quoted identifiers and comments
---are kept verbatim. Input with a syntax error is never changed.

local M = {}

local LANG = 'dbml'

-- Leaves whose source text is kept exactly as written.
local VERBATIM = {
    string = true,
    multiline_string = true,
    expression = true,
    quoted_identifier = true,
    comment = true,
}

-- Tables whose consecutive columns are aligned.
local ALIGNED = { table = true, table_partial = true }

-- No space before these tokens / after these tokens. `(` gets a space only after a keyword.
local NO_SPACE_BEFORE = {
    [','] = true,
    [':'] = true,
    [')'] = true,
    [']'] = true,
    ['.'] = true,
    ['[]'] = true,
}
local NO_SPACE_AFTER = { ['('] = true, ['['] = true, ['.'] = true, ['~'] = true }

---@class DbmsFormatOpts
---@field indent? string|integer  indent unit, or a number of spaces (default 2 spaces)
---@field align? boolean          align table columns (default true)

---@param node TSNode
---@return boolean
local function has_comment(node)
    if node:type() == 'comment' then
        return true
    end
    for child in node:iter_children() do
        if has_comment(child) then
            return true
        end
    end
    return false
end

---@param node TSNode
---@return TSNode|nil
local function first_error(node)
    if node:type() == 'ERROR' or node:missing() then
        return node
    end
    for child in node:iter_children() do
        if child:has_error() then
            return first_error(child) or child
        end
    end
end

---@class DbmsFormatter
---@field src string
---@field unit string
---@field align boolean
---@field out string[]
local F = {}
F.__index = F

---@param node TSNode
---@return string
function F:text(node)
    return vim.treesitter.get_node_text(node, self.src)
end

---@class DbmsFormatToken
---@field s string   source text
---@field kw boolean a keyword (Table, records, ...)

---Leaf tokens of `node`, in order.
---@param node TSNode
---@param acc DbmsFormatToken[]
function F:leaves(node, acc)
    local t = node:type()
    if VERBATIM[t] or node:child_count() == 0 then
        local s = self:text(node)
        if not VERBATIM[t] then
            s = s:gsub('%s+', ' ')
        end
        table.insert(acc, { s = s, kw = not node:named() and s:match('^%a+$') ~= nil })
        return
    end
    for child in node:iter_children() do
        self:leaves(child, acc)
    end
end

---@param tokens DbmsFormatToken[]
---@return string
local function join(tokens)
    local parts, prev = {}, nil
    for _, tok in ipairs(tokens) do
        local space = prev
            and not NO_SPACE_BEFORE[tok.s]
            and not NO_SPACE_AFTER[prev.s]
            and (tok.s ~= '(' or prev.kw)
        if space then
            table.insert(parts, ' ')
        end
        table.insert(parts, tok.s)
        prev = tok
    end
    return table.concat(parts)
end

---Nodes printed on one line, with normalized spacing (verbatim when it holds a comment).
---@param nodes TSNode[]
---@return string
function F:inline(nodes)
    local tokens = {}
    for _, n in ipairs(nodes) do
        self:leaves(n, tokens)
    end
    return join(tokens)
end

---Append `s` (which may span lines) at `depth`: only its first line is re-indented.
---@param s string
---@param depth integer
function F:emit(s, depth)
    local parts = vim.split(s, '\n', { plain = true })
    table.insert(self.out, self.unit:rep(depth) .. parts[1])
    for i = 2, #parts do
        table.insert(self.out, parts[i])
    end
end

---@param node TSNode
---@return TSNode|nil
local function open_brace(node)
    for child in node:iter_children() do
        if child:type() == '{' then
            return child
        end
    end
end

---Column parts: name, type, rest (settings), or nil when the column can't be split.
---@param node TSNode
---@return string|nil, string|nil, string|nil
function F:column_parts(node)
    if has_comment(node) then
        return
    end
    local name = node:field('name')[1]
    local typ = node:field('type')[1]
    if not name or not typ then
        return
    end
    local rest = {}
    for child in node:iter_children() do
        if child:id() ~= name:id() and child:id() ~= typ:id() then
            table.insert(rest, child)
        end
    end
    return self:inline({ name }), self:inline({ typ }), (#rest > 0 and self:inline(rest) or nil)
end

---Print a run of aligned columns, each with its trailing comment if any.
---@param run { col: TSNode, comment: TSNode|nil }[]
---@param depth integer
function F:emit_columns(run, depth)
    local rows, wname, wtype = {}, 0, 0
    for _, entry in ipairs(run) do
        local name, typ, rest = self:column_parts(entry.col)
        table.insert(rows, { name, typ, rest, entry.comment and self:text(entry.comment) })
        wname = math.max(wname, vim.fn.strdisplaywidth(name))
        if rest then
            wtype = math.max(wtype, vim.fn.strdisplaywidth(typ))
        end
    end
    for _, r in ipairs(rows) do
        local line = r[1] .. (' '):rep(wname - vim.fn.strdisplaywidth(r[1]) + 1) .. r[2]
        if r[3] then
            line = line .. (' '):rep(wtype - vim.fn.strdisplaywidth(r[2]) + 1) .. r[3]
        end
        if r[4] then
            line = line .. ' ' .. r[4]
        end
        self:emit(line, depth)
    end
end

---Print one item (block or inline) at `depth`.
---@param node TSNode
---@param depth integer
function F:item(node, depth)
    local t = node:type()
    if t == 'comment' then
        self:emit(self:text(node), depth)
        return
    end
    local brace = open_brace(node)
    if not brace then
        if has_comment(node) then
            self:emit(self:text(node), depth)
        else
            self:emit(self:inline({ node }), depth)
        end
        return
    end

    local header, body = {}, {}
    local seen_open = false
    for child in node:iter_children() do
        if child:id() == brace:id() then
            seen_open = true
        elseif not seen_open then
            table.insert(header, child)
        elseif child:type() ~= '}' then
            table.insert(body, child)
        end
    end
    for _, h in ipairs(header) do
        if has_comment(h) then
            -- A comment inside the header: leave the whole block as written.
            self:emit(self:text(node), depth)
            return
        end
    end

    local head = self:inline(header)
    if #body == 0 then
        self:emit(head .. ' {}', depth)
        return
    end
    self:emit(head .. ' {', depth)
    local brace_row = brace:end_()
    self:body(body, depth + 1, brace_row, ALIGNED[t] and self.align, false)
    self:emit('}', depth)
end

---@param node TSNode
---@return boolean
function F:multiline(node)
    return open_brace(node) ~= nil or node:start() ~= node:end_()
end

---Print a list of items, keeping single blank lines and trailing comments.
---@param items TSNode[]
---@param depth integer
---@param prev_row integer|nil  last row of what precedes the first item
---@param align boolean         align runs of columns
---@param top boolean           top level: blank line after every definition
function F:body(items, depth, prev_row, align, top)
    local prev_type
    local prev_multiline ---@type boolean|nil  last non-comment definition was a block
    local i = 1
    while i <= #items do
        local node = items[i]
        local srow = node:start()
        local t = node:type()

        if t == 'comment' and prev_row and srow == prev_row and #self.out > 0 then
            -- Trailing comment: stays at the end of its line.
            self.out[#self.out] = self.out[#self.out] .. ' ' .. self:text(node)
            prev_row = node:end_()
            i = i + 1
        else
            local blank = prev_type ~= nil and prev_row ~= nil and srow > prev_row + 1
            if
                top
                and prev_multiline ~= nil
                and t ~= 'comment'
                and (prev_multiline or self:multiline(node))
            then
                -- Blocks are set apart; runs of one-line definitions (Ref: ...) stay together.
                blank = true
            end
            if blank then
                table.insert(self.out, '')
            end

            if align and t == 'column' and self:column_parts(node) then
                -- Collect the run: columns on consecutive lines, each with an optional
                -- trailing comment; a blank line or any other item ends it.
                local run, last, j = {}, nil, i
                while j <= #items do
                    local col = items[j]
                    if
                        col:type() ~= 'column'
                        or (last and col:start() ~= last:end_() + 1)
                        or not self:column_parts(col)
                    then
                        break
                    end
                    local entry = { col = col }
                    last, j = col, j + 1
                    local c = items[j]
                    if
                        c
                        and c:type() == 'comment'
                        and c:start() == col:end_()
                        and c:start() == c:end_()
                    then
                        entry.comment, last, j = c, c, j + 1
                    end
                    table.insert(run, entry)
                end
                self:emit_columns(run, depth)
                prev_row = last:end_()
                i = j
            else
                self:item(node, depth)
                prev_row = node:end_()
                i = i + 1
            end
            prev_type = t
            if t ~= 'comment' then
                prev_multiline = self:multiline(node)
            end
        end
    end
end

---@param opts? DbmsFormatOpts
---@return string
local function indent_unit(opts)
    local indent = opts and opts.indent
    if type(indent) == 'number' then
        return (' '):rep(indent)
    elseif type(indent) == 'string' then
        return indent
    end
    return '  '
end

---Format DBML source text.
---@param text string
---@param opts? DbmsFormatOpts
---@return string|nil formatted, string|nil err
function M.format_text(text, opts)
    local ok, parser = pcall(vim.treesitter.get_string_parser, text, LANG)
    if not ok then
        return nil, 'the dbml tree-sitter parser is not installed (:DbmsInstallParser)'
    end
    local root = parser:parse()[1]:root()
    if root:has_error() then
        local bad = first_error(root) or root
        local row, col = bad:start()
        return nil, ('syntax error at line %d, column %d'):format(row + 1, col + 1)
    end

    local self = setmetatable({
        src = text,
        unit = indent_unit(opts),
        align = not (opts and opts.align == false),
        out = {},
    }, F)
    local items = {}
    for child in root:iter_children() do
        table.insert(items, child)
    end
    self:body(items, 0, nil, false, true)
    if #self.out == 0 then
        return ''
    end
    return table.concat(self.out, '\n') .. '\n'
end

---Formatter options for buffer `buf`: config, else the buffer's indent settings.
---@param buf integer
---@return DbmsFormatOpts
function M.buf_opts(buf)
    local cfg = require('dbms.config').options.format or {}
    local indent = cfg.indent
    if indent == nil then
        if not vim.bo[buf].expandtab then
            indent = '\t'
        else
            indent = vim.api.nvim_buf_call(buf, vim.fn.shiftwidth)
        end
    end
    return { indent = indent, align = cfg.align ~= false }
end

---Replace lines `first`..`last` (0-based, end-exclusive) of `buf` with `new`,
---touching only the lines that differ.
---@param buf integer
---@param first integer
---@param old string[]
---@param new string[]
local function apply(buf, first, old, new)
    local diff = (vim.text and vim.text.diff) or vim.diff
    local a = #old > 0 and table.concat(old, '\n') .. '\n' or ''
    local b = #new > 0 and table.concat(new, '\n') .. '\n' or ''
    local hunks = diff(a, b, { result_type = 'indices' }) --[[@as integer[][] ]]
    for h = #hunks, 1, -1 do
        local sa, ca, sb, cb = unpack(hunks[h])
        local repl = vim.list_slice(new, sb, sb + cb - 1)
        if ca == 0 then
            vim.api.nvim_buf_set_lines(buf, first + sa, first + sa, false, repl)
        else
            vim.api.nvim_buf_set_lines(buf, first + sa - 1, first + sa - 1 + ca, false, repl)
        end
    end
end

---Top-level definitions that touch rows `l1`..`l2` (0-based, inclusive),
---widened to whole lines.
---@param text string
---@param l1 integer
---@param l2 integer
---@return integer|nil first, integer|nil last
local function definitions_range(text, l1, l2)
    local ok, parser = pcall(vim.treesitter.get_string_parser, text, LANG)
    if not ok then
        return
    end
    local first, last
    for child in parser:parse()[1]:root():iter_children() do
        local s, _, e = child:range()
        if s <= l2 and e >= l1 then
            first = first and math.min(first, s) or s
            last = last and math.max(last, e) or e
        end
    end
    return first or l1, last or l2
end

---Format buffer `buf`, or only the definitions touching `range` (1-based lines).
---@param buf? integer
---@param range? { [1]: integer, [2]: integer }
---@return boolean ok
function M.format_buf(buf, range)
    buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local first, last = 0, #lines - 1
    if range then
        local f, l = definitions_range(table.concat(lines, '\n'), range[1] - 1, range[2] - 1)
        first, last = f or first, l or last
    end
    local old = vim.list_slice(lines, first + 1, last + 1)
    local out, err = M.format_text(table.concat(old, '\n'), M.buf_opts(buf))
    if not out then
        vim.notify('dbms.nvim: not formatted: ' .. err, vim.log.levels.WARN)
        return false
    end
    local new = out == '' and {} or vim.split(out:gsub('\n$', ''), '\n', { plain = true })
    if range and #new == 0 then
        return true
    end
    apply(buf, first, old, new)
    return true
end

---'formatexpr' for dbml buffers: `gq` formats the definitions it covers.
---@return integer
function M.formatexpr()
    if vim.v.char ~= '' then
        -- Auto-wrap while typing: let Vim do it.
        return 1
    end
    local l1 = vim.v.lnum
    M.format_buf(0, { l1, l1 + vim.v.count - 1 })
    return 0
end

return M
