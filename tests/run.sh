#!/usr/bin/env bash
# Run the dbms.nvim headless test scripts.
#
#   tests/run.sh            run all tests
#   tests/run.sh config     run only tests/test_config.lua
#
# nui.nvim is found via $NUI, or the usual lazy.nvim / vim.pack locations.
# Each test prints PASS/FAIL lines and ends with "ALL PASS" or "N FAILED".

set -u
cd "$(dirname "$0")/.."

find_nui() {
    if [ -n "${NUI:-}" ] && [ -d "$NUI/lua/nui" ]; then
        echo "$NUI"
        return
    fi
    local data="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
    for dir in "$data/lazy/nui.nvim" "$data"/site/pack/*/opt/nui.nvim "$data"/site/pack/*/start/nui.nvim; do
        if [ -d "$dir/lua/nui" ]; then
            echo "$dir"
            return
        fi
    done
}

NUI_DIR="$(find_nui)"
if [ -z "$NUI_DIR" ]; then
    echo "nui.nvim not found; set NUI=/path/to/nui.nvim" >&2
    exit 2
fi

ORDER=(config dadbod treesitter format completion url sources drivers tree panel console)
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
    out="$(nvim --headless -u NONE -i NONE --cmd "set rtp+=.,$NUI_DIR" --cmd 'source plugin/dbms.lua' \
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
