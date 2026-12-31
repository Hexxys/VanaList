-- Pure task operations. IDs stay stable across sorting, editing and deletion.
local schedule = require('schedule')
local items = require('itemlookup')
local listeners = require('listeners')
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
function tasks.put(cfg, id, title, seconds, chat, sound, now, recurring, alarm)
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
    local task = id and tasks.find(cfg, id)
    local interval = seconds or (task and task.duration)
    if opts.channel and interval and interval>0 then return nil,'Remove the timer before listening.' end
    local hasTrigger = opts.channel or calendar or opts.job or opts.zone or (interval and interval > 0)
    -- Slash commands omit the editor choice. Never apply a default to an edit
    -- or require a reminder just to add an ordinary task.
    if alarm == nil and not id then alarm = cfg.alarm end
    if opts.alarm and not hasTrigger then
        return nil, 'Alarm needs a timer, Vana time, job or zone.'
    end
    alarm = opts.alarm or (hasTrigger and not opts.sound and alarm) or nil
    recurring = opts.recurring or recurring or nil
    if opts.continuous then
        if recurring or opts.alarm then return nil,'Continuous uses one chime per match. Remove @repeat and @alarm.' end
        alarm, sound = nil, true
    end
    if recurring and not opts.channel then
        if opts.daily then return nil, 'Choose @repeat or @daily.' end
        if calendar and (not opts.startVT or opts.endVT) then
            return nil, 'Windows already repeat. Remove @repeat.'
        end
        if not calendar and (not interval or interval <= 0) then
            return nil, 'Repeat needs a duration or Vana time.'
        end
    end
    if id then
        if not task then return nil, 'This task no longer exists.' end
    else
        task = { id = cfg.next_id, done = false, due = 0, notified = false }
        cfg.next_id = cfg.next_id + 1
        table.insert(cfg.tasks, task)
    end
    if (task.channel or opts.channel) and (listeners.format(task) ~= listeners.format(opts)
        or task.recurring ~= recurring or task.alarm ~= alarm) then
        task.ringing,task.matched,task.remindersPaused = nil,nil,nil
    end
    if task.ringing and not alarm then tasks.acknowledge(cfg, task, now) end
    if seconds ~= nil then task.ringing = nil end
    task.alarm = alarm
    if task.tracker ~= opts.tracker then task.paused = nil end
    if task.daily and not opts.daily then task.tomorrow, task.parked = nil, nil end
    if task.zone ~= opts.zone or task.job ~= opts.job or task.only ~= opts.only then
        task.triggered, task.wasMatching, task.ringing = nil, nil, nil
    end
    if task.recurring ~= recurring then task.remindersPaused = nil end
    if task.recurring ~= recurring or task.startVT ~= opts.startVT or task.endVT ~= opts.endVT or task.moon ~= opts.moon
        or task.weekday ~= opts.weekday then
        task.at, task.alertEnd, task.nextVT, task.ringing = nil, nil, nil, nil
    end
    if calendar then
        seconds = 0
        if opts.startVT and not opts.endVT and not task.at then
            task.at = schedule.window(opts, schedule.context(now).raw)
        end
    end
    for _, key in ipairs({'channel','expression','partial','sensitive','continuous','cooldown','job','zone','daily','only','category','progress','goal','moon','weekday','startVT','endVT','suffix','tracker','subject','credit','countMode','autoFinish'}) do
        task[key] = opts[key]
    end
    if recurring and not opts.channel and not calendar and not task.recurring and not seconds and task.due <= now then
        seconds = task.duration
    end
    task.recurring = recurring
    task.title, task.chat, task.sound = title, opts.chat or chat, not alarm and (opts.sound or sound)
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
    copy.ringing, copy.matched = nil,nil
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
    task.remindersPaused, task.nextVT, task.ringing = nil, nil, nil
    task.done, task.notified = false, false
    task.parked, task.tomorrow, task.triggered, task.wasMatching = nil, nil, nil, nil
    task.at, task.alertEnd = nil, nil
    if task.goal then task.progress = 0 end
    task.due = task.duration and now + task.duration or 0
    tasks.keep(task)
end

-- One-shot countdowns can be restarted after the alert has been handled.
-- Preserve the task, including counter progress and any context already met.
function tasks.canRestart(t, now)
    return not t.done and not t.recurring and not t.ringing and t.notified
        and t.duration and t.duration > 0 and t.due > 0 and t.due <= now
end

function tasks.restart(t, now)
    if not tasks.canRestart(t, now) then return false end
    t.due, t.notified = math.floor(now) + t.duration, false
    return true
end

-- Preserve the original cadence even after several missed intervals.
local function nextDue(t, now)
    return t.due + (math.floor((now - t.due) / t.duration) + 1) * t.duration
end

