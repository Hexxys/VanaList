-- VanaList API v1. Identical transport in both addons, no shared install required.
-- A request or reply has a correlation ID, a verb and a body separated by LF.
-- Ashita broadcasts to all loaded plugins. IDs correlate messages, not identities.
local M = {request='vanalist.v1.request', reply='vanalist.v1.reply'}
local serial = 0
local prefix = tostring(os.time())..'.'..tostring(math.floor(os.clock()*1000))..'.'

function M.id()
    serial = serial+1
    return prefix..serial
end

function M.send(name,id,verb,body)
    local raw = id..'\n'..verb..'\n'..body
    if #raw>8192 then return false end
    return pcall(function()
        AshitaCore:GetPluginManager():RaiseEvent(name,raw:totable())
    end)
end

local function decode(e)
    local data = e.data
    if type(data)=='table' then
        local parts = {}
        for i=1,e.size,128 do
            parts[#parts+1] = string.char(unpack(data,i,math.min(i+127,e.size)))
        end
        data = table.concat(parts)
    elseif type(data)~='string' and e.data_raw and e.data_raw~=0 then
        local ffi = require('ffi')
        data = ffi.string(ffi.cast('const char*',e.data_raw),e.size)
    end
    if type(data)~='string' or #data~=e.size or data:find('[%z\1-\9\11-\31\127]') then return end
    local id,verb,body = data:match('^([%w_.%-]+)\n([a-z]+)\n(.*)$')
    if id and #id<=64 then return id,verb,body end
end

function M.read(e,name)
    if e.name~=name or type(e.size)~='number' or e.size<4 or e.size>8192 then return end
    local ok,id,verb,body = pcall(decode,e)
    if ok then return id,verb,body end
end

return M
