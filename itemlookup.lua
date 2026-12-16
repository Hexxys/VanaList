-- Client resources are shared across characters. Keep plain strings, never SDK pointers.
local items = {}
local rows, names, cursor, started = {}, {}, 1, false
local searches = {}
local limit = 65534

local function normalize(s)
    return s:lower():gsub('_',' '):match('^%s*(.-)%s*$')
end

local function describe(resource)
    if not resource then return end
    local name = resource.Name and resource.Name[1]
    if not name or not name:find('%w') or name:lower() == 'unknown' then return end
    local log = resource.LogNameSingular and resource.LogNameSingular[1]
    return name, log and log:lower() or ''
end

local function byId(manager, id)
    if id < 1 or id > limit then return end
    local resource = manager:GetItemById(id)
    if resource and resource.Id == id then return describe(resource) end
end

-- Only start on demand. Bound the number of SDK calls per frame, even for empty slots.
function items.step()
    if not started or cursor > limit then return end
    local manager = AshitaCore:GetResourceManager()
    if not manager then return end
    local last = math.min(cursor + 511, limit)
    for id = cursor, last do
        local name, log = byId(manager, id)
        if name then
            local key = name:lower()
            rows[#rows+1] = {id=tostring(id), name=name, key=key, log=log}
            names[key] = true
            if log ~= '' then names[log] = true end
        end
    end
    cursor = last + 1
end

function items.validate(opts)
    local kind = opts.tracker
    if not opts.subject or (kind ~= 'craft' and kind ~= 'obtain' and kind ~= 'wsp') then return end
    local manager = AshitaCore and AshitaCore:GetResourceManager()
    if not manager then return 'Item data unavailable. Try again.' end
    opts.subject = opts.subject:match('^%s*(.-)%s*$')
    local key = normalize(opts.subject)
    if key:match('^%d+$') then
        local id = tonumber(key)
        if not byId(manager,id) then return 'Unknown item ID. Check the number.' end
        opts.subject = tostring(id)
        return
    end
    if names[key] then return end
    -- Native lookup handles shorthand and commands before the search index is ready.
    if cursor <= limit then
        local name, log = describe(manager:GetItemByName(opts.subject, 0))
        if name and (key == name:lower() or key == log) then return end
        started = true
        return 'No match yet. Retry or use an ID.'
    end
    return 'Unknown item. Use an exact name or ID.'
end

local function rank(row, key)
    if row.id == key or row.key == key or row.log == key then return 1 end
    local a, b = row.key:find(key,1,true), row.log:find(key,1,true)
    if a == 1 or b == 1 or row.id:find(key,1,true) == 1 then return 2 end
    if a or b then return 3 end
end

-- Reuse the last search, checking only newly indexed items between keystrokes.
function items.search(text, field)
    field = field or 'default'
    local key = normalize(text)
    local cache = searches[field]
    if not cache or cache.query ~= key then
        cache = {query=key, results={}, checked=0}
        searches[field] = cache
    end
    local results = cache.results
    if key == '' then return results, false end
    started = true
    for i = cache.checked + 1, #rows do
        local row = rows[i]
        local priority = rank(row,key)
        if priority and (#results < 12 or priority < results[12].priority) then
            local pos = #results + 1
            while pos > 1 and results[pos-1].priority > priority do pos = pos - 1 end
            table.insert(results,pos,{id=row.id, name=row.name, priority=priority})
            results[13] = nil
        end
    end
    cache.checked = #rows
    return results, cursor <= limit
end

return items
