local tasks = require('tasks')
local rules = require('rules')
local schedule = require('schedule')
local observations = require('observations')
local tracking = {}

function tracking.watch(state, cfg)
    local watch = {}
    for _, t in ipairs(cfg.tasks) do
        if t.tracker and t.goal and not t.paused and not t.done and t.progress < t.goal then
            local kind = t.tracker
            if kind == 'success' or kind == 'hq' or kind == 'failure' then kind = 'synth' end
            watch[kind] = true
        end
    end
    if not watch.obtain then state.stock, state.checkAt = nil, nil end
    state.watch = watch
end

local function eligible(t, ctx)
    if (t.job or t.zone) and not t.triggered and not schedule.matches(t,ctx) then return false end
    if t.startVT and not t.endVT then return t.at and ctx.raw >= t.at end
    if t.weekday or t.moon or t.startVT then
        local start = schedule.window(t,ctx.raw)
        return start and start <= ctx.raw
    end
    return true
end

function tracking.apply(cfg, event, now, ui, ctx)
    local changed = false
    for _, t in ipairs(cfg.tasks) do
        if t.tracker and t.goal and not t.paused and not t.done and t.progress < t.goal then
            local amount = rules.amount(t,event)
            if amount > 0 then
                if not ctx and (t.job or t.zone or t.startVT or t.weekday or t.moon) then
                    ctx = schedule.context(math.floor(now))
                end
                if eligible(t,ctx) and tasks.advance(cfg,t,amount,now) then
                    ui.flashes[t.id] = now
                    changed = true
                end
            end
        end
    end
    return changed
end

local sources = {[0x028]='wsp', [0x029]='kill', [0x030]='synth', [0x06F]='craft'}
function tracking.wants(state, id)
    return state.watch[sources[id]] or (state.watch.obtain and id >= 0x01E and id <= 0x020)
end

function tracking.packet(state, e, now)
    local id, watch = e.id, state.watch
    if id == 0x00A or id == 0x00B then
        state.stock, state.checkAt, state.recent = nil, nil, nil
        state.loading = now + 10
        return
    end
    if id == 0x01D and state.loading then
        state.loading = nil
        state.checkAt = now + 0.25
        return
    end
    if not watch or state.loading then return end
    if watch.obtain and (id == 0x01E or id == 0x01F or id == 0x020) then
        state.checkAt = state.checkAt or now + 0.2
        return
    end
    if not watch[sources[id]] then return end
    local event = observations.decode(id,e.data,AshitaCore:GetMemoryManager())
    if not event then return end
    -- Briefly remember victim IDs or synth signals so repeats cannot double count.
    local key = event.victim or event.signature or event.kind
    local recent = state.recent or {}
    state.recent = recent
    if recent[key] and now < recent[key] then return end
    for k, expires in pairs(recent) do if expires <= now then recent[k] = nil end end
    recent[key] = now + 1
    state.queue[#state.queue+1] = event
end

-- Apply all observations on the next display pass and save at most once per batch.
function tracking.flush(state, cfg, ui, now)
    if state.loading and now >= state.loading then state.loading = nil end
    if state.watch.obtain and not state.loading and
        ((state.checkAt and now >= state.checkAt) or (not state.stock and not state.checkAt)) then
        state.checkAt = nil
        observations.inventory(state, AshitaCore:GetMemoryManager():GetInventory(), function(event)
            state.queue[#state.queue+1] = event
        end)
    end
    local changed = false
    if #state.queue > 0 then
        for _,event in ipairs(state.queue) do
            if tracking.apply(cfg,event,now,ui) then changed = true end
        end
        state.queue = {}
    end
    for id, start in pairs(ui.flashes) do if now-start >= 0.6 then ui.flashes[id] = nil end end
    return changed
end

function tracking.new(cfg)
    local state = {queue={}}
    tracking.watch(state,cfg)
    return state
end
return tracking
