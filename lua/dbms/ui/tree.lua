---Database tree (nui.tree): title → sources → [schemas →] Tables / Views / Sequences
---→ table → Columns / Keys / Indexes; then Consoles → sources → console files;
---then Diagrams → .dbml files.
---
---Loaded data and expand state live in module-level `state`, outside the NuiTree, so
---reopening the panel restores both. Every change rebuilds the node list from `state`
---(the trees are small), then re-applies the expand state and renders.

local M = {}

local ICONS = {
    collapsed = '\u{25B8}',
    expanded = '\u{25BE}',
    help = '\u{F0625}', -- nf-md-help
    title = '\u{F01BC}', -- nf-md-database
    source = '\u{F01BC}',
    schema = '\u{F0645}', -- nf-md-file_tree
    tables = '\u{F04EB}', -- nf-md-table
    views = '\u{F0208}', -- nf-md-eye
    sequences = '\u{F0521}', -- nf-md-timeline_text_outline
    table = '\u{F04EB}',
    view = '\u{F0208}',
    sequence = '\u{F0521}',
    columns = '\u{F0835}', -- nf-md-table_column
    keys = '\u{F0306}', -- nf-md-key
    indexes = '\u{F0339}', -- nf-md-lightning_bolt
    column = '\u{F0835}',
    key = '\u{F0306}',
    index = '\u{F0339}',
    consoles = '\u{F018D}', -- nf-md-console
    console = '\u{F0219}', -- nf-md-file
    diagrams = '\u{F1049}', -- nf-md-sitemap
    diagram = '\u{F0219}',
}

local DRIVER_ICONS = {
    postgresql = '\u{E76E}', -- nf-dev-postgresql
    postgres = '\u{E76E}',
    mysql = '\u{E704}', -- nf-dev-mysql
    mariadb = '\u{E704}',
    sqlite = '\u{E7C4}', -- nf-dev-sqllite
    sqlite3 = '\u{E7C4}',
    oracle = '\u{F01BC}',
    redis = '\u{E76D}', -- nf-dev-redis
}

local TEXT_HL = {
    source = 'DbmsSource',
    schema = 'DbmsSchema',
    group = 'DbmsGroup',
    table = 'DbmsTable',
    view = 'DbmsTable',
    sequence = 'DbmsTable',
    column = 'DbmsItem',
    key = 'DbmsItem',
    index = 'DbmsItem',
    loading = 'DbmsDetail',
    empty = 'DbmsDetail',
    hint = 'DbmsDetail',
    root = 'DbmsSource',
    consoles_root = 'DbmsSource',
    console_source = 'DbmsSource',
    console = 'DbmsItem',
    diagrams_root = 'DbmsSource',
    diagram = 'DbmsItem',
    unsupported = 'DbmsDetail',
    error = 'DbmsError',
}

---The root node holding every source.
local ROOT_ID = 'db'
---The root node holding every source's console files.
local CONSOLES_ID = 'consoles'
---The root node holding the .dbml diagram files.
local DIAGRAMS_ID = 'diagrams'

local state = {
    ---@type NuiTree|nil
    tree = nil,
    ---node id → load result. Sources/schemas: { ok, rows | err }.
    ---Tables: { columns = res, keys = res, indexes = res } (each res nil while loading).
    data = {},
    ---node id → true
    expanded = {},
    ---node id → true once it has been rendered (for expanded-by-default nodes)
    seen = {},
    ---node id → true while a load is running
    loading = {},
    ---node id → token of the newest load; older results are dropped
    tokens = {},
}

function M.set_highlights()
    local set = vim.api.nvim_set_hl
    set(0, 'DbmsTitle', { link = 'Title', default = true })
    set(0, 'DbmsHelpHint', { link = 'Comment', default = true })
    set(0, 'DbmsIcon', { link = 'Special', default = true })
    set(0, 'DbmsSource', { link = 'Directory', default = true })
    set(0, 'DbmsSchema', { link = 'Type', default = true })
    set(0, 'DbmsGroup', { link = 'Label', default = true })
    set(0, 'DbmsTable', { link = 'Identifier', default = true })
    set(0, 'DbmsItem', { link = 'Normal', default = true })
    set(0, 'DbmsDetail', { link = 'Comment', default = true })
    set(0, 'DbmsError', { link = 'DiagnosticError', default = true })
