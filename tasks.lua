-- Pure task operations. IDs stay stable across sorting, editing and deletion.
local schedule = require('schedule')
local items = require('itemlookup')
local tasks = {}
local units = { d = 86400, h = 3600, m = 60, s = 1 }
local maxSeconds = 365 * 86400

function tasks.duration(text)
    local rest = text:lower():match('^%s*(.-)%s*$')
    local total = 0
    while rest ~= '' do
        local n, unit, tail = rest:match('^(%d+)%s*([dhms])%s*(.*)$')
        if not n then return nil end
        total = total + tonumber(n) * units[unit]
        if total > maxSeconds then return nil end
        rest = tail
    end
    if total > 0 then return total end
end

function tasks.remaining(seconds)
    if seconds <= 0 then return 'Due' end
    local hours = math.floor(seconds / 3600)
    return string.format('%02d:%02d:%02d', hours, math.floor(seconds / 60) % 60, seconds % 60)
end

function tasks.find(cfg, id)
    for i, task in ipairs(cfg.tasks) do
        if task.id == id then return task, i end
    end
end

-- Resolve all suffixes before mutating an existing task.
function tasks.put(cfg, id, title, seconds, chat, sound, now)
    title = title:gsub('[%c]', ' '):match('^%s*(.-)%s*$')
    if #title > 500 then return nil, 'Use up to 500 bytes including shortcuts.' end
    local opts, duration
    title, opts, duration = schedule.parse(title)
    if not title then return nil, opts end
    local itemError = items.validate(opts)
    if itemError then return nil, itemError end
    if duration then
        if seconds ~= nil then return nil, 'Use just one timer per task.' end
        seconds = tasks.duration(duration)
        if not seconds then return nil, 'Use 1s to 365d, e.g. @6m30s.' end
    end
    local calendar = opts.moon or opts.weekday or opts.startVT
    if calendar and seconds and seconds > 0 then return nil, 'Use a duration or a Vana time.' end
    if title == '' then return nil, 'Enter a task name.' end
    if #title > 240 then return nil, 'Task names can use up to 240 bytes.' end
    if seconds and (seconds < 0 or seconds > maxSeconds or seconds % 1 ~= 0) then
        return nil, 'Timers must be between 1 second and 365 days.'
    end
    local task
    if id then
        task = tasks.find(cfg, id)
        if not task then return nil, 'This task no longer exists.' end
    else
        task = { id = cfg.next_id, done = false, due = 0, notified = false }
        cfg.next_id = cfg.next_id + 1
        table.insert(cfg.tasks, task)
    end
    if task.tracker ~= opts.tracker then task.paused = nil end
    if task.daily and not opts.daily then task.tomorrow, task.parked = nil, nil end
    if task.zone ~= opts.zone or task.job ~= opts.job or task.only ~= opts.only then
        task.triggered, task.wasMatching = nil, nil
    end
    if task.startVT ~= opts.startVT or task.endVT ~= opts.endVT or task.moon ~= opts.moon
        or task.weekday ~= opts.weekday then
        task.at, task.alertEnd = nil, nil
    end
    if calendar then
        seconds = 0
        if opts.startVT and not opts.endVT and not task.at then
            task.at = schedule.window(opts, schedule.context(now).raw)
        end
    end
    for _, key in ipairs({'job','zone','daily','only','category','progress','goal','moon','weekday','startVT','endVT','suffix','tracker','subject','credit','countMode','autoFinish'}) do
        task[key] = opts[key]
    end
    task.title, task.chat, task.sound = title, chat, sound
    if seconds then
        task.duration = seconds > 0 and seconds or nil
        task.due = seconds > 0 and now + seconds or 0
        task.notified = false
    end
    return task
end

-- History entries are shallow copies of flat task records, never live references.
local function snapshot(t)
    local copy = {}
    for k,v in pairs(t) do copy[k] = v end
    return copy
end

function tasks.trim(cfg)
    local history = cfg.history
    while history and #history > (cfg.retention or 100) do table.remove(history) end
end

local function record(cfg, task, now, kind)
    if not cfg.history then return end
    cfg.eventId = (cfg.eventId or 0) + 1
    task.eventId = cfg.eventId
    local entry = snapshot(task)
    entry.stamp, entry.kind = math.floor(now), kind
    table.insert(cfg.history, 1, entry)
    tasks.trim(cfg)
end

local function resetCycle(task, now)
    task.eventId, task.paused = nil, nil
    task.done, task.notified = false, false
    task.parked, task.tomorrow, task.triggered, task.wasMatching = nil, nil, nil, nil
    task.at, task.alertEnd = nil, nil
    if task.goal then task.progress = 0 end
    task.due = task.duration and now + task.duration or 0
    tasks.keep(task)
end

function tasks.recover(cfg, entry, repeatTask, now)
    local item = tasks.find(cfg, entry.id)
    -- Older daily entries belong to a previous occurrence of the same task.
    local separate = repeatTask or (item and item.eventId ~= entry.eventId)
    if separate or not item then
        item = snapshot(entry)
        item.kind, item.stamp = nil, nil
        if separate then item.id, cfg.next_id = cfg.next_id, cfg.next_id + 1 end
        table.insert(cfg.tasks, item)
    end
    if repeatTask then
        resetCycle(item, now)
    else
        item.done, item.parked, item.tomorrow, item.eventId = false, nil, nil, nil
        tasks.keep(item)
        for i, v in ipairs(cfg.history) do
            if v == entry then table.remove(cfg.history, i); break end
        end
    end
    return item
end

-- Only newly completed tasks get deadlines. A missing deadline also marks a kept task.
function tasks.keep(task)
    task.clear_at, task.clear_span = nil, nil
end

