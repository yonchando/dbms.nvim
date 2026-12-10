---Async CLI runner for metadata queries.
---`run(argv, cb)`: cb({ ok = true, rows = string[][] }) or cb({ ok = false, err = string }),
---always exactly once and on the main loop. Rows are output lines split on tabs.

local M = {}

M.timeout = 30000

---@param stdout string
---@return string[][]
function M.parse_rows(stdout)
    local rows = {}
    for _, line in ipairs(vim.split(stdout or '', '\n', { plain = true })) do
        line = line:gsub('\r$', '')
        if line ~= '' then
            table.insert(rows, vim.split(line, '\t', { plain = true }))
        end
    end
    return rows
end

---First meaningful stderr line, without "psql: error:" / "ERROR 1045 (28000):" style prefixes.
---@param stderr string
---@param code integer
---@return string
function M.error_line(stderr, code)
    for _, line in ipairs(vim.split(stderr or '', '\n', { plain = true })) do
        line = vim.trim(line)
        if line ~= '' then
            line = line:gsub('^psql: error: ', ''):gsub('^Error: ', '')
            return line
        end
    end
    return 'exited with code ' .. tostring(code)
end

---@param argv string[]
---@param cb fun(res: { ok: boolean, rows?: string[][], err?: string })
function M.run(argv, cb)
    local done = false
    local function finish(res)
        if done then
            return
        end
        done = true
        vim.schedule(function()
            cb(res)
        end)
    end
    if vim.fn.executable(argv[1]) == 0 then
        return finish({ ok = false, err = argv[1] .. ' not found' })
    end
    local ok, err = pcall(vim.system, argv, { text = true, timeout = M.timeout }, function(out)
        if out.code == 0 then
            finish({ ok = true, rows = M.parse_rows(out.stdout) })
        elseif out.code == 124 then
            finish({ ok = false, err = 'timed out after ' .. (M.timeout / 1000) .. 's' })
        else
            finish({
                ok = false,
                err = M.error_line(out.stderr ~= '' and out.stderr or out.stdout, out.code),
            })
        end
    end)
    if not ok then
        finish({ ok = false, err = tostring(err) })
    end
end

return M
