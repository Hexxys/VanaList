-- Read-only Ashita observations. Byte offsets below are zero-based.
local bit = require('bit')
local W = require('wsp')
local O = {}
local function u16(s, offset)
    local a,b = s:byte(offset+1, offset+2)
    return a + b*256
end
local function u32(s, offset)
    return u16(s, offset) + u16(s, offset+2)*65536
end

-- Credit tiers are cumulative. Match IDs even when two players have similar names.
local function credit(mem, actor, index)
    local party, entities = mem:GetParty(), mem:GetEntity()
    if not party or not entities or actor == 0 then return end
    for i=0,17 do
        if party:GetMemberIsActive(i) == 1 then
            local member = party:GetMemberServerId(i)
            local rank = i < 6 and 3 or 4
            if member == actor then return i == 0 and 1 or rank end
            local owner = party:GetMemberTargetIndex(i)
            if owner > 0 and member > 0 and index > 0 and entities:GetServerId(owner) == member
                and entities:GetPetTargetIndex(owner) == index and entities:GetServerId(index) == actor then
                return i == 0 and 2 or rank
            end
        end
    end
end

local function item(kind, id, quantity)
    if id <= 0 or id >= 65535 or quantity <= 0 then return end
    local resource = AshitaCore:GetResourceManager():GetItemById(id)
    local name = resource and resource.Name and resource.Name[1]
    local long = resource and resource.LogNameSingular and resource.LogNameSingular[1]
    return {kind=kind, itemId=id, quantity=quantity, name=name and name:lower(), longName=long and long:lower()}
end

local quality = {[0]='success', [1]='failure', [2]='hq', [3]='hq', [4]='hq'}
function O.decode(id, data, mem)
    if type(data) ~= 'string' then return end
    if id == 0x028 then
        local points, weapon, ws = W.decode(data,mem)
        if not points then return end
        local result = weapon and item('wsp',weapon,points) or {kind='wsp', quantity=points}
        result.signature = 'ws' .. ws .. data:sub(3,4)
        return result
    elseif id == 0x029 and #data >= 26 and bit.band(u16(data,24),0x7fff) == 6 then
        local victim, index = u32(data,8), u16(data,22)
        if victim == 0 or index == 0 or index >= 0x900 then return end
        local entities = mem:GetEntity()
        if not entities or entities:GetServerId(index) ~= victim or bit.band(entities:GetSpawnFlags(index),0x10) == 0 then return end
        local rank = credit(mem, u32(data,4), u16(data,20))
        if rank then
            return {kind='kill', rank=rank, name=(entities:GetName(index) or ''):lower(), victim=victim}
        end
    elseif id == 0x030 and #data >= 13 then
        -- One local animation per resolved attempt, including breaks.
        local party, result = mem:GetParty(), quality[data:byte(13)]
        local index = u16(data,8)
        if result and party and index > 0 and index == party:GetMemberTargetIndex(0) then
            return {kind='synth', result=result}
        end
    elseif id == 0x06F and #data >= 10 and data:byte(5) == 0 then
        -- Output only. Never increment attempt counters from this second signal.
        return item('craft', u16(data,8), data:byte(7))
    end
end

-- Compare total quantities across all loaded bags so sorting and moves cancel.
-- Slot zero holds gil. A changed set of available bags invalidates the baseline.
local function totals(inv)
    local amounts, sizes = {}, {}
    for bag=0,16 do
        local size = math.min(80, inv:GetContainerCountMax(bag) or 0)
        sizes[#sizes+1] = size
        for slot=1,size do
            local row = inv:GetContainerItem(bag,slot)
            if row and row.Id > 0 and row.Id < 65535 and row.Count > 0 then
                amounts[row.Id] = (amounts[row.Id] or 0) + row.Count
            end
        end
    end
    return amounts, table.concat(sizes, ',')
end

function O.inventory(state, inv, emit)
    if not inv then state.stock = nil; return end
    local current, layout = totals(inv)
    if state.stock and state.layout == layout then
        for id, count in pairs(current) do
            local gain = count - (state.stock[id] or 0)
            if gain > 0 then emit(item('obtain',id,gain)) end
        end
    end
    state.stock, state.layout = current, layout
end
return O
