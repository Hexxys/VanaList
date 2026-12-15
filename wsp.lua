-- Estimate WSP from the local player's resolved WS, never from hidden item data.
-- The client cannot confirm XP eligibility. Each activation scores at most once.
local W = {}
local landed = {[185]=true,[186]=true,[187]=true,[197]=true,[225]=true,[226]=true}
local function score(message)
    -- Both damage and absorption messages use the same property ordering.
    if message >= 385 and message <= 398 then message = message - 97 end
    if message == 288 or message == 289 then return 5 end
    if message >= 290 and message <= 293 then return 3 end
    if message >= 294 and message <= 301 then return 2 end
    return 1
end

function W.equipped(inv, slot)
    if not inv then return end
    local gear = inv:GetEquippedItem(slot)
    local index = gear and gear.Index
    if not index or index <= 0 or index >= 65535 or index % 256 == 0 then return end
    local row = inv:GetContainerItem(math.floor(index/256),index%256)
    if row and row.Id > 0 and row.Id < 65535 then return row.Id end
end

-- Incoming action (0x028). Read only fields needed for a local category-3 result.
function W.decode(data, mem)
    if #data < 24 then return end
    local party = mem:GetParty()
    if not party then return end
    local actor = party:GetMemberServerId(0)
    if not actor or actor == 0 then return end
    local pos, limit = 40, #data*8
    local function take(n)
        if pos+n > limit then pos = limit+1; return 0 end
        local start, offset = math.floor(pos/8)+1, pos%8
        local value = 0
        for i = math.floor((pos+n-1)/8)+1, start, -1 do value = value*256+data:byte(i) end
        pos = pos+n
        return math.floor(value / 2^offset) % 2^n
    end
    if take(32) ~= actor then return end
    local targets = take(6)
    pos = pos+4
    if targets == 0 or take(4) ~= 3 then return end
    local ws = take(16)
    pos = pos+48
    local points = 0
    for i=1,targets do
        local target, results = take(32), take(4)
        for j=1,results do
            pos = pos+44
            local message = take(10)
            pos = pos+31
            local effect = 0
            if take(1) == 1 then
                pos = pos+27
                effect = take(10)
            end
            if take(1) == 1 then pos = pos+34 end
            if pos > limit then return end
            if target ~= actor and target ~= 0 and landed[message] then
                points = math.max(points,score(effect))
            end
        end
        if pos > limit then return end
    end
    if points == 0 then return end
    local slot = ws >= 192 and ws <= 223 and 2 or 0
    return points, W.equipped(mem:GetInventory(),slot), ws
end
return W
