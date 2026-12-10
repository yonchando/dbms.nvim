#!/usr/bin/env bash
# Run the dbms.nvim headless test scripts.
#
#   tests/run.sh            run all tests
#   tests/run.sh config     run only tests/test_config.lua
#
# Each test prints PASS/FAIL lines and ends with "ALL PASS" or "N FAILED".

set -u
cd "$(dirname "$0")/.."

ORDER=(config dadbod treesitter)
if [ $# -gt 0 ]; then
    ORDER=("$@")
fi

failed=0
for name in "${ORDER[@]}"; do
    file="tests/test_${name}.lua"
    if [ ! -f "$file" ]; then
        printf '%-12s missing (%s)\n' "$name" "$file"
        failed=1
        continue
    fi
    out="$(nvim --headless -u NONE -i NONE --cmd 'set rtp+=.' --cmd 'runtime plugin/dbms.lua' \
        -c "luafile $file" -c 'qa!' 2>&1 | sed 's/PASS /\nPASS /g;s/FAIL /\nFAIL /g')"
    pass=$(grep -c '^PASS' <<<"$out")
    fail=$(grep -c '^FAIL' <<<"$out")
    if [ "$fail" -eq 0 ] && [ "$pass" -gt 0 ] && ! grep -qE 'E5113|[0-9]+ FAILED' <<<"$out"; then
        printf '%-12s ok   (%d checks)\n' "$name" "$pass"
    else
        printf '%-12s FAIL (%d passed, %d failed)\n' "$name" "$pass" "$fail"
        grep -E '^FAIL|E5113|Error' <<<"$out" | sed 's/^/    /'
        failed=1
    fi
done
exit "$failed"
