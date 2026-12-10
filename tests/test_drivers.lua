dofile('tests/helper.lua')
local d = require('dbms.drivers')
local runner = require('dbms.runner')

T('pg scheme', d.get('postgresql://u@h/db') == require('dbms.drivers.postgresql'))
T('postgres alias', d.get('postgres://u@h/db') == require('dbms.drivers.postgresql'))
T('mysql', d.get('mysql://u@h/db') == require('dbms.drivers.mysql'))
T('mariadb alias', d.get('mariadb://u@h/db') == require('dbms.drivers.mysql'))
T('sqlite', d.get('sqlite:/tmp/a.db') == require('dbms.drivers.sqlite'))
T('oracle unsupported', d.get('oracle://u@h/x') == nil)
T('redis unsupported', d.get('redis://localhost') == nil)

T('literal doubles quotes', d.literal("o'neil") == "'o''neil'")
T('literal mysql backslash', d.literal([[a\b]], true) == [['a\\b']])
T('ident doubles quote char', d.ident('we"ird', '"') == '"we""ird"')

local pg = require('dbms.drivers.postgresql')
local argv = pg.argv('postgresql://u@h/db', 'select 1')
T(
    'pg argv',
    argv[1] == 'psql'
        and vim.tbl_contains(argv, '-A')
        and vim.tbl_contains(argv, '-t')
        and argv[#argv - 1] == '-c'
        and argv[#argv] == 'select 1'
        and vim.tbl_contains(argv, 'postgresql://u@h/db')
)
T('pg schemas excludes catalogs', pg.schemas():find("'pg_catalog'", 1, true) ~= nil)
T('pg objects quotes schema', pg.objects("my'schema"):find("'my''schema'", 1, true) ~= nil)
T('pg indexes uses LIKE %', pg.indexes('public', 't'):find("like 'CREATE UNIQUE%'", 1, true) ~= nil)
T('pg select', pg.select('public', 'users', 100) == 'SELECT * FROM "public"."users" LIMIT 100;')

local sq = require('dbms.drivers.sqlite')
T(
    'sqlite path',
    sq.path('sqlite:/tmp/a.db') == '/tmp/a.db' and sq.path('sqlite:///tmp/a.db') == '/tmp/a.db'
)
argv = sq.argv('sqlite:/tmp/a.db', 'select 1')
T(
    'sqlite argv',
    vim.deep_equal(
        argv,
        { 'sqlite3', '-batch', '-noheader', '-separator', '\t', '/tmp/a.db', 'select 1' }
    )
)
T('sqlite check empty path', sq.check('sqlite:') ~= nil and sq.check('sqlite:/a.db') == nil)
T('sqlite select', sq.select(nil, 'users', 5) == 'SELECT * FROM "users" LIMIT 5;')

local my = require('dbms.drivers.mysql')
T('mysql select', my.select(nil, 'order', 10) == 'SELECT * FROM `order` LIMIT 10;')
T('mysql has no schemas', my.has_schemas == false and pg.has_schemas == true)

T('parse rows', vim.deep_equal(runner.parse_rows('a\tb\r\n\nc\t\n'), { { 'a', 'b' }, { 'c', '' } }))
T(
    'error line strips psql prefix',
    runner.error_line('psql: error: connection refused\nmore', 2) == 'connection refused'
)
T('error line fallback', runner.error_line('', 3) == 'exited with code 3')

local res
runner.run({ 'dbms-no-such-cli-xyz', 'x' }, function(r)
    res = r
end)
vim.wait(500, function()
    return res ~= nil
end)
T('missing cli', res and not res.ok and res.err == 'dbms-no-such-cli-xyz not found')

res = nil
runner.run({ 'printf', 'x\\ty\\nz\\tw\\n' }, function(r)
    res = r
end)
vim.wait(2000, function()
    return res ~= nil
end)
T('runner rows', res and res.ok and vim.deep_equal(res.rows, { { 'x', 'y' }, { 'z', 'w' } }))

res = nil
runner.run({ 'sh', '-c', 'echo "psql: error: boom" >&2; exit 2' }, function(r)
    res = r
end)
vim.wait(2000, function()
    return res ~= nil
end)
T('runner error', res and not res.ok and res.err == 'boom')
DONE()