end

---@return string
local function with_space(icon)
    return (icon and icon ~= '') and (icon .. ' ') or ''
end

---@return integer
local function panel_width()
    local _, winid = require('dbms.ui.panel').handles()
    if winid then
        return vim.api.nvim_win_get_width(winid)
    end
    return require('dbms.config').options.ui.width
end

---@return NuiLine[]
local function prepare_title()
    local Line = require('nui.line')
    local left = with_space(ICONS.title) .. 'Database'
    local hint = with_space(ICONS.help) .. 'Help <?>'
    local used = vim.fn.strdisplaywidth(' ' .. left) + vim.fn.strdisplaywidth(hint)
    local line = Line()
    line:append(' ')
    line:append(with_space(ICONS.title), 'DbmsIcon')
    line:append('Database', 'DbmsTitle')
    line:append(string.rep(' ', math.max(1, panel_width() - used)))
    line:append(hint, 'DbmsHelpHint')
    return { line, Line() }
end

---@param node NuiTree.Node
---@return NuiLine|NuiLine[]
local function prepare_node(node)
    if node.kind == 'title' then
        return prepare_title()
    end
    local Line = require('nui.line')
    local line = Line()
    line:append(string.rep('  ', node:get_depth() - 1))
    local slot = vim.fn.strdisplaywidth(with_space(ICONS.collapsed))
    if node.expandable then
        line:append(
            with_space(node:is_expanded() and ICONS.expanded or ICONS.collapsed),
            'DbmsIcon'
        )
    else
        line:append(string.rep(' ', slot))
    end
    if node.icon then
        line:append(with_space(node.icon), 'DbmsIcon')
    end
    line:append(node.text, TEXT_HL[node.kind] or 'DbmsItem')
    if node.detail and node.detail ~= '' then
        line:append(' ' .. node.detail, 'DbmsDetail')
    end
    return line
end

-- Node builders --------------------------------------------------------------

local function Node(fields, children)
    return require('nui.tree').Node(fields, children or {})
end

local function message(parent_id, kind, text)
    return Node({ id = parent_id .. '/' .. kind, kind = kind, text = text })
end

---Children for a pending/failed/empty load, or nil when `res` holds data.
---@return NuiTree.Node[]|nil
local function status_children(id, res)
    if res == nil then
        if state.loading[id] then
            return { message(id, 'loading', 'Loading…') }
        end
        return {}
    end
    if not res.ok then
        return { message(id, 'error', res.err) }
    end
    return nil
end

---@param ctx table { source, url, schema? }
---@param id string
---@param res table|nil table load result
local function table_children(ctx, id, res)
    if res == nil then
        return state.loading[id] and { message(id, 'loading', 'Loading…') } or {}
    end
    local groups = {}
    local specs = {
        {
            key = 'columns',
            title = 'Columns',
            kind = 'column',
            format = function(r)
                local detail = r[2] or ''
                if r[3] == 'NO' then
                    detail = detail .. ' NOT NULL'
                end
                if r[4] and r[4] ~= '' then
                    detail = detail .. ' = ' .. r[4]
                end
                return r[1], detail
            end,
        },
        {
            key = 'keys',
            title = 'Keys',
            kind = 'key',
            format = function(r)
                return r[2] or r[1], (r[2] and r[1] ~= '') and r[1] or nil
            end,
        },
        {
            key = 'indexes',
            title = 'Indexes',
            kind = 'index',
            format = function(r)
                local detail = '(' .. (r[2] or '') .. ')'
                if r[3] == '1' then
                    detail = detail .. ' UNIQUE'
                end
                return r[1], detail
            end,
        },
    }
    for _, spec in ipairs(specs) do
        local gid = id .. '/g:' .. spec.key
        local part = res[spec.key]
        local children
        local count
        if part == nil then
            children = { message(gid, 'loading', 'Loading…') }
        elseif not part.ok then
            children = { message(gid, 'error', part.err) }
        elseif #part.rows == 0 then
            children = { message(gid, 'empty', '(none)') }
            count = 0
        else
            children = {}
            count = #part.rows
            for _, r in ipairs(part.rows) do
                local text, detail = spec.format(r)
                table.insert(
                    children,
                    Node({
                        id = gid .. '/' .. text,
                        kind = spec.kind,
                        icon = ICONS[spec.kind],
                        text = text,
                        detail = detail,
                    })
                )
            end
        end
        table.insert(
            groups,
            Node({
                id = gid,
                kind = 'group',
                icon = ICONS[spec.key],
                text = spec.title,
                detail = count and ('(' .. count .. ')') or nil,
                expandable = true,
            }, children)
        )
    end
    return groups