function tasks.setDone(cfg, task, done, now)
    if task.done == done then return end
    if done then
        record(cfg, task, now, 'Completed')
        if task.daily then
            local d = os.date('*t', math.floor(now))
            task.tomorrow = os.time({year=d.year, month=d.month, day=d.day+1, hour=0})
        end
    else
        task.parked, task.tomorrow = nil, nil
        for i, entry in ipairs(cfg.history or {}) do
            if entry.eventId == task.eventId and entry.kind == 'Completed' then table.remove(cfg.history, i); break end
        end
    end
    if not done then task.eventId = nil end
    task.done = done
    if done and cfg.auto_clear then
        task.clear_at, task.clear_span = now + cfg.clear_delay, cfg.clear_delay
    else
        tasks.keep(task)
    end
end

function tasks.advance(cfg, t, amount, now)
    if t.done or not t.goal or t.progress >= t.goal or amount <= 0 then return false end
    t.progress = math.min(t.goal, t.progress + amount)
    if t.autoFinish and t.progress == t.goal then tasks.setDone(cfg, t, true, now) end
    return true
end

-- Keep the row in its original position until its countdown ends or is cancelled.
function tasks.grouped(t)
    return t.done and not t.clear_at
end

-- Clearing a daily row hides it until the next local midnight.
local function clearRow(cfg, i)
    local task = cfg.tasks[i]
    if task.tomorrow then
        task.parked = true
        tasks.keep(task)
    else
        table.remove(cfg.tasks, i)
    end
end

-- Return the earliest remaining deadline so idle frames can skip scanning the list.
function tasks.clearExpired(cfg, now, menu, edit, drag)
    local changed, deadline = false, math.huge
    for i = #cfg.tasks, 1, -1 do
        local task = cfg.tasks[i]
        if task.done and task.clear_at then
            if task.clear_at <= now and task.id ~= menu and task.id ~= edit and task.id ~= drag then
                clearRow(cfg, i)
                changed = true
            else
                deadline = math.min(deadline, task.clear_at)
            end
        end
    end
    return changed, deadline
end

function tasks.remove(cfg, id)
    local _, index = tasks.find(cfg, id)
    if index then
        local task = table.remove(cfg.tasks, index)
        if not task.done then record(cfg, task, os.time(), 'Deleted') end
        return task
    end
end

function tasks.clearDone(cfg)
    local count = 0
    for i = #cfg.tasks, 1, -1 do
        if cfg.tasks[i].done and not cfg.tasks[i].parked then
            clearRow(cfg, i)
            count = count + 1
        end
    end
    return count
end

-- Grouping is a view only. Disabling it restores the manual order.
function tasks.view(cfg, hidden)
    local rows, completed = {}, {}
    local active = 0
    for _, task in ipairs(cfg.tasks) do
        if not (hidden and hidden[task.id]) then
            if not task.done then active = active + 1 end
            local group = cfg.group_done and tasks.grouped(task) and completed or rows
            table.insert(group, task)
        end
    end
    local boundary = #rows
    for _, task in ipairs(completed) do table.insert(rows, task) end
    return rows, active, boundary
end

function tasks.move(cfg, id, targetId)
    local task, from = tasks.find(cfg, id)
    local target, to = tasks.find(cfg, targetId)
    if not task or not target or from == to then return false end
    if cfg.group_done and tasks.grouped(task) ~= tasks.grouped(target) then return false end
    table.remove(cfg.tasks, from)
    table.insert(cfg.tasks, to, task)
    return true
end

function tasks.tick(cfg, now, ctx, notify, ui)
    local changed = false
    local hidden, windows = {}, {}
    -- Plain lists need neither the clock nor party and zone resource lookups.
    for _, t in ipairs(cfg.tasks) do
        if t.tomorrow and now >= t.tomorrow then
            resetCycle(t, now)
            changed = true
        end
        if not ctx and not t.done and (t.job or t.zone or t.moon or t.weekday or t.startVT) then
            ctx = schedule.context(now)
        end
        local alert
        if t.parked then hidden[t.id] = true end
        if not t.done and (t.zone or t.job) and not t.triggered then
            local match = schedule.matches(t, ctx)
            if not match then
                hidden[t.id] = true
            elseif not t.only then
                t.triggered, changed = true, true
            end
            if match and not t.wasMatching and not (t.startVT or t.weekday or t.moon or t.due > 0) then alert = 'Available' end
            if t.only and t.wasMatching ~= match then t.wasMatching, changed = match, true end
        end
        if not t.done and (t.moon or t.weekday or t.startVT) then
            local start, finish
            if t.startVT and not t.endVT then
                if not t.at then t.at, changed = schedule.window(t,ctx.raw), true end
                start = t.at
            else
                start, finish = schedule.window(t,ctx.raw)
            end
            local active = ctx.raw >= start
            windows[t.id] = {active = active, left = (active and finish or start) - ctx.raw, point = not finish}
            if active and not hidden[t.id] and t.alertEnd ~= (finish or start) then
                t.alertEnd, changed, alert = finish or start, true, finish and 'Active' or 'Due'
            end
        end
        if not t.done and not hidden[t.id] then
            if not t.notified and t.due > 0 and t.due <= now then
                t.notified, changed, alert = true, true, 'Due'
            end
            if alert then notify(t, alert) end
        end
    end
    if ui.hidden then
        for id in pairs(hidden) do if not ui.hidden[id] then ui.rows = nil; break end end
        for id in pairs(ui.hidden) do if not hidden[id] then ui.rows = nil; break end end
    end
    ui.hidden, ui.windows = hidden, windows
    return changed
end

function tasks.expire(cfg, now, notify)
    return tasks.tick(cfg, now, nil, notify, {})
end

return tasks
