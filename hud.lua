local im = require('imgui')
local bit = require('bit')
local tasks = require('tasks')
local schedule = require('schedule')
local rules = require('rules')
local W = require('wsp')
local items = require('itemlookup')
local listeners = require('listeners')
local hud = {}

local rowRadius = 4

-- Derive field surfaces from the active palette so custom themes stay coherent.
local function mix(a, b, t)
    return {a[1] + (b[1]-a[1])*t, a[2] + (b[2]-a[2])*t, a[3] + (b[3]-a[3])*t, 1}
end

local function textField(colors, id, hint, buffer, size)
    local primary = id == '##title'
    local bg, ink = colors.background, colors.text
    local fill = mix(bg, ink, primary and 0.14 or 0.09)
    local edge = mix(bg, ink, primary and 0.42 or 0.26)
    im.PushStyleColor(ImGuiCol_FrameBg, fill)
    im.PushStyleColor(ImGuiCol_TextDisabled, mix(bg, ink, 0.74))
    local submitted = im.InputTextWithHint(id, hint, buffer, size, ImGuiInputTextFlags_EnterReturnsTrue)
    im.PopStyleColor(2)
    if im.IsItemActive() then
        edge = colors.accent
    elseif im.IsItemHovered() then
        edge = mix(edge, colors.accent, 0.50)
    end
    local x, y = im.GetItemRectMin()
    local right, bottom = im.GetItemRectMax()
    im.GetWindowDrawList():AddRect({x,y}, {right,bottom}, im.GetColorU32(edge), rowRadius, 0, 1)
    return submitted
end

local function counterDraft(t)
    t = t or {}
    return {
        enabled = {t.goal ~= nil}, automatic = {t.tracker ~= nil},
        progress = {('%d/%d'):format(t.progress or 0, t.goal or 10)},
        original = t.progress, kind = t.tracker or 'kill', credit = t.credit or 'pet',
        subject = {t.subject or ''}, events = {t.countMode == 'events'}, finish = {t.autoFinish or false},
    }
end

local function choose(label, options, selected)
    local preview
    for _, entry in ipairs(options) do if entry[1] == selected then preview = entry[2] end end
    im.SetNextItemWidth(-1)
    if im.BeginCombo(label, preview) then
        for _, entry in ipairs(options) do
            if im.Selectable(entry[2], selected == entry[1]) then selected = entry[1] end
        end
        im.EndCombo()
    end
    return selected
end

-- Scope the contrast changes to checkboxes, including the Settings tabs.
local function checkbox(label, value)
    im.PushStyleVar(ImGuiStyleVar_FrameBorderSize, 1)
    im.PushStyleColor(ImGuiCol_Border, {0.64, 0.73, 0.82, 0.85})
    im.PushStyleColor(ImGuiCol_FrameBg, {0.16, 0.21, 0.28, 0.96})
    im.PushStyleColor(ImGuiCol_FrameBgHovered, {0.24, 0.34, 0.44, 1})
    im.PushStyleColor(ImGuiCol_FrameBgActive, {0.29, 0.41, 0.52, 1})
    local changed = im.Checkbox(label, value)
    im.PopStyleColor(4)
    im.PopStyleVar()
    return changed
end

