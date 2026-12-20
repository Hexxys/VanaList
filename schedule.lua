-- Calendar boundaries follow Hexxys' VanaClock. All durations are Earth seconds.
local rules = require('rules')
local listeners = require('listeners')
local S = {}
local day = 3456
-- Reuse the explicit VT parser so aliases share its boundary and overlap rules.
S.periods = {
    ['@midnight'] = '00:00',
    ['@dusktodawn'] = '17:00-07:00',
    ['@night'] = '18:00-06:00',
}
local days = { 'firesday','earthsday','watersday','windsday','iceday','lightningsday','lightsday','darksday' }
local jobs = { 'WAR','MNK','WHM','BLM','RDM','THF','PLD','DRK','BST','BRD','RNG','SAM','NIN','DRG','SMN','BLU','COR','PUP','DNC','SCH','GEO','RUN' }
local weekdays, jobIds = {}, {}
for i, name in ipairs(days) do weekdays[name] = i-1 end
for i, name in ipairs(jobs) do jobIds[name] = i end
local ok, clock = pcall(require, 'ffxi.time')

function S.context(now)
    local raw = ok and type(clock) == 'table' and clock.get_game_time_raw and clock.get_game_time_raw()
    local ctx = {raw = raw and raw > 0 and raw or now - 1009810800}
    if AshitaCore then
        local mem = AshitaCore:GetMemoryManager()
        local party, player = mem:GetParty(), mem:GetPlayer()
        if party and player and player:GetLoginStatus() == 2 then
            local zone = party:GetMemberZone(0)
            ctx.job = jobs[player:GetMainJob()]
            if zone and zone > 0 then
                ctx.zone = (AshitaCore:GetResourceManager():GetString('zones.names', zone) or ''):lower()
                ctx.zoneId = zone
            end
        end
    end
    return ctx
end

local function vt(s)
    local h, m = s:match('^(%d%d?):(%d%d)$')
    if h and tonumber(h) < 24 and tonumber(m) < 60 then
        return tonumber(h)*144 + math.ceil(tonumber(m)*12/5)
    end
end

