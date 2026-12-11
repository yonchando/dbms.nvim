---blink.cmp source for DBML, registered by require('dbms.completion').setup().

local completion = require('dbms.completion')

local source = {}

function source.new()
    return setmetatable({}, { __index = source })
end

function source:enabled()
    return vim.bo.filetype == 'dbml'
end

function source:get_trigger_characters()
    return completion.trigger_characters
end

function source:get_completions(ctx, callback)
    -- blink v2: ctx.pos (0-based); v1: ctx.cursor ({ 1-based row, col }).
    local row, col
    if ctx.pos then
        row, col = ctx.pos.row, ctx.pos.col
    else
        row, col = ctx.cursor[1] - 1, ctx.cursor[2]
    end
    callback({
        items = completion.lsp_items(ctx.bufnr, row, col),
        is_incomplete_forward = false,
        is_incomplete_backward = false,
    })
end

return source