end

local OBJECT_GROUPS = {
    { kind = 'table', key = 'tables', title = 'Tables' },
    { kind = 'view', key = 'views', title = 'Views' },
    { kind = 'sequence', key = 'sequences', title = 'Sequences' },
}

---Tables / Views / Sequences groups from `kind\tname` rows (empty groups hidden).
---@param ctx table { source, url, schema? }
---@param parent_id string
---@param rows string[][]
local function object_groups(ctx, parent_id, rows)
    local by_kind = {}
    for _, r in ipairs(rows) do
        by_kind[r[1]] = by_kind[r[1]] or {}
        table.insert(by_kind[r[1]], r[2])
    end
    local groups = {}
    for _, g in ipairs(OBJECT_GROUPS) do
        local names = by_kind[g.kind]
        if names and #names > 0 then
            local gid = parent_id .. '/g:' .. g.key
            local children = {}
            for _, name in ipairs(names) do
                local nid = gid .. '/' .. name
                local fields = {
                    id = nid,
                    kind = g.kind,
                    icon = ICONS[g.kind],
                    text = name,
                    source = ctx.source,
                    url = ctx.url,
                    schema = ctx.schema,
                    object = name,
                }
                local kids = {}
                if g.kind == 'table' then
                    fields.expandable = true
                    fields.loadable = 'table'
                    kids = table_children(ctx, nid, state.data[nid])
                end
                table.insert(children, Node(fields, kids))
            end
            table.insert(
                groups,
                Node({
                    id = gid,
                    kind = 'group',
                    icon = ICONS[g.key],
                    text = g.title,
                    detail = '(' .. #names .. ')',
                    expandable = true,
                    source = ctx.source,
                    url = ctx.url,
                }, children)
            )
        end
    end
    if #groups == 0 then
        return { message(parent_id, 'empty', '(none)') }
    end
    return groups
end

---@param src dbms.Source
---@return NuiTree.Node
local function source_node(src)
    local drivers = require('dbms.drivers')
    local id = 'src:' .. src.name
    local scheme = drivers.scheme(src.url) or '?'
    local driver = drivers.get(src.url)
    local ctx = { source = src.name, url = src.url }
    local children
    if not driver then
        children = { message(id, 'unsupported', 'browsing not supported yet') }
    elseif driver.check(src.url) then
        children = { message(id, 'error', driver.check(src.url)) }
    else
        local res = state.data[id]
        children = status_children(id, res)
        if not children then
            if driver.has_schemas then
                children = {}
                for _, r in ipairs(res.rows) do
                    local sid = id .. '/s:' .. r[1]
                    local sctx = { source = src.name, url = src.url, schema = r[1] }
                    table.insert(
                        children,
                        Node(
                            {
                                id = sid,
                                kind = 'schema',
                                icon = ICONS.schema,
                                text = r[1],
                                expandable = true,
                                loadable = 'objects',
                                source = src.name,
                                url = src.url,
                                schema = r[1],
                            },
                            status_children(sid, state.data[sid])
                                or object_groups(sctx, sid, state.data[sid].rows)
                        )
                    )
                end
                if #children == 0 then
                    children = { message(id, 'empty', '(no schemas)') }
                end
            else
                children = object_groups(ctx, id, res.rows)
            end
        end
    end
    return Node({
        id = id,
        kind = 'source',
        icon = DRIVER_ICONS[scheme:lower()] or ICONS.source,
        text = src.name,
        detail = scheme,
        expandable = true,
        loadable = driver
                and not driver.check(src.url)
                and (driver.has_schemas and 'schemas' or 'objects')
            or nil,
        source = src.name,
        url = src.url,
    }, children)