local function itemMatches(id, text, preview)
    local picked
    if text == '' then return end
    local matches, busy = items.search(text, id)
    if preview and matches[1] and matches[1].id == text then
        im.TextUnformatted(matches[1].name)
        return
    end
    if #matches > 0 then
        if im.BeginChild(id, {0, im.GetFrameHeight() * math.min(4,#matches)}, 0) then
            for _, row in ipairs(matches) do
                if im.Selectable(row.name .. '  [' .. row.id .. ']', false) then
                    picked = row.id
                end
            end
        end
        im.EndChild()
    end
    if busy then im.TextUnformatted('Indexing items...')
    elseif #matches == 0 then im.TextUnformatted('No matching items.') end
    return picked
end

-- Only complete the last token. A space dismisses results without committing a task.
local function titleMatches(ui)
    local title = ui.title[1]
    local token = title:match('%S+$')
    if not token or token:sub(1,1) ~= '@' then return end
    local key, kind, subject = rules.token(token)
    if key ~= 'tracker' or not subject or
        (kind ~= 'craft' and kind ~= 'obtain' and kind ~= 'wsp') then return end
    local picked = itemMatches('##titleMatches', subject, false)
    if not picked then return end
    local prefix = title:sub(1, #title - #token + #kind + 2)
    if #prefix + #picked > 500 then ui.error = 'The task is too long.'; return end
    ui.title[1] = prefix .. picked .. ' '
    ui.revision, ui.focus, ui.error = ui.revision + 1, true, nil
end

-- Measure with the scaled font. Leave room for the widest pair of controls,
-- and stack captions above their fields when the panel is too narrow.
local captions = {'Task','Shortcut','Timer','Notify','Schedule','Counter','Progress','Event',
    'Monster','Item','Credit','At goal','Quantity','Due','Equipped','Tracking'}
local function editorLayout(cfg)
    local column = 0
    for _, caption in ipairs(captions) do
        column = math.max(column, im.CalcTextSize(caption) + 12)
    end
    local width = im.GetContentRegionAvail()
    local pair = im.CalcTextSize('Enabled') + im.CalcTextSize('Auto-increment')
        + 2 * im.GetFrameHeight() + 22
    local inline = width >= column + im.CalcTextSize('Monster defeated') + im.GetFrameHeight() + 16
    local function label(text)
        if inline then im.AlignTextToFramePadding() end
        im.PushStyleColor(ImGuiCol_Text, cfg.colors.accent)
        im.TextUnformatted(text)
        im.PopStyleColor()
        if inline then im.SameLine(0, column - im.CalcTextSize(text)) end
    end
    return label, width >= pair + (inline and column or 0)
end

local function counterInputs(ui, label, paired, colors)
    local d = ui.counter
    label('Counter')
    checkbox('Enabled', d.enabled)
    if not d.enabled[1] then return false end
    if paired then im.SameLine(0, 12) else label('Tracking') end
    checkbox('Auto-increment', d.automatic)
    label('Progress')
    im.SetNextItemWidth(-1)
    local enter = textField(colors, '##progress', 'Current/goal, e.g. 0/12', d.progress, 16)
    ui.typing = ui.typing or im.IsItemActive()
    if d.automatic[1] then
        label('Event')
        d.kind = choose('##event', rules.events, d.kind)
        if d.kind == 'wsp' or d.kind == 'kill' or d.kind == 'craft' or d.kind == 'obtain' then
            label(d.kind == 'kill' and 'Monster' or 'Item')
            im.SetNextItemWidth(-1)
            local hintText = d.kind == 'kill' and 'Any monster' or 'Any item (name or ID)'
            local previous = d.subject[1]
            if textField(colors, '##subject', hintText, d.subject, 100) then
                enter = true
            end
            ui.typing = ui.typing or im.IsItemActive()
            if previous ~= d.subject[1] then ui.error = nil end
            if d.kind ~= 'kill' then
                local picked = itemMatches('##itemMatches', d.subject[1], not im.IsItemActive())
                if picked then d.subject[1], ui.error = picked, nil end
            end
            if d.kind == 'wsp' then
                im.TextUnformatted('Estimate only. Check XP eligibility.')
                local inv = AshitaCore:GetMemoryManager():GetInventory()
                local main, ranged = W.equipped(inv,0), W.equipped(inv,2)
                if main or ranged then label('Equipped') end
                if main and im.SmallButton('Use main') then d.subject[1] = tostring(main) end
                if main and ranged then im.SameLine() end
                if ranged and im.SmallButton('Use range') then d.subject[1] = tostring(ranged) end
            elseif d.kind == 'kill' then
                label('Credit')
                d.credit = choose('##credit', rules.scopes, d.credit)
            else
                label('Quantity')
                checkbox('Count batches', d.events)
                if im.IsItemHovered() then im.SetTooltip('Unchecked counts individual units.') end
            end
        end
    end
    label('At goal')
    checkbox('Complete task', d.finish)
    return enter
end

local function hint(text)
    if im.IsItemHovered() then im.SetTooltip(text) end
end

local function listenerDraft(t)
    t = t or {}
    return {
        enabled={t.channel~=nil}, channel=t.channel or 'yell', expression={t.expression or ''},
        ignore={not t.sensitive}, whole={not t.partial}, sample={''}, cooldown={t.cooldown or 10},
        continuous={t.continuous==true},
    }
end

local function listenerInputs(ui,label,c)
    local d = ui.listener
    label('Chat')
    checkbox('Listen for messages',d.enabled)
    if not d.enabled[1] then return end
    label('Channel')
    d.channel = choose('##channel',listeners.channels,d.channel)
    label('Match')
    im.SetNextItemWidth(-1)
    local enter = textField(c,'##expression','eco & bastok',d.expression,181)
    ui.typing = ui.typing or im.IsItemActive()
    hint('Use & for AND, | for OR, ! to exclude and ( ) to group.')
    checkbox('Ignore case',d.ignore)
    if im.GetContentRegionAvail() > im.CalcTextSize('Ignore caseWhole words') + 2*im.GetFrameHeight()+26 then
        im.SameLine(0,12)
    end
    checkbox('Whole words',d.whole)
    label('Test')
    im.SetNextItemWidth(-1)
    textField(c,'##sample','Try a message...',d.sample,513)
    if im.IsItemActive() or ui.testingSample then ui.pendingEnter = nil end
    ui.testingSample = im.IsItemActive()
    ui.typing = ui.typing or ui.testingSample
    if d.expr~=d.expression[1] or d.fold~=d.ignore[1] or d.words~=d.whole[1] then
        d.expr,d.fold,d.words = d.expression[1],d.ignore[1],d.whole[1]
        d.match,d.err = listeners.compile(d.expr,not d.fold,not d.words)
        ui.error = nil
    end
    if not d.match then
        im.TextColored(c.warning,d.expr=='' and 'Use & (and), | (or), ! (exclude)' or d.err)
    elseif d.sample[1]~='' then
        if d.match(d.sample[1]) then im.TextColored(c.accent,'Match') else im.TextColored(c.muted,'No match') end
    end
    if ui.recurring[1] or d.continuous[1] then
        label('Cooldown')
        im.SetNextItemWidth(-1)
        im.SliderInt('##cooldown',d.cooldown,0,3600,'%d s')
        hint('Seconds between matches after rearming. Ctrl-click to type.')
    end
    checkbox('Continuous chime',d.continuous)
    hint('Chime once per match after cooldown. No click required.')
    if d.continuous[1] then ui.recurring[1],ui.alarm[1],ui.sound[1] = false,false,true end
    return enter
end

local function draftTitle(ui, cfg)
    local d, title = ui.counter, ui.title[1]
    local l = ui.listener
    if l.enabled[1] then
        local valid,err = listeners.compile(l.expression[1],not l.ignore[1],not l.whole[1])
        if not valid then return nil,err end
        return title..listeners.format({channel=l.channel,expression=l.expression[1],sensitive=not l.ignore[1],
            partial=not l.whole[1],cooldown=math.max(0,math.min(3600,l.cooldown[1])),continuous=l.continuous[1]})
    end
    if not d.enabled[1] then return title end
    local n, goal = d.progress[1]:match('^%s*(%d+)%s*/%s*(%d+)%s*$')
    if not n then return nil, 'Use current/goal, e.g. 0/12.' end
    local current = ui.edit and tasks.find(cfg,ui.edit)
    -- Keep events received while the editor was open unless progress was changed explicitly.
    if current and current.goal and tonumber(n) == d.original then n = current.progress end
    local rule = {autoFinish=d.finish[1]}
    if d.automatic[1] then
        rule.tracker = d.kind
        if d.kind == 'kill' then rule.credit = d.credit end
        if d.kind == 'obtain' or d.kind == 'craft' then
            rule.countMode = d.events[1] and 'events' or 'quantity'
        end
        if rule.credit or rule.countMode or d.kind == 'wsp' then
            local subject = d.subject[1]:match('^%s*(.-)%s*$')
            if subject ~= '' then rule.subject = subject end
        end
    end
    return title .. ' ' .. n .. '/' .. goal .. rules.format(rule)
end

function hud.new(characterId)
    return {
        listener = listenerDraft(), counter = counterDraft(), flashes = {}, journal = {false}, query = {''}, hidden = {}, windows = {},
        windowsHeld = {}, dataHeld = {}, stateHeld = {},
        trace = { windows = 0, buffer = 0, poll = 0, submit = 0 },
        draftId = 'draft_' .. tostring(characterId) .. '_', options = { false }, info = { false }, open = { true }, title = { '' }, timer = { '' }, revision = 0 }
end

local function reset(ui)
    ui.edit, ui.error, ui.more, ui.focus, ui.typing = nil, nil, false, false, false
    ui.testingSample = nil
    ui.listener = listenerDraft()
    ui.counter = counterDraft()
    ui.title, ui.timer = { '' }, { '' }
    ui.chat, ui.sound, ui.alarm, ui.removeTimer, ui.recurring = nil, nil, nil, false, nil
    -- A new widget ID also discards ImGui's internal edit buffer.
    ui.revision = ui.revision + 1
end

local function edit(ui, task)
    reset(ui)
    ui.edit, ui.more, ui.focus = task.id, true, true
    ui.title[1] = task.title .. (task.suffix or '')
    ui.counter = counterDraft(task)
    ui.listener = listenerDraft(task)
    -- Preserve literal suffixes on old tasks when opening the editor.
    if not task.goal and (task.suffix or '') == '' and schedule.parse(task.title) ~= task.title then
        ui.title[1] = task.title .. ' --'
    end
    ui.chat, ui.sound, ui.alarm = { task.chat }, { task.sound }, { task.alarm == true }
    ui.recurring = { task.recurring == true }
end

-- Reuse the normal structured editor without giving it an existing task ID.
function hud.propose(ui,cfg,task)
    if ui.more or ui.edit or ui.typing or ui.pendingEnter or ui.title[1]:find('%S') or ui.clearCount then
        return 'Finish the current VanaList draft or dialog first.'
    end
    edit(ui,task)
    ui.edit = nil
    if task.duration then ui.timer[1] = tostring(task.duration)..'s' end
    cfg.visible,cfg.collapsed = true,false
end

local function submit(ui, cfg, save, now)
    local seconds
    if ui.timer[1]:find('%S') then
        seconds = tasks.duration(ui.timer[1])
        if not seconds then
            ui.error = 'Use 1s to 365d, e.g. 1h30m.'
            return
        end
    elseif ui.removeTimer then
        seconds = 0
    end
    local title, errorText = draftTitle(ui, cfg)
    if not title then ui.error = errorText; return end
    local task, err = tasks.put(cfg, ui.edit, title, seconds, ui.chat[1], ui.sound[1], now, ui.recurring[1], ui.alarm[1])
    if not task then
        ui.error, ui.focus = err, true
        return
    end
    ui.reveal = task.id
    reset(ui)
    save()
end

local shortcuts = {
    {'Midnight (VT)', '@midnight'}, {'Daily (local)', '@daily'}, {'Full moon', '@fullmoon'}, {'New moon', '@newmoon'},
    {'Vana time', '@18:00VT'}, {'Firesday', '@firesday'},
    {'Night', '@night'}, {'Dusk to dawn', '@dusktodawn'},
    {'Counter', '0/12'}, {'Category', '#Shopping'}, {'Only while matching', '@only'},
}
local function addShortcut(ui, token)
    if #ui.title[1] + #token + 1 > 500 then ui.error = 'The task is too long.'; return end
    ui.title[1] = ui.title[1]:gsub('%s+$','') .. ' ' .. token
    ui.revision, ui.focus = ui.revision + 1, true
end

local function input(ui, cfg, save, now)
    local wasTyping = ui.typing
    ui.typing = false
    if ui.edit and not tasks.find(cfg, ui.edit) then reset(ui) end
    if not ui.alarm then ui.alarm = { cfg.alarm == true } end
    if not ui.recurring then ui.recurring = { false } end
    if not ui.chat then ui.chat, ui.sound = { cfg.chat }, { cfg.sound } end
    if not ui.more then ui.chat[1], ui.sound[1], ui.alarm[1] = cfg.chat, cfg.sound, cfg.alarm == true end
    im.PushID(ui.draftId .. ui.revision)
    local label, paired
    if ui.more then
        label, paired = editorLayout(cfg)
        label('Task')
    end
    if ui.focus then im.SetKeyboardFocusHere(0); ui.focus = false end
    local h = im.GetFrameHeight()
    im.SetNextItemWidth(-h - 6)
    local previousTitle = ui.title[1]
    local enter = textField(cfg.colors, '##title', ui.edit and 'Edit task' or 'Add a task...', ui.title, 513)
    if previousTitle ~= ui.title[1] then ui.error = nil end
    ui.enterSubmitted = enter
    ui.typing = im.IsItemActive()
    im.SameLine(0, 6)
    local cancel = false
    if im.Button(ui.more and 'x##close' or '+##timer', { h, h }) then
        if ui.more then cancel = true else ui.more = true end
    end
    hint(ui.more and 'Cancel' or 'Timer, chat listener, counter and notification options')
    titleMatches(ui)
    if ui.more then
        if not label then label, paired = editorLayout(cfg) end
        label('Shortcut')
        im.SetNextItemWidth(-1)
        if im.BeginCombo('##shortcuts', 'Insert...') then
            local ctx = schedule.context(now)
            if ctx.job and im.Selectable('Current job   ' .. ctx.job) then addShortcut(ui, '@job:' .. ctx.job) end
            if ctx.zoneId and im.Selectable('Current zone   ' .. ctx.zone) then addShortcut(ui, '@zone:' .. ctx.zoneId) end
            for _, entry in ipairs(shortcuts) do
                local hours = schedule.periods[entry[2]]
                local label = entry[1] .. '   ' .. entry[2] .. (hours and '   ' .. hours or '')
                if im.Selectable(label) then addShortcut(ui, entry[2]) end
            end
            im.EndCombo()
        end
        im.Separator()
        local current = ui.edit and tasks.find(cfg, ui.edit)
        if current and current.due > 0 then
            label('Due')
            if ui.removeTimer then
                if im.SmallButton('Keep existing timer') then
                    ui.removeTimer, ui.recurring[1] = false, current.recurring == true
                end
            else
                im.TextUnformatted(os.date('%b %d %H:%M', current.due))
                im.SameLine()
                if im.SmallButton('Remove') then
                    ui.removeTimer, ui.timer[1], ui.recurring[1] = true, '', false
                end
            end
        end
        if not ui.counter.enabled[1] and ui.timer[1]=='' and (not current or current.due<=0 or ui.removeTimer) then
            if listenerInputs(ui,label,cfg.colors) then enter,ui.enterSubmitted = true,true end
        end
        local listening = ui.listener.enabled[1]
        if not listening then
            label('Timer')
            im.SetNextItemWidth(-1)
            local placeholder = 'Optional, e.g. 2h 15m'
            if current and current.due > 0 and not ui.removeTimer then placeholder = 'Keep timer or enter new duration' end
            if textField(cfg.colors, '##duration', placeholder, ui.timer, 40) then
                enter, ui.enterSubmitted = true, true
            end
            ui.typing = ui.typing or im.IsItemActive()
        end
        label('Notify')
        local soundWidth = im.CalcTextSize('Chat') + im.CalcTextSize('Sound') + im.CalcTextSize('Alarm')
            + 3 * im.GetFrameHeight() + 42
        local inlineAudio = im.GetContentRegionAvail() >= soundWidth
        checkbox('Chat', ui.chat)
        im.SameLine(0, 12)
        if listening and ui.listener.continuous[1] then
            im.TextUnformatted('Sound on')
        else
            if checkbox('Sound', ui.sound) and ui.sound[1] then ui.alarm[1] = false end
            hint('Chime once when the reminder fires.')
            if inlineAudio then im.SameLine(0, 12) end
            if checkbox('Alarm', ui.alarm) and ui.alarm[1] then ui.sound[1] = false end
            hint('Keep chiming until you click the task. Adjust the interval under Options > Timers.')
            label('Schedule')
            checkbox('Repeat', ui.recurring)
            hint(listening and 'Listen again after you acknowledge a match.' or 'Repeat a duration or a Vana time until completed.')
        end
        if not listening then
            im.Separator()
            if counterInputs(ui, label, paired, cfg.colors) then enter, ui.enterSubmitted = true, true end
        end
        im.Separator()
        local tint = cfg.colors.accent
        im.PushStyleColor(ImGuiCol_Button, {tint[1], tint[2], tint[3], 0.25})
        im.PushStyleColor(ImGuiCol_ButtonHovered, {tint[1], tint[2], tint[3], 0.36})
        local width = im.GetContentRegionAvail()
        if im.Button(ui.edit and 'Save' or 'Add', { (width - 6) / 2, h }) then enter = true end
        im.PopStyleColor(2)
        im.SameLine(0, 6)
        if im.Button('Cancel', { -1, h }) then cancel = true end
    end
    im.PopID()
    -- Blocking VK_RETURN can prevent ImGui's own EnterReturnsTrue. Coalesce
    -- both signals here so a single press submits at most one draft.
    if ui.pendingEnter then
        ui.pendingEnter = nil
        enter, ui.enterSubmitted = true, true
    end
    if ui.enterSubmitted then ui.trace.submit = ui.trace.submit + 1 end
    if cancel or ((wasTyping or ui.typing) and im.IsKeyPressed(ImGuiKey_Escape, false)) then
        reset(ui)
    elseif enter then
        submit(ui, cfg, save, now)
    end
    ui.captureEnter = (ui.enterSubmitted or ui.captureEnter)
        and (im.IsKeyDown(ImGuiKey_Enter) or im.IsKeyDown(ImGuiKey_KeypadEnter))
    if ui.typing or ui.enterSubmitted or ui.captureEnter then
        im.SetNextFrameWantCaptureKeyboard(true)
    end
    if ui.error then im.TextColored(cfg.colors.due, ui.error) end
end

local function lastMatch(state)
    im.TextUnformatted(state.sender..'  /  '..state.source..'  '..os.date('%H:%M:%S',math.floor(state.time)))
    im.TextUnformatted(state.text)
end

local function context(ui, cfg, task, save)
    -- The popup is outside the HUD's child-window hover tree.
    if im.IsItemClicked(1) then ui.contextId = task.id end
    if not im.BeginPopupContextItem('actions') then return end
    ui.contextId = task.id
    if tasks.canRestart(task, ui.now) then
        if im.MenuItem('Restart timer (' .. tasks.remaining(task.duration) .. ')') and tasks.restart(task, ui.now) then
            ui.times[task.id] = nil
            save()
        end
    end
    if task.channel and not task.done then
        local state = ui.listeners[task.id]
        if state and state.sender then
            im.PushTextWrapPos(im.GetFontSize()*23)
            lastMatch(state)
            im.PopTextWrapPos()
            -- Bind the click to the sender displayed when the button was pressed.
            if im.MenuItem('Send Tell##'..state.sender) then ui.reply = {sender=state.sender,expires=ui.now+10} end
            im.Separator()
        end
        if im.MenuItem(task.remindersPaused and 'Resume listening' or 'Pause listening') then
            tasks.toggleReminders(task,ui.now)
            save()
        end
        if im.MenuItem('Test alert') then ashita.misc.play_sound(addon.path .. '\\chime.wav') end
    elseif task.recurring and not task.done then
        if im.MenuItem(task.remindersPaused and 'Resume reminders' or 'Pause reminders') then
            tasks.toggleReminders(task, ui.now)
            save()
        end
    end
    if task.goal and not task.done then
        if task.tracker and im.MenuItem(task.paused and 'Resume tracking' or 'Pause tracking') then
            task.paused = not task.paused
            save()
        end
        if task.progress < task.goal and im.MenuItem('Increase progress') then tasks.advance(cfg, task, 1, ui.now); save() end
        if task.progress > 0 and im.MenuItem('Decrease progress') then task.progress = task.progress - 1; save() end
        im.Separator()
    end
    if im.MenuItem('Edit / timer') then edit(ui, task) end
    if im.MenuItem(task.done and 'Restore' or 'Complete') then
        tasks.setDone(cfg, task, not task.done, ui.now)
        save()
    end
    if task.clear_at and im.MenuItem('Keep completed') then
        tasks.keep(task)
        save()
    end
    im.Separator()
    if im.MenuItem('Delete') then
        tasks.remove(cfg, task.id)
        save()
    end
    im.EndPopup()
end

local function countdown(ui, task, cfg, now)
    if task.done then return end
    if task.matched then return 'Matched', cfg.colors.due end
    if task.ringing then return 'Silence', cfg.colors.due end
    if task.remindersPaused then return 'Paused', cfg.colors.muted end
    if task.channel then return 'Listening',cfg.colors.accent end
    local window = ui.windows[task.id]
    if window then
        if not ui.times[task.id] then
            local label = tasks.remaining(window.left)
            if window.active and not window.point then label = 'Active ' .. label end
            ui.times[task.id] = label
        end
        local color = window.active and (window.point and cfg.colors.due or cfg.colors.accent)
            or (window.left <= cfg.warning and cfg.colors.warning or cfg.colors.text)
        return ui.times[task.id], color
    end
    if task.due == 0 then return end
    local left = task.due - now
    local color = cfg.colors.text
    if left <= 0 then color = cfg.colors.due
    elseif left <= cfg.warning then color = cfg.colors.warning end
    if not ui.times[task.id] then ui.times[task.id] = tasks.remaining(left) end
    return ui.times[task.id], color
end

local green = { 0.43, 0.86, 0.55, 1 }
local tick = '\226\156\147' -- U+2713

local function completion(task, now, x, y, w, height, colors)
    local draw = im.GetWindowDrawList()
    if task.clear_at then
        local elapsed = math.max(0, math.min(1, 1 - (task.clear_at - now) / task.clear_span))
        local first, last = { x, y }, { x + w, y + height }
        local edge = x + w * elapsed
        -- Separate clips keep the two translucent colors from tinting each other.
        if elapsed < 1 then
            draw:PushClipRect({ edge, y }, last, true)
            draw:AddRectFilled(first, last, im.GetColorU32(colors.remaining), rowRadius)
            draw:PopClipRect()
        end
        if elapsed > 0 then
            draw:PushClipRect(first, { edge, y + height }, true)
            draw:AddRectFilled(first, last, im.GetColorU32(colors.elapsed), rowRadius)
            draw:PopClipRect()
        end
    end
    local center = x + 6 + im.CalcTextSize('[ ]') / 2
    local size = im.GetTextLineHeight()
    local font = im.GetFont()
    if font and font.IsGlyphInFont and font:IsGlyphInFont(0x2713) then
        im.SetCursorScreenPos({ center - im.CalcTextSize(tick) / 2, y + (height - size) / 2 })
        im.TextColored(green, tick)
    else
        -- Some custom fonts only cover ASCII.
        local middle, color = y + height / 2, im.GetColorU32(green)
        local bend = { center - size * 0.1, middle + size * 0.25 }
        draw:AddLine({ center - size * 0.35, middle }, bend, color, size * 0.14)
        draw:AddLine(bend, { center + size * 0.37, middle - size * 0.3 }, color, size * 0.14)
    end
end

-- Overlay unformatted user text on a stable button ID. Titles containing
-- percent signs or ImGui's ## marker remain literal and never become IDs.
local function row(ui, cfg, task, save, now, height, hovered)
    local colors = cfg.colors
    im.PushID('task' .. task.id)
    im.PushStyleColor(ImGuiCol_Text, colors.muted)
    im.Button('::', { height, height })
    im.PopStyleColor()
    if im.IsItemActive() and im.IsMouseDragging(0) then ui.drag = task.id end
    if not ui.drag then hint('Drag to reorder') end
    im.SameLine(0, 4)
    local x, y = im.GetCursorScreenPos()
    local w = im.GetContentRegionAvail()
    local dragging = ui.drag and hovered and tasks.find(cfg, ui.drag)
    local target = dragging and (not cfg.group_done or tasks.grouped(dragging) == tasks.grouped(task))
    if target then im.PushStyleColor(ImGuiCol_Button, { 0.16, 0.37, 0.38, 0.9 }) end
    local clicked = im.Button('##task', { w, height })
    if target then im.PopStyleColor() end
    local over = im.IsItemHovered()
    if ui.reveal == task.id then im.SetScrollHereY(0.5); ui.reveal = nil end
    context(ui, cfg, task, save)
    if clicked and not ui.drag then
        if task.ringing or task.matched then
            tasks.acknowledge(cfg, task, ui.now)
        elseif task.done then
            tasks.remove(cfg, task.id)
        elseif task.goal and task.progress < task.goal then
            tasks.advance(cfg, task, 1, ui.now)
        else
            tasks.setDone(cfg, task, true, ui.now)
        end
        save()
    end
    if task.goal and not task.done then
        local draw = im.GetWindowDrawList()
        local a, b = {x,y}, {x+w,y+height}
        if cfg.progress_fill and task.progress > 0 then
            draw:PushClipRect(a, {x + w * task.progress / task.goal, y+height}, true)
            draw:AddRectFilled(a, b, im.GetColorU32(colors.counter_fill), rowRadius)
            draw:PopClipRect()
        end
        local flash = cfg.progress_flash and ui.flashes[task.id]
        if flash then
            local tint = colors.accent
            local alpha = math.max(0, 1 - (ui.now - flash)/0.6)
            draw:AddRectFilled(a,b,im.GetColorU32({tint[1],tint[2],tint[3],0.24*alpha}),rowRadius)
        end
    end
    if task.matched then
        local tint = colors.due
        local a = 0.14+0.06*math.sin(ui.now*4)
        im.GetWindowDrawList():AddRectFilled({x,y},{x+w,y+height},im.GetColorU32({tint[1],tint[2],tint[3],a}),rowRadius)
    end
    local timer, color = countdown(ui, task, cfg, now)
    local timerWidth = timer and (im.CalcTextSize(timer) + 10) or 0
    local top = y + (height - im.GetTextLineHeight()) / 2
    local labelX = x + 6 + im.CalcTextSize('[ ] ')
    if task.done then
        completion(task, ui.now, x, y, w, height, colors)
    else
        im.SetCursorScreenPos({ x + 6, top })
        im.TextColored(colors.accent, '[ ]')
    end
    im.SetCursorScreenPos({ labelX, top })
    im.PushClipRect({ labelX, y }, { x + w - timerWidth - 5, y + height }, true)
    im.PushStyleColor(ImGuiCol_Text, task.done and colors.muted or colors.text)
    local label = task.title
    if task.category then label = '#' .. task.category .. ' ' .. label end
    if task.goal then
        local prefix = task.tracker == 'wsp' and '~' or ''
        if task.paused then prefix = 'II ' .. prefix end
        label = ('%s%d/%d '):format(prefix,task.progress,task.goal) .. label
    end
    if task.recurring and not task.done then
        local font = im.GetFont()
        local arrow = font and font.IsGlyphInFont and font:IsGlyphInFont(0x21BB)
        label = (arrow and '↻ ' or '[R] ') .. label
    end
    im.TextUnformatted(label)
    im.PopStyleColor()
    im.PopClipRect()
    if timer then
        im.SetCursorScreenPos({ x + w - timerWidth, top })
        im.TextColored(color, timer)
    end
    -- Finish with a real layout item so ImGui advances by exactly one row.
    im.SetCursorScreenPos({ x, y })
    im.Dummy({ w, height })
    if over and not ui.drag and im.BeginTooltip() then
        im.PushTextWrapPos(im.GetFontSize() * 24)
        im.TextUnformatted(schedule.describe(task))
        local state = ui.listeners and ui.listeners[task.id]
        if state and state.sender then
            lastMatch(state)
        end
        im.PopTextWrapPos()
        local action = 'Click to complete'
        if task.matched then
            action = task.recurring and 'Click to listen again' or 'Click to acknowledge and complete'
        elseif task.ringing then
            action = 'Click to silence this alarm and keep the task open'
        elseif task.done then
            action = 'Click to delete  /  Right-click to restore'
        elseif task.goal and task.progress < task.goal then
            action = 'Click to add 1'
        end
        if not (task.done or task.ringing or task.matched) then
            local option = tasks.canRestart(task, ui.now) and 'restart timer'
                or (task.goal and task.progress < task.goal and 'see options' or 'edit')
            action = action .. '  /  Right-click to ' .. option
        end
        im.TextColored(colors.muted, action)
        im.EndTooltip()
    end
    im.PopID()
    return target
end

local function list(ui, cfg, save, now)
    local h = im.GetFrameHeight()
    local count = math.max(1, math.min(cfg.rows, #ui.rows))
    local width = im.GetContentRegionAvail()
    if im.BeginChild('##rows', { width, count * (h + 4) - 4 }, 0) then
        local rows = ui.rows
        local mx, my = im.GetMousePos()
        local x, y = im.GetCursorScreenPos()
        local top = y + im.GetScrollY()
        local bottom = top + count * (h + 4) - 4
        local target
        if #rows == 0 then
            im.AlignTextToFramePadding()
            im.TextColored(cfg.colors.muted, #cfg.tasks == 0 and 'No tasks yet. Type one below.' or 'No matching tasks. See History.')
        end
        local bg = cfg.colors.task_bg
        im.PushStyleColor(ImGuiCol_Button, bg)
        im.PushStyleColor(ImGuiCol_ButtonHovered, { bg[1], bg[2], bg[3], math.min(1, bg[4] + 0.12) })
        im.PushStyleColor(ImGuiCol_ButtonActive, { bg[1], bg[2], bg[3], math.min(1, bg[4] + 0.22) })
        for i, task in ipairs(rows) do
            local ry = y + (i - 1) * (h + 4)
            if cfg.group_done and ui.boundary > 0 and i == ui.boundary + 1 then
                im.GetWindowDrawList():AddLine({ x, ry - 2 }, { x + width, ry - 2 }, im.GetColorU32(cfg.colors.divider), 2)
            end
            local hovered = mx >= x and mx < x + width and my >= ry and my < ry + h + 4
            if row(ui, cfg, task, save, now, h, hovered) then target = task.id end
        end
        im.PopStyleColor(3)
        if ui.drag and im.IsMouseDown(0) then
            if my < top then im.SetScrollY(math.max(0, im.GetScrollY() - 4))
            elseif my > bottom then im.SetScrollY(math.min(im.GetScrollMaxY(), im.GetScrollY() + 4)) end
        elseif ui.drag then
            if my >= top and my <= bottom and target and tasks.move(cfg, ui.drag, target) then save() end
            ui.drag = nil
        end
    end
    im.EndChild()
end

-- The game can hide its hardware pointer after keyboard input while ImGui
-- owns the hovered area. Borrow the software cursor only for this hover.
function hud.releaseCursor(ui)
    if ui.ownsCursor then
        im.GetIO().MouseDrawCursor = false
        ui.ownsCursor = nil
    end
end

local function updateCursor(ui)
    local request = ui.enterSubmitted or ui.contextId
    if not (request or ui.ownsCursor) then return end
    if not ui.contextId and not im.IsWindowHovered(ImGuiHoveredFlags_ChildWindows) then
        hud.releaseCursor(ui)
    elseif request and not im.GetIO().MouseDrawCursor then
        im.GetIO().MouseDrawCursor = true
        ui.ownsCursor = true
    end
end

function hud.release(ui, save)
    hud.releaseCursor(ui)
    if ui.moving then ui.moving = nil; save() end
    ui.clearCount = nil
    ui.drag, ui.typing, ui.contextId = nil, false, nil
    ui.pendingEnter, ui.captureEnter = nil, false
end

local function confirmClearAll(ui, cfg, save)
    local count = #cfg.tasks
    im.Separator()
    im.PushTextWrapPos(0)
    im.TextUnformatted(('Clear all %d tasks for this character, including hidden tasks and reminders? History keeps only the latest %d entries.'):format(count, cfg.retention or 100))
    im.PopTextWrapPos()
    if im.Button('Cancel') or im.IsKeyPressed(ImGuiKey_Escape, false) then
        ui.clearCount = nil
        return
    end
    if im.GetContentRegionAvail() >= im.CalcTextSize('CancelConfirm clear all') + 30 then im.SameLine() end
    if im.Button('Confirm clear all') then
        tasks.clearAll(cfg, ui.now)
        if ui.edit then reset(ui) end
        ui.clearCount, ui.contextId, ui.reveal, ui.drag = nil, nil, nil, nil
        ui.hidden, ui.windows, ui.flashes = {}, {}, {}
        save()
    end
end

local function header(ui, cfg, save)
    local h = im.GetFrameHeight()
    local width = im.GetContentRegionAvail()
    local optionsWidth = im.CalcTextSize('Options') + 12
    local clearWidth = im.CalcTextSize('Clear') + 12
    local historyWidth = im.CalcTextSize('History') + 12
    local handleWidth = math.max(1, width - optionsWidth - clearWidth - h - 18)
    local showHistory = handleWidth >= historyWidth + im.CalcTextSize('VanaList') + 16
    if showHistory then handleWidth = handleWidth - historyWidth - 6 end
    local label = ('VanaList   %d'):format(ui.active)
    if im.CalcTextSize(label) + 10 > handleWidth then label = 'VanaList' end
    im.PushStyleColor(ImGuiCol_Text, cfg.colors.accent)
    im.PushStyleColor(ImGuiCol_Button, { 0, 0, 0, 0 })
    im.PushStyleVar(ImGuiStyleVar_ButtonTextAlign, { 0, 0.5 })
    im.Button(label .. '###handle', { handleWidth, h })
    im.PopStyleVar()
    im.PopStyleColor(2)
    if not cfg.locked and im.IsItemActive() then
        local mx, my = im.GetMousePos()
        local offset = cfg.grow_up and ui.height or 0
        if not ui.moving then ui.moving = { x = mx - cfg.x, y = my - ui.top } end
        cfg.x = math.max(0, math.floor(mx - ui.moving.x))
        cfg.y = math.max(0, math.floor(my - ui.moving.y)) + offset
    elseif ui.moving then
        ui.moving = nil
        save()
    end
    im.SameLine(0, 6)
    if showHistory then
        if im.Button('History', { historyWidth, h }) then ui.journal[1] = not ui.journal[1] end
        im.SameLine(0, 6)
    end
    if im.Button('Options', { optionsWidth, h }) then ui.options[1] = not ui.options[1] end
    im.SameLine(0, 6)
    if im.Button('Clear', { clearWidth, h }) and #cfg.tasks > 0 then
        if ui.clearCount then
            ui.clearCount = nil
        else
            ui.clearCount, ui.clearNext = #cfg.tasks, cfg.next_id
        end
    end
    hint(#cfg.tasks > 0 and 'Clear all tasks, including hidden reminders' or 'No tasks to clear')
    im.SameLine(0, 6)
    if im.Button(cfg.collapsed and '+##expand' or '-##collapse', { h, h }) then
        cfg.collapsed = not cfg.collapsed
        save()
    end
end

-- Each page is a tab of heading / description pairs.
local infoPages = {
    { 'Timers',
        { 'Check for respawns @6m30s',
          'End a task with a space and @ followed by a duration. Press Enter to start the countdown. The timer is removed from the task name.' },
        { 'Duration shortcuts',
          'd = days    h = hours    m = minutes    s = seconds\n@45s     @15m     @2h30m     @1d12h\nUse whole numbers from 1 second to 365 days. Keep the shorthand together without spaces.' },
        { 'Restart a timer',
          'When a one-time countdown is Due, right-click it and choose Restart timer for the full duration from now. If the alarm is ringing, click once to silence it first.' },
        { 'Change a timer',
          'Right-click a task and choose Edit / timer. Adding a new @duration restarts the timer. Leave the timer blank to keep it, or click Remove and save. Use only one timer per task.' },
        { 'Alarms', 'Try Christmas event @midnight @repeat @alarm. Use @alarm instead of @sound to chime until clicked. Click to silence and start the next repeat. Vana times stay on the game clock. Uncheck Wait for acknowledgement under Options > Timers for fixed intervals.' },
        { 'Reminders',
          'Choose Play chime, Play alarm or neither under Options > Timers. Override with @sound or @alarm for one task. Chat is independent. Timers keep running while logged out.' },
    },
    { 'Chat',
        { 'Eco Warrior @yell:"eco & bastok" @alarm', 'Match incoming player messages, including expanded auto-translate phrases. Try the Test field under + > Listen for messages.' },
        { 'Channels', '@yell, @shout, @say, @tell, @party, @ls (both shells), @listen (all of these). Use one per task. @chat still prints a notice.' },
        { 'Expressions', '(eco | ecowarrior) & bastok & !full\nUse ! to exclude, & for AND and | for OR. Add @case for case sensitivity or @partial for substring matches.' },
        { 'On match', 'Click to finish or use @repeat to listen again after a click. @continuous chimes without waiting. @cooldown:10 limits repeat matches. Right-click for the last match, Tell and pause.' },
    },
    { 'Context',
        { 'Job and zone', 'Buy oils @zone:Jeuno\nCheck AF @job:RNG\nUse underscores for spaces. Combine both to require both. Add @only to hide again when you leave.' },
        { 'Repeating reminders', 'Christmas event @midnight @repeat @sound chimes every Vana midnight. Try @30m @repeat @chat for a regular interval. Right-click to pause or resume. Complete to stop.' },
        { 'Daily and progress', 'Check AH @daily resets at local midnight after completion. Farm silk 0/12 #Crafting adds a counter and category. Click to add 1. Once full, click again to complete. Right-click to adjust or finish early.' },
        { 'History', 'Use /vl history to search, restore, repeat or manage hidden tasks. Clear on the main HUD includes hidden entries and asks for confirmation. /vl undo restores the most recent entry. End a title with -- to keep shortcuts literal.' },
    },
    { 'Tracking',
        { 'Automatic counters', 'Use + > Counter > Auto-increment, or add a shortcut after a counter. Add @complete to finish at the goal. Otherwise click once more. Right-click to adjust manually.' },
        { 'Defeats', 'Crabs 0/20 @kill:Robber_Crab @credit:party\n@kill counts any monster. Credit options are self, pet (you and your pet), party or alliance.' },
        { 'Synthesis', 'Practice 0/25 @synth\nUse @synth:success, @synth:hq or @synth:failure to filter attempts. Success includes HQ.' },
        { 'Items', 'Make ingots 0/36 @craft:Iron_Ingot\nFarm silk 0/12 @obtain:Silk_Thread\nType part of a name after @craft:, @obtain: or @wsp: or in the item filter. Click a match to insert its ID.\nCount units by default. Add @count:events for batches. Inventory gains include purchases and trades.' },
        { 'WS points (estimated)', 'Trials 0/300 @wsp:Gun_of_Trials\nA landed WS adds 1. Closing a level 1, 2 or 3 skillchain gives 2, 3 or 5 total. Use the current main or ranged item to filter. Check XP eligibility and enter previous points yourself.' },
    },
    { 'Calendar',
        { 'Time of day', '@night       18:00-06:00\n@dusktodawn  17:00-07:00\nCombine with a day or moon phase, e.g. Fish @fullmoon @night.' },
        { 'Vana time', 'Use @midnight for 00:00 VT. Visit NPC @18:00VT sets a one-time alarm. Add @repeat for each matching day. Night shift @18:00-06:00VT repeats each game night until completed.' },
        { 'Windows', 'Try @fullmoon, @newmoon or @firesday. Combine windows to find their overlap. Active shows the time left before closing.' },
    },
    { 'Controls',
        { 'Add or cancel', 'Press Enter to save or Escape to cancel. Click + for timer and alert options.' },
        { 'Auto-clear', 'The row stays in place and darkens until it clears. Right-click and choose Keep completed to stop it. Set the delay for new completions in Options > Display.' },
        { 'Complete or delete', 'Click a regular task or full counter to complete. Clicking a completed task deletes it. Right-click to restore, edit or delete.' },
        { 'Reorder', 'Drag the :: handle. With completed tasks last, move tasks within their group.' },
        { 'Position', 'Drag the title to move the list. Use Options > Display to lock it or change the expansion direction. The header button collapses or expands the list.' },
    },
    { 'Commands',
        { 'Use /todo, /vl or /vanalist', 'Type the command alone to toggle settings. Use /todo help for a short reference in chat.' },
        { 'Optional VanaChat', 'Use /vchat ask with VanaChat 2.2+ and VanaBridge to describe a reminder in plain English. Review it there or choose Edit to open a draft here.' },
        { 'Add tasks', '/todo add Buy supplies\n/todo add Check for respawns @6m30s\n/todo add Check gardening --timer 2h 15m' },
        { 'Manage tasks', 'Use /todo list to find task IDs. Replace 3 below with the ID you want.\n/todo done 3\n/todo restore 3\n/todo delete 3\n/todo clear completed' },
        { 'Manage the HUD', '/todo show     /todo hide\n/todo collapse     /todo expand\n/todo lock     /todo unlock\n/todo resetpos     /todo settings' },
    },
}

local function infoWindow(ui)
    if not ui.info[1] then return end
    im.SetNextWindowSize({ 410, 360 }, ImGuiCond_FirstUseEver)
    if im.Begin('VanaList  /  Info###vanalist_info', ui.info, ImGuiWindowFlags_NoSavedSettings) then
        if im.BeginTabBar('##vl_info_tabs') then
            for _, page in ipairs(infoPages) do
                if im.BeginTabItem(page[1]) then
                    im.PushTextWrapPos(0)
                    for i = 2, #page do
                        if i > 2 then im.Separator() end
                        im.TextColored({ 0.45, 0.89, 0.79, 1 }, page[i][1])
                        im.TextUnformatted(page[i][2])
                    end
                    im.PopTextWrapPos()
                    im.EndTabItem()
                end
            end
            im.EndTabBar()
        end
    end
    im.End()
end

local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoMove,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoNav)
local function refresh(ui, cfg)
    if not ui.rows then ui.rows, ui.active, ui.boundary = tasks.view(cfg, ui.hidden) end
end

function hud.render(ui, cfg, save, now)
    ui.contextId = nil
    if ui.second ~= now or not ui.rows then ui.second, ui.times = now, {} end
    local c = cfg.colors
    local bg, tint = c.background, c.accent
    im.PushStyleColor(ImGuiCol_WindowBg, { bg[1], bg[2], bg[3], cfg.opacity })
    im.PushStyleColor(ImGuiCol_Text, c.text)
    im.PushStyleColor(ImGuiCol_TextDisabled, c.muted)
    im.PushStyleColor(ImGuiCol_Button, { tint[1], tint[2], tint[3], 0.08 })
    im.PushStyleColor(ImGuiCol_ButtonHovered, { tint[1], tint[2], tint[3], 0.20 })
    im.PushStyleColor(ImGuiCol_ButtonActive, { tint[1], tint[2], tint[3], 0.30 })
    im.PushStyleColor(ImGuiCol_Separator, { tint[1], tint[2], tint[3], 0.22 })
    im.PushStyleColor(ImGuiCol_FrameBg, mix(bg, c.text, 0.10))
    im.PushStyleColor(ImGuiCol_CheckMark, tint)
    im.PushStyleVar(ImGuiStyleVar_WindowPadding, { cfg.padding, cfg.padding })
    im.PushStyleVar(ImGuiStyleVar_WindowRounding, 8)
    im.PushStyleVar(ImGuiStyleVar_FrameRounding, rowRadius)
    im.PushStyleVar(ImGuiStyleVar_ItemSpacing, { 6, 4 })
    im.PushStyleVar(ImGuiStyleVar_FramePadding, { 5, 5 })
    -- Save the fixed edge, letting ImGui apply the current auto-sized height.
    im.SetNextWindowPos({ cfg.x, cfg.y }, ImGuiCond_Always, { 0, cfg.grow_up and 1 or 0 })
    im.SetNextWindowSize({ cfg.width * cfg.scale, 0 }, ImGuiCond_Always)
    if im.Begin('VanaList##hud', ui.open, flags) then
        ui.height = im.GetWindowHeight()
        local _, top = im.GetWindowPos()
        if top < 0 then
            -- Keep the drag handle accessible when the list outgrows the space above it.
            im.SetWindowPos({ cfg.x, 0 }, ImGuiCond_Always)
            top = 0
        end
        ui.top = top
        local scaled = cfg.scale ~= 1
        if scaled then im.PushFont(im.GetFont(), im.GetFontSize() * cfg.scale) end
        refresh(ui, cfg)
        if ui.clearCount ~= #cfg.tasks or ui.clearNext ~= cfg.next_id then ui.clearCount = nil end
        header(ui, cfg, save)
        if ui.clearCount or cfg.collapsed then
            ui.drag, ui.typing, ui.contextId = nil, false, nil
            ui.pendingEnter, ui.captureEnter = nil, false
            if ui.clearCount then confirmClearAll(ui, cfg, save) end
        else
            refresh(ui, cfg)
            im.Separator()
            list(ui, cfg, save, now)
            im.Separator()
            input(ui, cfg, save, now)
        end
        if scaled then im.PopFont() end
        updateCursor(ui)
    else
        hud.releaseCursor(ui)
    end
    im.End()
    im.PopStyleVar(5)
    im.PopStyleColor(9)
end

local function check(cfg, key, label, save, exclusive)
    local value = { cfg[key] }
    if checkbox(label, value) then
        cfg[key] = value[1]
        if exclusive and value[1] then cfg[exclusive] = false end
        save()
    end
end

local function slider(ui, cfg, key, label, low, high, format, fractional)
    local value = { cfg[key] }
    local control = fractional and im.SliderFloat or im.SliderInt
    im.SetNextItemWidth(175)
    if control(label, value, low, high, format, ImGuiSliderFlags_AlwaysClamp) then
        cfg[key] = value[1]
        ui.modified = true
    end
end

-- Keep the factory values outside the mutable per-character settings.
local palette = {
    { 'background', 'Background', { 0.045, 0.067, 0.105, 1 } },
    { 'text', 'Tasks', { 0.92, 0.95, 0.99, 1 } },
    { 'accent', 'Accent', { 0.45, 0.89, 0.79, 1 } },
    { 'muted', 'Completed', { 0.56, 0.62, 0.70, 1 } },
    { 'warning', 'Warning', { 1, 0.79, 0.37, 1 } },
    { 'due', 'Overdue', { 1, 0.43, 0.42, 1 } },
    { 'task_bg', 'Task background', { 0.45, 0.89, 0.79, 0.08 }, true },
    { 'counter_fill', 'Counter progress', { 0.22, 0.68, 0.64, 0.26 }, true },
    { 'remaining', 'Time remaining', { 0.58, 0.60, 0.63, 0.32 }, true },
    { 'elapsed', 'Time elapsed', { 0.064, 0.075, 0.09, 0.898 }, true },
    { 'divider', 'Divider', { 0.72, 0.79, 0.86, 0.58 }, true },
}

local function copyColor(c)
    return T{ c[1], c[2], c[3], c[4] }
end

function hud.defaultColors()
    local colors = T{}
    for _, entry in ipairs(palette) do colors[entry[1]] = copyColor(entry[3]) end
    return colors
end

local function swatch(label, color, flags)
    im.BeginGroup()
    im.TextUnformatted(label)
    local clicked = im.ColorButton(label, color, flags, { 88, 28 })
    im.EndGroup()
    return clicked
end

local function editColor(ui, colors, entry)
    local key, label, default, alpha = unpack(entry)
    local flags = alpha and ImGuiColorEditFlags_AlphaBar or ImGuiColorEditFlags_NoAlpha
    -- Ashita may share newly merged settings with its defaults. Replace on edit.
    local value = copyColor(colors[key])
    im.PushID(key)
    if im.ColorButton('##preview', value, flags) then
        ui.original = copyColor(value)
        im.OpenPopup('picker')
    end
    im.SameLine()
    im.SetNextItemWidth(175)
    local changed = im.ColorEdit4(label, value, bit.bor(flags, ImGuiColorEditFlags_NoPicker,
        ImGuiColorEditFlags_NoSmallPreview))
    if im.BeginPopup('picker') then
        im.TextUnformatted(label)
        im.SetNextItemWidth(280)
        if im.ColorPicker4('##picker', value, bit.bor(flags, ImGuiColorEditFlags_NoSidePreview,
            ImGuiColorEditFlags_NoLabel, ImGuiColorEditFlags_NoSmallPreview)) then
            changed = true
        end
        swatch('Current', value, flags)
        im.SameLine()
        if swatch('Original', ui.original, flags) then value, changed = copyColor(ui.original), true end
        im.SameLine()
        if swatch('Default', default, flags) then value, changed = copyColor(default), true end
        im.EndPopup()
    end
    if changed then colors[key], ui.modified = value, true end
    im.PopID()
end

function hud.settings(ui, cfg, save)
    if not ui.options[1] then infoWindow(ui); return end
    im.SetNextWindowSizeConstraints({ 340, 0 }, { 540, 620 })
    if im.Begin('VanaList  /  Settings###vanalist_settings', ui.options, ImGuiWindowFlags_AlwaysAutoResize) then
        if im.BeginTabBar('##vl_tabs') then
            if im.BeginTabItem('Display') then
                if im.Button('History / all tasks') then ui.journal[1] = true end
                im.SameLine()
                if im.Button('Info') then ui.info[1] = not ui.info[1] end
                check(cfg, 'visible', 'Show list', save)
                check(cfg, 'locked', 'Lock position', save)
                check(cfg, 'progress_fill', 'Show counter progress fill', save)
                check(cfg, 'progress_flash', 'Highlight automatic increments', save)
                check(cfg, 'group_done', 'Completed tasks last', save)
                check(cfg, 'auto_clear', 'Auto-clear completed tasks', function()
                    if not cfg.auto_clear then
                        for _, task in ipairs(cfg.tasks) do tasks.keep(task) end
                    end
                    save()
                end)
                if cfg.auto_clear then
                    slider(ui, cfg, 'clear_delay', 'Clear after', 1, 300, '%d seconds')
                end
                im.SetNextItemWidth(175)
                if im.BeginCombo('Expand list', cfg.grow_up and 'Up' or 'Down') then
                    for _, direction in ipairs({ 'Down', 'Up' }) do
                        local up = direction == 'Up'
                        if im.Selectable(direction, up == cfg.grow_up) and up ~= cfg.grow_up then
                            -- Change anchors without moving the visible list.
                            local height = ui.height or 0
                            local top = cfg.grow_up and math.max(0, cfg.y - height) or cfg.y
                            cfg.y = top + (up and height or 0)
                            cfg.grow_up = up
                            save()
                        end
                    end
                    im.EndCombo()
                end
                if im.Button('Reset position') then
                    cfg.x, cfg.y = 30, 160 + (cfg.grow_up and ui.height or 0)
                    save()
                end
                im.Separator()
                slider(ui, cfg, 'rows', 'Visible rows', 1, 20, '%d')
                slider(ui, cfg, 'width', 'Width', 300, 620, '%d')
                slider(ui, cfg, 'scale', 'Font scale', 0.85, 1.75, '%.2fx', true)
                slider(ui, cfg, 'padding', 'Padding', 4, 22, '%d')
                slider(ui, cfg, 'opacity', 'Opacity', 0.15, 1, '%.2f', true)
                im.EndTabItem()
            end
            if im.BeginTabItem('Colors') then
                for _, entry in ipairs(palette) do editColor(ui, cfg.colors, entry) end
                im.EndTabItem()
            end
            if im.BeginTabItem('Timers') then
                im.TextUnformatted('Defaults for new timers')
                check(cfg, 'chat', 'Notify in chat', save)
                check(cfg, 'sound', 'Play chime', save, 'alarm')
                check(cfg, 'alarm', 'Play alarm', save, 'sound')
                hint('Keep chiming until acknowledged. Leave both audio options off for silent timers.')
                slider(ui, cfg, 'alarm_interval', 'Alarm interval', 2, 60, '%d seconds')
                check(cfg, 'wait_for_ack', 'Wait for acknowledgement', save)
                hint('Start the next interval when you silence a repeating alarm. Vana times stay on the game clock.')
                slider(ui, cfg, 'warning', 'Warning', 0, 3600, '%d seconds')
                if im.Button('Preview chime') then ashita.misc.play_sound(addon.path .. '\\chime.wav') end
                im.EndTabItem()
            end
            if im.BeginTabItem('Hide rules') then
                check(cfg, 'hide_while_zoning', 'While zoning', save)
                check(cfg, 'hide_while_cutscene', 'During cutscenes', save)
                check(cfg, 'hide_while_map', 'While viewing the map', save)
                check(cfg, 'hide_while_chat', 'While chat is expanded', save)
                im.EndTabItem()
            end
            im.EndTabBar()
        end
    end
    im.End()
    infoWindow(ui)
    if ui.modified and (not im.IsAnyItemActive() or not ui.options[1]) then
        ui.modified = false
        save()
    end
end

local function journalRows(ui, cfg, save, now, archive)
    local query = ui.query[1]:lower()
    local rows = archive and cfg.history or cfg.tasks
    local found = false
    if im.BeginChild(archive and '##past' or '##all', {0, 0}, 0) then
        for i, task in ipairs(rows) do
            local title = schedule.describe(task)
            if title:lower():find(query,1,true) then
                if found then im.Separator() end
                found = true
                im.PushID('entry' .. i)
                im.PushTextWrapPos(0)
                im.TextUnformatted(title)
                im.PopTextWrapPos()
                local changed = false
                if archive then
                    im.TextColored(cfg.colors.muted, task.kind .. os.date('  %b %d, %Y  %H:%M', task.stamp))
                    if im.SmallButton('Restore') then
                        ui.reveal = tasks.recover(cfg, task, false, now).id
                        changed = true
                    end
                    im.SameLine()
                    if im.SmallButton('Repeat') then
                        ui.reveal = tasks.recover(cfg, task, true, now).id
                        changed = true
                    end
                    im.SameLine()
                    if im.SmallButton('Forget') then table.remove(cfg.history,i); changed = true end
                else
                    local status = task.parked and 'Until midnight' or (task.done and 'Completed'
                        or (ui.hidden[task.id] and 'Waiting' or 'Open'))
                    im.TextColored(cfg.colors.muted, '#' .. task.id .. '   ' .. status)
                    if task.ringing or task.matched then
                        if im.SmallButton(task.matched and 'Acknowledge' or 'Silence') then
                            tasks.acknowledge(cfg, task, ui.now)
                            changed = true
                        end
                        im.SameLine()
                    end
                    if not task.parked then
                        if im.SmallButton('Edit') then
                            cfg.visible, cfg.collapsed, ui.journal[1] = true, false, false
                            edit(ui, task)
                            changed = true
                        end
                        im.SameLine()
                    end
                    if im.SmallButton(task.done and 'Restore' or 'Complete') then
                        tasks.setDone(cfg, task, not task.done, ui.now)
                        changed = true
                    end
                    im.SameLine()
                    if im.SmallButton('Delete') then tasks.remove(cfg,task.id); changed = true end
                end
                im.PopID()
                if changed then save(); break end
            end
        end
        if not found then im.TextUnformatted('No matching entries.') end
    end
    im.EndChild()
end

function hud.history(ui, cfg, save, now)
    ui.searching = false
    if not ui.journal[1] then ui.confirmClear, ui.newLimit = false, nil; return end
    im.SetNextWindowSize({440, 420}, ImGuiCond_FirstUseEver)
    if im.Begin('VanaList  /  History###vanalist_history', ui.journal, ImGuiWindowFlags_NoSavedSettings) then
        im.SetNextItemWidth(-1)
        im.InputTextWithHint('##search', 'Search tasks and categories...', ui.query, 128, 0)
        ui.searching = im.IsItemActive()
        if im.BeginTabBar('##journal') then
            if im.BeginTabItem('History') then
                local limit = {ui.newLimit or cfg.retention}
                im.SetNextItemWidth(145)
                if im.SliderInt('Keep entries', limit, 1, 500, '%d', ImGuiSliderFlags_AlwaysClamp) then
                    ui.newLimit = limit[1]
                end
                if ui.newLimit then
                    im.TextUnformatted(('Keep %d most recent entries?'):format(ui.newLimit))
                    if im.SmallButton('Apply limit') then
                        cfg.retention, ui.newLimit = ui.newLimit, nil
                        tasks.trim(cfg)
                        save()
                    end
                    im.SameLine()
                    if im.SmallButton('Cancel limit') then ui.newLimit = nil end
                end
                if ui.confirmClear then
                    if im.SmallButton('Confirm clear history') then
                        cfg.history, ui.confirmClear = T{}, false
                        save()
                    end
                    im.SameLine()
                    if im.SmallButton('Cancel clear') then ui.confirmClear = false end
                else
                    if im.SmallButton('Clear history') then ui.confirmClear = true end
                end
                journalRows(ui, cfg, save, now, true)
                im.EndTabItem()
            end
            if im.BeginTabItem('All tasks') then
                journalRows(ui, cfg, save, now, false)
                im.EndTabItem()
            end
            im.EndTabBar()
        end
    end
    im.End()
end

return hud