-- Consume recognized suffixes only. A standalone final -- escapes a literal title.
function S.parse(title)
    if title:match('%s%-%-$') then return title:sub(1,-4), {} end
    local name,channel,expression = listeners.extract(title)
    if not name then return nil,channel end
    title = name
    local opts, seen, duration = {channel=channel,expression=expression}, {}
    local suffix = ''
    while title ~= '' do
        local token = title:match('%S+$')
        local lower = token:lower()
        local arg = lower:sub(2)
        local key, value, extra = rules.token(token)
        local rule = key ~= nil
        if rule then
            if not value then return nil, extra end
            if key == 'tracker' then opts.subject = extra end
        elseif lower:match('^@%d[%ddhms]*$') then
            key, duration = 'duration', arg
        elseif lower:match('^@job:') then
            key, value = 'job', arg:sub(5):upper()
            if not jobIds[value] then return nil, 'Use a main job like @job:RNG.' end
        elseif lower:match('^@zone:') then
            key, value = 'zone', arg:sub(6):gsub('_',' ')
            if value == '' then return nil, 'Use @zone:Jeuno or a zone ID.' end
        elseif channel and (lower == '@partial' or lower == '@case' or lower == '@continuous') then
            key, value, rule = lower == '@case' and 'sensitive' or arg, true, true
        elseif channel and lower:match('^@cooldown:') then
            key, value, rule = 'cooldown', tonumber(lower:match('^@cooldown:(%d+)$') or ''), true
            if not value or value>3600 then return nil,'Use @cooldown:0 to @cooldown:3600.' end
        elseif lower == '@repeat' then
            key, value = 'recurring', true
        elseif lower == '@chat' or lower == '@sound' or lower == '@alarm' then
            key, value = arg, true
        elseif lower == '@only' or lower == '@daily' then
            key, value = arg, true
        elseif lower == '@fullmoon' or lower == '@newmoon' then
            key, value = 'moon', arg
        elseif lower:sub(1,1) == '@' and weekdays[arg] then
            key, value = 'weekday', weekdays[arg]
        elseif S.periods[lower] or lower:match('^@%d.*vt$') then
            key = 'startVT'
            local time = S.periods[lower] or arg:sub(1,-3)
            local first, last = time:match('^(.+)%-(.+)$')
            value = vt(first or time)
            opts.endVT = last and vt(last)
            if not value or (last and (not opts.endVT or value == opts.endVT)) then
                return nil, 'Use @18:00VT or @18:00-06:00VT.'
            end
        elseif token:match('^#[%w_%-]+$') then
            key, value = 'category', token:sub(2)
        elseif token:match('^%d+/%d+$') then
            local n, goal = token:match('^(%d+)/(%d+)$')
            key, value, opts.goal = 'progress', tonumber(n), tonumber(goal)
            if value > opts.goal or opts.goal < 1 or opts.goal > 999999 then return nil, 'Use progress like 0/12.' end
        else break end
        if seen[key] then return nil, 'Use each shortcut once.' end
        if not rule and key ~= 'chat' and key ~= 'sound' and key ~= 'alarm' and key ~= 'recurring' and key ~= 'duration' and key ~= 'progress' then suffix = ' ' .. token .. suffix end
        seen[key], opts[key] = true, value
        title = title:sub(1, -#token-1):gsub('%s+$','')
    end
    if opts.alarm and opts.sound then return nil, 'Choose @sound or @alarm.' end
    if opts.only and not (opts.job or opts.zone) then return nil, 'Use @only with @job or @zone.' end
    local errorText = rules.validate(opts)
    if errorText then return nil, errorText end
    if channel then
        local match,err = listeners.compile(expression,opts.sensitive,opts.partial)
        if not match then return nil,err end
        if opts.daily or opts.job or opts.zone or opts.goal or opts.startVT or opts.weekday or opts.moon or duration then
            return nil,'Use a separate task for timers, contexts and counters.'
        end
    end
    opts.suffix = suffix
    return title, opts, duration
end

function S.describe(t)
    return t.title .. (t.suffix or '') .. listeners.format(t) .. (t.recurring and ' @repeat' or '')
        .. (t.alarm and ' @alarm' or '') .. rules.format(t) .. (t.goal and (' %d/%d'):format(t.progress,t.goal) or '')
end

function S.matches(t, ctx)
    if t.job and ctx.job ~= t.job then return false end
    if not t.zone then return true end
    if tonumber(t.zone) then return ctx.zoneId == tonumber(t.zone) end
    return ctx.zone ~= nil and ctx.zone:find(t.zone,1,true) ~= nil
end

local function eligible(t, d)
    if t.weekday and d % 8 ~= t.weekday then return false end
    if not t.moon then return true end
    local phase = (d + 38) % 84 + 1
    if t.moon == 'fullmoon' then return phase >= 81 or phase <= 3 end
    return phase >= 39 and phase <= 45
end

-- Intersect each day's calendar conditions with one or two time slices.
-- Merge adjacent slices across midnight. The combined cycle is 168 days.
function S.window(t, raw)
    local today = math.floor(raw/day)
    local first, last
    local function include(a,b)
        if b <= a or b <= raw then return end
        if last and a > last then return true end
        first, last = first or a, b
    end
    for d = today, today + 176 do
        if eligible(t,d) then
            local base = d*day
            if not t.startVT then
                if include(base, base+day) then break end
            elseif not t.endVT then
                local at = base + t.startVT
                if at >= raw then return at end
            elseif t.startVT < t.endVT then
                if include(base+t.startVT, base+t.endVT) then break end
            else
                if include(base,base+t.endVT) or include(base+t.startVT,base+day) then break end
            end
        elseif last then break end
        if last and last < (d+1)*day then break end
    end
    return first, last
end
return S
