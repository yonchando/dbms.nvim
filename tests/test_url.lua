dofile('tests/helper.lua')
local u = require('dbms.url')

local function eq(name, got, want)
    T(name .. ' -> ' .. got, got == want)
end

eq(
    '@ in password',
    u.normalize('postgresql://user:p@ss@localhost/db'),
    'postgresql://user:p%40ss@localhost/db'
)
eq(
    '# and / in password',
    u.normalize('postgresql://user:p#w/rd@localhost:5432/db'),
    'postgresql://user:p%23w%2Frd@localhost:5432/db'
)
eq(
    'only first : splits',
    u.normalize('mysql://root:a:b@localhost/shop'),
    'mysql://root:a%3Ab@localhost/shop'
)
eq(
    '? and space',
    u.normalize('mysql://root:a? b@localhost/shop'),
    'mysql://root:a%3F%20b@localhost/shop'
)
eq(
    'already encoded kept',
    u.normalize('postgresql://user:p%40ss@localhost/db'),
    'postgresql://user:p%40ss@localhost/db'
)
eq(
    'bare % encoded',
    u.normalize('postgresql://user:100%@localhost/db'),
    'postgresql://user:100%25@localhost/db'
)
eq('user only', u.normalize('mysql://root@localhost/shop'), 'mysql://root@localhost/shop')
eq(
    'user with @',
    u.normalize('postgresql://me@corp.com:pw@localhost/db'),
    'postgresql://me%40corp.com:pw@localhost/db'
)
eq(
    'empty password kept',
    u.normalize('postgresql://user:@localhost/db'),
    'postgresql://user:@localhost/db'
)
eq(
    'query kept',
    u.normalize('postgresql://u:p@ss@h/db?sslmode=require'),
    'postgresql://u:p%40ss@h/db?sslmode=require'
)
eq('no credentials', u.normalize('redis://localhost:6379'), 'redis://localhost:6379')
eq('sqlite path', u.normalize('sqlite:/tmp/a.db'), 'sqlite:/tmp/a.db')
eq(
    'plain password',
    u.normalize('postgresql://user:secret@localhost/db'),
    'postgresql://user:secret@localhost/db'
)
T('encode unreserved untouched', u.encode('aZ09-._~') == 'aZ09-._~')
T('is_encoded', u.is_encoded('p%40ss') and not u.is_encoded('p@ss') and not u.is_encoded('100%'))
DONE()
