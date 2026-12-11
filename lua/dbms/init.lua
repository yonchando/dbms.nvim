local config = require('dbms.config')

local M = {}

---@param opts? DbmsConfig
function M.setup(opts)
    local o = config.setup(opts)
    if o.treesitter.enabled then
        require('dbms.treesitter').setup()
    end
    if o.dadbod.enabled then
        require('dbms.dadbod').setup()
    end
    if o.completion.dbml.enabled then
        require('dbms.completion').setup()
    end
end

return M