local function skipMissed(t, now)
    if not t.recurring or t.channel then return end
    if t.startVT then
        local raw = schedule.context(math.floor(now)).raw
        t.nextVT = schedule.window(t, raw + 1)
    elseif t.due <= now then
        t.due = nextDue(t, now)
    end
end

-- Both the task row and History > All tasks acknowledge the same occurrence.
function tasks.acknowledge(cfg, t, now)
    if t.channel and t.matched then
        t.matched,t.ringing = nil,nil
        if not t.recurring then tasks.setDone(cfg,t,true,now) end
        return
    end
    if not t.ringing then return end
    t.ringing = nil
    if not t.recurring then return end
    now = math.floor(now)
    if cfg.wait_for_ack ~= false and t.duration then
        t.due = now + t.duration
    else
        -- Absolute game times always stay aligned. Also handle an overdue
        -- interval if the preference changed while this alarm was sounding.
        skipMissed(t, now)
    end
end

function tasks.toggleReminders(t, now)
    if (not t.recurring and not t.channel) or t.done then return end
    t.matched = nil
    if t.remindersPaused then skipMissed(t, now) end
    t.remindersPaused = not t.remindersPaused
    t.ringing = nil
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
        skipMissed(item, now)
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
    task.matched = nil
    if done then
        task.ringing = nil
        record(cfg, task, now, 'Completed')
        if task.daily then
            local d = os.date('*t', math.floor(now))
            task.tomorrow = os.time({year=d.year, month=d.month, day=d.day+1, hour=0})
        end
    else
        skipMissed(task, now)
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

-- Remove parked daily tasks too. Completed rows already have a history entry.
function tasks.clearAll(cfg, now)
    for i = #cfg.tasks, 1, -1 do
        local task = table.remove(cfg.tasks)
        if not task.done then record(cfg, task, now, 'Deleted') end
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
    local chimes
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
        -- Hold the fired deadline while ringing, including across a reload.
        -- Muted or missed occurrences still advance without requiring a click.
        local wait = cfg.wait_for_ack ~= false and t.alarm and t.recurring
        local held = wait and t.ringing
        if not t.done and not held and (t.moon or t.weekday or t.startVT) then
            local start, finish
            if t.startVT and not t.endVT then
                if not t.at then t.at, changed = schedule.window(t,ctx.raw), true end
                -- Keep t.at as the first activation for automatic counter eligibility.
                start = t.nextVT or t.at
                if t.recurring and start <= ctx.raw then
                    local onTime = ui.ticking or schedule.window(t, ctx.raw) == ctx.raw
                    if onTime and not hidden[t.id] and not t.remindersPaused then
                        alert = 'Due'
                    end
                    if not (wait and alert) then
                        start = schedule.window(t, ctx.raw + 1)
                        t.nextVT, changed = start, true
                    end
                end
            else
                start, finish = schedule.window(t,ctx.raw)
            end
            local active = ctx.raw >= start
            windows[t.id] = {active = active, left = (active and finish or start) - ctx.raw, point = not finish}
            if not t.recurring and active and not hidden[t.id] and t.alertEnd ~= (finish or start) then
                t.alertEnd, changed, alert = finish or start, true, finish and 'Active' or 'Due'
            end
        end
        -- Advance muted and hidden reminders too. Reconstruct the next
        -- interval from the saved deadline on load without writing every second.
        if not t.done and not held and t.recurring and t.duration and t.due <= now then
            if not hidden[t.id] and not t.remindersPaused and (ui.ticking or (now - t.due) % t.duration == 0) then
                alert = 'Due'
            end
            if not (wait and alert) then t.due = nextDue(t, now) end
        end
        if not t.done and not hidden[t.id] then
            if not t.recurring and not t.notified and t.due > 0 and t.due <= now then
                t.notified, changed, alert = true, true, 'Due'
            end
            if t.alarm and not t.remindersPaused and (alert or t.ringing) then
                -- Persist only the acknowledgement state. Keep chime times in the
                -- character UI so a long-running alarm never saves on each beep.
                local last = t.ringing and ui.chimes and ui.chimes[t.id]
                if not t.ringing then t.ringing, changed = true, true end
                if not last or now < last or now - last >= (cfg.alarm_interval or 10) then
                    notify(t, alert) -- nil event repeats audio only
                    last = now
                end
                chimes = chimes or {}
                chimes[t.id] = last
            elseif alert then
                notify(t, alert)
            end
        end
    end
    if ui.hidden then
        for id in pairs(hidden) do if not ui.hidden[id] then ui.rows = nil; break end end
        for id in pairs(ui.hidden) do if not hidden[id] then ui.rows = nil; break end end
    end
    ui.chimes = chimes
    ui.hidden, ui.windows, ui.ticking = hidden, windows, true
    return changed
end

function tasks.expire(cfg, now, notify)
    return tasks.tick(cfg, now, nil, notify, {})
end

return tasks
