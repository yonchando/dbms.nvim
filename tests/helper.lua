FAILS = 0
function T(name, ok)
    if not ok then
        FAILS = FAILS + 1
    end
    print((ok and 'PASS ' or 'FAIL ') .. name)
end
function DONE()
    print(FAILS == 0 and 'ALL PASS' or (FAILS .. ' FAILED'))
end

---Point sources, consoles and diagrams at a fresh temp dir.
---@return string dir
function TMP_CONFIG(extra)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    require('dbms.config').setup(vim.tbl_deep_extend('force', {
        ui = {
            sources_file = dir .. '/sources.json',
            console = { dir = dir .. '/console' },
            diagram = { dir = dir .. '/diagram' },
        },
    }, extra or {}))
    return dir
end

---Wait for scheduled callbacks.
function SETTLE(ms)
    vim.wait(ms or 50, function()
        return false
    end)
end

---First panel line containing `text` (plain find), or nil.
---@param text string
---@return integer|nil
function LINE_OF(text)
    local buf = require('dbms.ui.panel').handles()
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        if line:find(text, 1, true) then
            return i
        end
    end
end
