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

---Point sources and consoles at a fresh temp dir.
---@return string dir
function TMP_CONFIG(extra)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    require('dbms.config').setup(vim.tbl_deep_extend('force', {
        ui = { sources_file = dir .. '/sources.json', console = { dir = dir .. '/console' } },
    }, extra or {}))
    return dir
end

---Wait for scheduled callbacks.
function SETTLE(ms)
    vim.wait(ms or 50, function()
        return false
    end)
end
