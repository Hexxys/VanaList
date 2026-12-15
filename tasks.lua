-- Pure task operations. IDs stay stable across sorting, editing and deletion.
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

-- Only a standalone final token can start a timer. Leave emails and mentions intact.
local function splitTimer(title)
    local start, duration = (' ' .. title):match('()%s@(%d[%ddDhHmMsS]*)$')
    if not start then return title end
    return title:sub(1, math.max(0, start - 2)):gsub('%s+$', ''), duration
end

-- An omitted duration preserves the current deadline. Zero explicitly removes it.
function tasks.put(cfg, id, title, seconds, chat, sound, now)
    title = title:gsub('[%c]', ' '):match('^%s*(.-)%s*$')
    local name, duration = splitTimer(title)
    if duration then
        local _, other = splitTimer(name)
        if seconds ~= nil or other then return nil, 'Use just one timer per task.' end
        seconds = tasks.duration(duration)
        if not seconds then return nil, 'Use 1s to 365d, e.g. @6m30s.' end
        title = name
    end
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
    task.title, task.chat, task.sound = title, chat, sound
    if seconds then
        task.due = seconds > 0 and now + seconds or 0
        task.notified = false
    end
    return task
end

-- Only newly completed tasks get deadlines. A missing deadline also marks a kept task.
function tasks.keep(task)
    task.clear_at, task.clear_span = nil, nil
end

function tasks.setDone(cfg, task, done, now)
    if task.done == done then return end
    task.done = done
    if done and cfg.auto_clear then
        task.clear_at, task.clear_span = now + cfg.clear_delay, cfg.clear_delay
    else
        tasks.keep(task)
    end
end

-- Return the earliest remaining deadline so idle frames can skip scanning the list.
function tasks.clearExpired(cfg, now, menu, edit, drag)
    local changed, deadline = false, math.huge
    for i = #cfg.tasks, 1, -1 do
        local task = cfg.tasks[i]
        if task.done and task.clear_at then
            if task.clear_at <= now and task.id ~= menu and task.id ~= edit and task.id ~= drag then
                table.remove(cfg.tasks, i)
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
    if index then return table.remove(cfg.tasks, index) end
end

function tasks.clearDone(cfg)
    local count = 0
    for i = #cfg.tasks, 1, -1 do
        if cfg.tasks[i].done then
            table.remove(cfg.tasks, i)
            count = count + 1
        end
    end
    return count
end

-- Grouping is a view only. Disabling it restores the manual order.
function tasks.view(cfg)
    local rows, completed = {}, {}
    local active = 0
    for _, task in ipairs(cfg.tasks) do
        if not task.done then active = active + 1 end
        local group = cfg.group_done and task.done and completed or rows
        table.insert(group, task)
    end
    for _, task in ipairs(completed) do table.insert(rows, task) end
    return rows, active
end

function tasks.move(cfg, id, targetId)
    local task, from = tasks.find(cfg, id)
    local target, to = tasks.find(cfg, targetId)
    if not task or not target or from == to then return false end
    if cfg.group_done and task.done ~= target.done then return false end
    table.remove(cfg.tasks, from)
    table.insert(cfg.tasks, to, task)
    return true
end

function tasks.expire(cfg, now, notify)
    local changed = false
    for _, task in ipairs(cfg.tasks) do
        if not task.done and not task.notified and task.due > 0 and task.due <= now then
            task.notified = true
            changed = true
            notify(task)
        end
    end
    return changed
end

return tasks
