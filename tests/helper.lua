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