end

---Expanded by default the first time it is rendered; afterwards the user's choice sticks.
---@param id string
local function expand_once(id)
    if not state.seen[id] then
        state.seen[id] = true
        state.expanded[id] = true
    end
end

---Consoles root: source → its console files (read from disk on every render).
---@param list dbms.Source[]
---@return NuiTree.Node
local function consoles_root(list)
    local console = require('dbms.console')
    local drivers = require('dbms.drivers')
    local children = {}
    if #list == 0 then
        table.insert(children, message(CONSOLES_ID, 'hint', 'No sources'))
    end
    for _, src in ipairs(list) do
        local id = 'con:' .. src.name
        local files = {}
        for _, path in ipairs(console.list(src.name)) do
            local name = vim.fs.basename(path)
            table.insert(
                files,
                Node({
                    id = id .. '/' .. name,
                    kind = 'console',
                    icon = ICONS.console,
                    text = name,
                    path = path,
                    source = src.name,
                })
            )
        end
        if #files == 0 then
            files = { message(id, 'empty', '(none: press n)') }
        end
        local scheme = drivers.scheme(src.url) or '?'
        table.insert(
            children,
            Node({
                id = id,
                kind = 'console_source',
                icon = DRIVER_ICONS[scheme:lower()] or ICONS.source,
                text = src.name,
                detail = '(' .. (files[1].kind == 'console' and #files or 0) .. ')',
                expandable = true,
                source = src.name,
            }, files)
        )
    end
    expand_once(CONSOLES_ID)
    return Node({
        id = CONSOLES_ID,
        kind = 'consoles_root',
        icon = ICONS.consoles,
        text = 'Consoles',
        expandable = true,
    }, children)
end

---Diagrams root: the .dbml files (read from disk on every render).
---@return NuiTree.Node
local function diagrams_root()
    local files = {}
    for _, path in ipairs(require('dbms.diagram').list()) do
        local name = vim.fs.basename(path)
        table.insert(
            files,
            Node({
                id = DIAGRAMS_ID .. '/' .. name,
                kind = 'diagram',
                icon = ICONS.diagram,
                text = name,
                path = path,
            })
        )
    end
    local count = #files
    if count == 0 then
        files = { message(DIAGRAMS_ID, 'empty', '(none: press n)') }
    end
    expand_once(DIAGRAMS_ID)
    return Node({
        id = DIAGRAMS_ID,
        kind = 'diagrams_root',
        icon = ICONS.diagrams,
        text = 'Diagrams',
        detail = '(' .. count .. ')',
        expandable = true,
    }, files)
end

---@return NuiTree.Node[]
local function root_nodes()
    local list = require('dbms.sources').list()
    local children = {}
    if #list == 0 then
        table.insert(
            children,
            Node({ id = 'db/hint', kind = 'hint', text = 'No sources: press A to add one' })
        )
    end
    for _, src in ipairs(list) do
        table.insert(children, source_node(src))
    end
    -- The roots start expanded; once seen, the user's collapse sticks.
    expand_once(ROOT_ID)
    return {
        Node({ id = 'title', kind = 'title', text = '' }),
        Node({
            id = ROOT_ID,
            kind = 'root',
            icon = ICONS.title,
            text = 'Database',
            expandable = true,
        }, children),
        consoles_root(list),
        diagrams_root(),
    }
end

-- Rendering ------------------------------------------------------------------

local function tree_ok()
    return state.tree ~= nil and vim.api.nvim_buf_is_valid(state.tree.bufnr)
end

---Rebuild every node from `state`, re-apply expand state, render.
function M.render()
    if not tree_ok() then
        return
    end
    local tree = state.tree
    tree:set_nodes(root_nodes())
    -- Expand parents before children (shorter ids first).
    local ids = vim.tbl_keys(state.expanded)
    table.sort(ids, function(a, b)
        return #a < #b
    end)
    for _, id in ipairs(ids) do
        local node = tree:get_node(id)
        if node then
            node:expand()
        end
    end
    tree:render()
end

local render_pending = false

---Coalesce redraws: any number of requests in one event-loop turn cause one render.
function M.request_render()
    if render_pending then
        return
    end
    render_pending = true
    vim.schedule(function()
        render_pending = false
        M.render()
    end)
end

-- Loading ----------------------------------------------------------------------

---@param id string
---@return integer token
local function next_token(id)
    state.tokens[id] = (state.tokens[id] or 0) + 1
    return state.tokens[id]
end

---@param node NuiTree.Node node with `loadable`
function M.load(node)
    local runner = require('dbms.runner')
    local driver = require('dbms.drivers').get(node.url)
    if not driver then
        return
    end
    local id = node.id
    local token = next_token(id)
    state.loading[id] = true
    state.data[id] = nil

    local function argv(sql)
        local ok, cmd = pcall(driver.argv, node.url, sql)
        return ok and cmd or nil, not ok and tostring(cmd) or nil
    end

    if node.loadable == 'table' then
        local result = {}
        state.data[id] = result
        local pending = 3
        for _, key in ipairs({ 'columns', 'keys', 'indexes' }) do
            local cmd, err = argv(driver[key](node.schema, node.object))
            local function done(res)
                if state.tokens[id] ~= token then
                    return
                end
                result[key] = res
                pending = pending - 1
                if pending == 0 then
                    state.loading[id] = nil
                end
                M.request_render()
            end
            if cmd then
                runner.run(cmd, done)
            else
                vim.schedule(function()
                    done({ ok = false, err = err })
                end)
            end
        end
        M.request_render()
        return
    end

    local sql = node.loadable == 'schemas' and driver.schemas() or driver.objects(node.schema)
    local cmd, err = argv(sql)
    local function done(res)
        if state.tokens[id] ~= token then
            return
        end
        state.loading[id] = nil
        state.data[id] = res
        M.request_render()
    end
    if cmd then
        runner.run(cmd, done)
    else
        vim.schedule(function()
            done({ ok = false, err = err })
        end)
    end
    M.request_render()
end

-- Panel API ----------------------------------------------------------------------

---@param bufnr integer
---@param buf_options table
function M.create(bufnr, buf_options)
    M.set_highlights()
    local Tree = require('nui.tree')
    state.tree = Tree({
        bufnr = bufnr,
        buf_options = buf_options,
        nodes = {},
        get_node_id = function(node)
            return node.id
        end,
        prepare_node = prepare_node,
    })
    M.render()
    return state.tree
end

---The panel closed: drop the NuiTree, keep data and expand state.
function M.detach()
    state.tree = nil
end

---Forget everything about a source (deleted or renamed).
---@param name string
function M.forget_source(name)
    for _, prefix in ipairs({ 'src:' .. name, 'con:' .. name }) do
        for _, tbl in ipairs({ state.data, state.expanded, state.loading, state.tokens }) do
            for id in pairs(tbl) do
                if id == prefix or vim.startswith(id, prefix .. '/') then
                    tbl[id] = nil
                end
            end
        end
    end
end

---@return NuiTree.Node|nil
function M.node_under_cursor()
    if not tree_ok() then
        return nil
    end
    return state.tree:get_node()
end

---@param node NuiTree.Node
function M.toggle(node)
    if not node or not node.expandable then
        return
    end
    if state.expanded[node.id] then
        state.expanded[node.id] = nil
    else
        state.expanded[node.id] = true
        if node.loadable and state.data[node.id] == nil and not state.loading[node.id] then
            M.load(node)
            return
        end
    end
    M.render()
end

function M.toggle_node()
    M.toggle(M.node_under_cursor())
end

---Reload the nearest loadable node at or above the cursor (and drop everything below it).
function M.refresh_node()
    local node = M.node_under_cursor()
    while node and not node.loadable do
        local parent = node:get_parent_id()
        node = parent and state.tree:get_node(parent) or nil
    end
    if not node then
        M.render()
        return
    end
    for _, tbl in ipairs({ state.data, state.loading }) do
        for id in pairs(tbl) do
            if vim.startswith(id, node.id .. '/') then
                tbl[id] = nil
            end
        end
    end
    state.expanded[node.id] = true
    M.load(node)
end

---Test helper.
function M._state()
    return state
end

return M
