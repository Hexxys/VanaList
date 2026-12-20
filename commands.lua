local gettime = require('socket').gettime
local tasks = require('tasks')
local schedule = require('schedule')
local commands = {}

local help = {
    '/vl add Eco Warrior @yell:"eco & bastok" @alarm',
    '/todo add <task> [@6m30s or --timer 1h30m]   |   /todo list',
    '/todo add Christmas event @midnight @repeat @sound   |   @30m @repeat @chat',
    'Use @sound for one chime or @alarm to chime until clicked.',
    '/todo done <id>   |   restore <id>   |   delete <id>   |   clear completed',
    '/todo show   |   hide   |   collapse   |   expand   |   lock   |   unlock',
    '/todo history   |   undo   |   progress <id> <count>',
    '/todo settings   |   resetpos   |   help',
}

function commands.handle(e, cfg, ui, save, message, loggedIn)
    local prefix, rest = e.command:match('^%s*(%S+)%s*(.-)%s*$')
    prefix = (prefix or ''):lower()
    if prefix ~= '/todo' and prefix ~= '/vanalist' and prefix ~= '/vl' then return end
    e.blocked = true
    local cmd, args = rest:match('^(%S*)%s*(.*)$')
    cmd = cmd:lower()
    if cmd == 'inputdebug' then
        local t = ui.trace
        return message(('Enter counts: submit=%d windows=%d buffer=%d poll=%d'):format(
            t.submit, t.windows, t.buffer, t.poll))
    end
    if cmd == 'help' then
        for _, line in ipairs(help) do message(line) end
        return
    end
    if not loggedIn then return message('Log in to use your character list.') end
    if cmd == 'add' then
        local start, stop = args:lower():find('%-%-timer%f[%s%z]')
        local duration
        if start and (start == 1 or args:sub(start-1, start-1):match('%s')) then
            duration = tasks.duration(args:sub(stop+1))
            if not duration then return message('Use a timer from 1s to 365d, e.g. --timer 1h30m.') end
            args = args:sub(1, start-1)
        end
        local task, err = tasks.put(cfg, nil, args, duration, cfg.chat, cfg.sound, os.time())
        if not task then return message(err) end
        message(('Added #%d: %s'):format(task.id, task.title))
    elseif cmd == 'history' then
        ui.journal[1] = not ui.journal[1]
        return
    elseif cmd == 'undo' then
        if not cfg.history[1] then return message('No history to restore.') end
        local item = tasks.recover(cfg, cfg.history[1], false, os.time())
        message('Restored ' .. item.title)
    elseif cmd == 'progress' then
        local id, value = args:match('^(%d+)%s+(%d+)$')
        local item = tasks.find(cfg, tonumber(id))
        if not item or item.done or not item.goal or tonumber(value) > item.goal then
            return message('Use /todo progress <id> <count> on an open counter up to its goal.')
        end
        local delta = tonumber(value) - item.progress
        if delta > 0 then tasks.advance(cfg, item, delta, gettime()) else item.progress = tonumber(value) end
    elseif cmd == 'list' then
        local rows = tasks.view(cfg)
        if #rows == 0 then message('No tasks yet.') end
        local now = os.time()
        for _, task in ipairs(rows) do
            local timer = not task.done and task.due > 0 and ('  ' .. tasks.remaining(task.due - now)) or ''
            if not task.done and task.remindersPaused then timer = '  Paused' end
            if task.channel and not task.done and not task.remindersPaused then timer = task.matched and '  Matched' or '  Listening' end
            if task.ringing then timer = '  Alarm' end
            message(('#%d [%s] %s%s'):format(task.id, task.done and 'x' or ' ', schedule.describe(task), timer))
        end
        return
    elseif cmd == 'clear' and args:lower() == 'completed' then
        message(('Removed %d completed tasks.'):format(tasks.clearDone(cfg)))
    elseif cmd == 'done' or cmd == 'restore' or cmd == 'delete' then
        local task = tasks.find(cfg, tonumber(args))
        if not task then return message('Unknown task ID. Use /todo list.') end
        if cmd == 'delete' then
            tasks.remove(cfg, task.id)
        else
            tasks.setDone(cfg, task, cmd == 'done', gettime())
        end
    elseif cmd == 'show' or cmd == 'expand' then
        cfg.visible, cfg.collapsed = true, false
    elseif cmd == 'hide' then
        cfg.visible = false
    elseif cmd == 'collapse' then
        cfg.visible, cfg.collapsed = true, true
    elseif cmd == 'lock' or cmd == 'unlock' then
        cfg.locked = cmd == 'lock'
    elseif cmd == 'resetpos' then
        cfg.x, cfg.y, cfg.visible = 30, 160 + (cfg.grow_up and ui.height or 0), true
    elseif cmd == '' or cmd == 'settings' then
        ui.options[1] = not ui.options[1]
        return
    else
        return message('Unknown command. Try /todo help.')
    end
    save()
end

return commands
