-- Run from the project root with LuaJIT. No game installation required.
dofile('tests/context.lua')
dofile('tests/reminders.lua')
dofile('tests/alarms.lua')
dofile('tests/tracking.lua')
local tasks = require('tasks')
assert(tasks.duration('1D 2h 3m4s') == 93784)
assert(tasks.duration('365d') == 31536000)
for _, bad in ipairs({ '', '0s', '-1m', '1.5h', '5', '1s junk', '366d' }) do
    assert(not tasks.duration(bad), bad)
end
assert(tasks.remaining(360001) == '100:00:01')
assert(tasks.remaining(0) == 'Due')
local list = { next_id = 1, tasks = {}, group_done = true }
local function add(title)
    return assert(tasks.put(list, nil, title, 20, true, false, 100))
end
assert(not tasks.put(list, nil, '    ', nil, true, false, 100))
local a, b, c = add('A'), add('B'), add('C')
a.done = true
local rows, open = tasks.view(list)
assert(open == 2 and rows[3] == a and list.tasks[1] == a)
assert(not tasks.move(list, b.id, a.id))
assert(tasks.move(list, b.id, c.id) and list.tasks[3] == b)
assert(tasks.put(list, c.id, '  Different  ', nil, false, true, 116))
assert(c.due == 120 and c.title == 'Different')
tasks.put(list, b.id, 'B', 0, true, false, 119)
local count = 0
local function notify(t) count = count + 1; assert(t == c) end
assert(not tasks.expire(list, 119, notify))
assert(tasks.expire(list, 120, notify))
assert(not tasks.expire(list, 150, notify) and count == 1)
tasks.put(list, c.id, 'Restart', 10, false, true, 150)
assert(tasks.expire(list, 9999, notify) and count == 2)
assert(tasks.clearDone(list) == 1 and add('D').id == 4)

local quick = { next_id = 1, tasks = {} }
local function quickAdd(text, seconds)
    return tasks.put(quick, nil, text, seconds, false, false, 100)
end
for _, text in ipairs({ 'Check @0s', 'Check @366d', '@5m', 'Check @1m @2s', 'Check @1m30' }) do
    assert(not quickAdd(text), text)
end
assert(not quickAdd('Check @1h', 60) and quick.next_id == 1)
for _, text in ipairs({ 'Mail test@example.com', 'Ask @friend', 'Check @1h later', 'Meet@5m' }) do
    local item = assert(quickAdd(text))
    assert(item.title == text and item.due == 0)
end
local item = assert(quickAdd('  Ask @friend   @1D2h3M4s  '))
assert(item.title == 'Ask @friend' and item.due == 93884)
assert(tasks.put(quick, item.id, 'Updated @5m', nil, false, false, 200))
assert(item.title == 'Updated' and item.due == 500)

-- Run the real entry point and callbacks against a scripted ImGui host.
local function noop() end
local function yes() return true end
local now, sounds, saves, messages = 1000, 0, 0, {}
os.time = function() return math.floor(now) end
package.loaded.socket = { gettime = function() return now end }
local cfg, switch
local events = {}
addon = { path = 'mock' }
ashita = {
    events = { register = function(name, _, callback) events[name] = callback end },
    misc = { play_sound = function() sounds = sounds + 1 end },
}
T = function(t) return t end
package.loaded.common = {}
local settings = {
    logged_in = true,
    load = function(defaults) cfg = defaults; return cfg end,
    register = function(_, _, callback) switch = callback end,
    save = function() saves = saves + 1 end,
}
package.loaded.settings = settings
package.loaded.chat = {
    header = function() return { append = function(_, msg) return msg end } end,
    message = function(msg) return msg end,
}
local report = print
print = function(msg) table.insert(messages, msg) end

local labelX, cursorX, top, headerWidth
local infoText = {}
local frame, item, id, captures, depth = {}, '', nil, 0, 0
local function push() depth = depth + 1 end
local function pop(n) depth = depth - (n or 1); assert(depth >= 0) end
local function point() return 0, 0 end
ImGuiKey_Enter, ImGuiKey_KeypadEnter = 525, 627
local ioState = { MouseDrawCursor = false }
ImGuiHoveredFlags_ChildWindows = 1
local draw = {}
function draw:AddRect(a,b,color,radius,flags,thickness)
    assert(a[1]==5 and b[1]==200 and radius==4 and flags==0 and thickness==1)
    frame.edges = frame.edges or {}
    frame.edges[item] = color
end
function draw:AddLine(a, b, color, thickness)
    if a[2] == b[2] then
        assert(thickness == 2 and color[4] >= 0.5)
        frame.divider = true
    else
        frame.strokes = (frame.strokes or 0) + 1
    end
end
function draw:PushClipRect(a, b, intersect)
    assert(intersect and b[2] - a[2] == 20)
    frame.clip = { a[1], b[1] }
    push()
end
function draw:PopClipRect() pop() end
function draw:AddRectFilled(a, b, color, radius)
    assert(b[2] - a[2] == 20 and radius == 4)
    if color == cfg.colors.counter_fill then
        frame.fill = frame.clip[2] - a[1]
        return
    elseif color ~= cfg.colors.elapsed and color ~= cfg.colors.remaining then
        frame.flash = true
        return
    end
    frame.bar = b[1] - a[1]
    if color == cfg.colors.elapsed then
        assert(frame.clip[1] == a[1])
        frame.sweep = frame.clip[2] - a[1]
    else
        assert(color == cfg.colors.remaining and frame.clip[2] == b[1])
        frame.remaining = b[1] - frame.clip[1]
    end
end
ImGuiColorEditFlags_AlphaBar, ImGuiColorEditFlags_NoAlpha = 65536, 2
ImGuiColorEditFlags_NoPicker, ImGuiColorEditFlags_NoSmallPreview = 4, 16
ImGuiColorEditFlags_NoSidePreview, ImGuiColorEditFlags_NoLabel = 256, 128
local picker
local font = { IsGlyphInFont = function(_, code) return code == 0x2713 and frame.glyph end }
local im = {
    GetWindowDrawList = function() return draw end,
    GetItemRectMin = function() return 5, 10 end, GetItemRectMax = function() return 200, 30 end,
    GetColorU32 = function(c) return c end,
    GetIO = function() return ioState end,
    IsWindowHovered = function(flags)
        assert(flags == ImGuiHoveredFlags_ChildWindows)
        return frame.hovered
    end,
    Begin = yes, End = noop, BeginChild = yes, EndChild = noop,
    BeginTabBar = yes, BeginTabItem = yes, EndTabBar = noop, EndTabItem = noop,
    PushTextWrapPos = push, PopTextWrapPos = pop,
    PushStyleColor = push, PopStyleColor = pop, PushStyleVar = push, PopStyleVar = pop,
    PushID = function(key) id = key; push() end, PopID = function() id = nil; pop() end,
    PushClipRect = push, PopClipRect = pop, PushFont = push, PopFont = pop, GetFont = function() return font end,
    SetNextWindowPos = function(pos, _, pivot) top = pos[2] - pivot[2] * (frame.height or 100) end,
    GetWindowPos = function() return 30, top end,
    GetWindowHeight = function() return frame.height or 100 end,
    SetWindowPos = function(pos) top = pos[2] end,
    BeginCombo = yes, Selectable = function(label)
        if label:match('%[%d+%]$') then frame.suggestion = label end
        return frame.direction == label
    end, EndCombo = noop,
    SetNextWindowSize = noop, SetNextWindowSizeConstraints = noop,
    GetFrameHeight = function() return 20 end, GetContentRegionAvail = function() return frame.width or 300, 200 end,
    GetTextLineHeight = function() return 14 end, GetFontSize = function() return 14 end,
    GetCursorScreenPos = point, SetCursorScreenPos = function(pos) cursorX = pos[1] end, Dummy = noop, GetScrollY = point,
    GetMousePos = function() return 5, frame.y or 0 end, CalcTextSize = function(s) return #s * 7, 14 end,
    SetScrollHereY = noop, AlignTextToFramePadding = noop, SameLine = function(_, gap)
        if frame.lastCaption == 'Progress' then frame.progressGap = gap end
    end, Separator = noop,
    SetNextItemWidth = noop, TextUnformatted = function(text)
        if frame.captions then table.insert(frame.captions, text); frame.lastCaption = text end
        if frame.collect then table.insert(infoText, text) end
        if text == 'Buy oils' then labelX = cursorX end
    end, TextColored = function(c, t)
        if frame.timerId and frame.timerId==id then frame.timerText=t end
        if t=='Match' or t=='No match' then frame.preview=t end
        if t == '\226\156\147' then frame.tick = c[2] > c[1] end
    end, SetKeyboardFocusHere = noop,
    Checkbox = function(label, value)
        if frame.toggle == label then value[1] = not value[1]; return true end
    end, SliderFloat = noop, SliderInt = function(label, value)
        if frame.delay and label == 'Clear after' then value[1] = frame.delay; return true end
    end, ColorEdit4 = noop,
    BeginGroup = push, EndGroup = pop,
    OpenPopup = function() picker = id end,
    BeginPopup = function() return picker == id end,
    ColorButton = function(label, color)
        if label == '##preview' then return frame.openColor == id end
        frame[label] = color
        return frame.swatch == label
    end,
    ColorPicker4 = function(_, color)
        if frame.paint then
            for i = 1, 4 do color[i] = frame.paint[i] end
            return true
        end
    end,
    IsItemClicked = function(button) return button == 1 and frame.right and id == frame.id end,
    IsItemHovered = noop, IsAnyItemActive = noop, IsMouseDown = function() return frame.drag end,
    IsMouseDragging = function() return frame.drag end,
    Button = function(label, size)
        if label:find('###handle') then
            headerWidth = size[1]
            if frame.width == 211 then assert(label == 'VanaList###handle') end
        end
        item = label
        return label == frame.click and (not frame.id or id == frame.id)
    end,
    SmallButton = function(label) return frame.small == label and id == frame.id end, BeginPopupContextItem = function() return frame.menu and id == frame.id end,
    MenuItem = function(label)
        if label:find('^Restart timer') then frame.restartLabel=label end
        return frame.menu == label
    end, EndPopup = noop,
    InputTextWithHint = function(label, hint, buf)
        if label == '##title' then assert(hint == 'Add a task...' or hint == 'Edit task') end
        item = label
        frame.lastCaption = nil
        if frame[label] then buf[1] = frame[label] end
        if label == '##title' then frame.draft = buf[1] end
        return frame.enter == label
    end,
    IsKeyDown = function(code) return frame.held == code end,
    IsKeyPressed = function() return frame.escape end,
    IsItemActive = function() return (frame.move and item:find('###handle')) or (frame.drag and id == frame.id and item == '::') or item == frame.typing end,
    SetNextFrameWantCaptureKeyboard = function() captures = captures + 1 end,
}
package.loaded.imgui = im
for _, name in ipairs({ 'NoDecoration', 'NoMove', 'NoSavedSettings', 'NoFocusOnAppearing', 'AlwaysAutoResize', 'NoNav' }) do
    _G['ImGuiWindowFlags_' .. name] = 0
end
dofile('vanalist.lua')
events.load()
local function render(action)
    frame = action or {}
    events.d3d_present()
    assert(depth == 0)
end
local function command(text)
    local e = { command = text }
    events.command(e)
    return e.blocked
end
local function key(code, down)
    local e = { key = code, down = down }
    events.key_data(e)
    return e.blocked
end
local ffi = require('ffi')
local function poll(code, down, size)
    local keys = ffi.new('uint8_t[256]')
    keys[code] = down and 128 or 0
    keys[0x20] = 128
    events.key_state({data_raw = keys, size = size or 256})
    assert(keys[0x20] == 128)
    return keys[code]
end
render()
assert(poll(0x1C, true) == 128 and poll(0x9C, true) == 128)
assert(not key(0x1C, true) and not key(0x1C, false))
render({})
assert(frame.edges['##title'][2] > cfg.colors.background[2])
render({ typing = '##title', ['##title'] = 'cancel' })
assert(frame.edges['##title'] == cfg.colors.accent)
render({ escape = true })
assert(captures == 1 and #cfg.tasks == 0)
render({ typing = '##title' })
assert(not key(0x20, true) and key(0x1C, true))
assert(poll(0x1C, true) == 0)
render({ ['##title'] = 'Buy oils', enter = '##title', hovered = true })
assert(ioState.MouseDrawCursor)
render({ hovered = true })
assert(ioState.MouseDrawCursor)
assert(poll(0x1C, true) == 0)
assert(key(0x1C, false) and not key(0x1C, true))
assert(poll(0x1C, true) == 128)
render({ id = 'task1', right = true })
assert(ioState.MouseDrawCursor)
render({ id = 'task1', menu = 'open' })
assert(ioState.MouseDrawCursor)
render({ id = 'task1', menu = 'open' })
assert(ioState.MouseDrawCursor)
assert(not key(0x1C, false))
render()
assert(not ioState.MouseDrawCursor)
render({ hovered = true })
assert(not ioState.MouseDrawCursor)
assert(labelX == 6 + 4 * 7) -- left inset, three marker characters and a space
render({ click = '+##timer', ['##title'] = 'Dynamis' })
render({ typing = '##duration' })
assert(frame.edges['##duration'] == cfg.colors.accent and frame.edges['##title'] ~= cfg.colors.accent)
ioState.MouseDrawCursor = true -- Another addon enabled it first.
render({ ['##duration'] = '2h', enter = '##duration', hovered = true })
assert(poll(0x9C, true, 128) == 128)
assert(poll(0x9C, true) == 0 and key(0x9C, true))
render()
assert(poll(0x9C, true) == 0)
assert(key(0x9C, false) and poll(0x9C, false) == 0)
assert(poll(0x9C, true) == 128)
render()
assert(ioState.MouseDrawCursor)
ioState.MouseDrawCursor = false
assert(not key(0x9C, true) and not key(0x9C, false))
assert(#cfg.tasks == 2 and cfg.tasks[2].due == 8200)
render({ id = 'task2', menu = 'Edit / timer' })
assert(ioState.MouseDrawCursor)
render({ ['##title'] = 'Check gardening', click = 'Save' })
assert(cfg.tasks[2].due == 8200 and cfg.tasks[2].title == 'Check gardening')
render({ drag = true, id = 'task2' })
render({ y = 1 })
assert(cfg.tasks[1].id == 2)
render({ click = '##task', id = 'task1' })
assert(cfg.auto_clear and cfg.clear_delay == 30)
assert(cfg.tasks[2].done and cfg.tasks[2].clear_at == now + 30)
assert(frame.strokes == 2 and frame.bar == 300 and not frame.sweep)
render({ glyph = true })
assert(frame.tick and not frame.strokes and not frame.divider)
cfg.group_done = false
render()
assert(not frame.divider)
cfg.group_done = true
assert(labelX == 6 + 4 * 7)
render({ menu = 'Restore', id = 'task1' })
assert(not cfg.tasks[2].done and not cfg.tasks[2].clear_at)
render({ click = '##task', id = 'task1' })
render({ click = '##task', id = 'task1' })
assert(#cfg.tasks == 1)
render({ click = 'Info', collect = true })
assert(not table.concat(infoText, ' '):find('@6m30s'))
render({ click = 'Options', width = 211 })
render({ click = 'Info', width = 211, collect = true })
assert(headerWidth == 211 - (7 * 7 + 12) - (5 * 7 + 12) - 20 - 18)
local reference = table.concat(infoText, ' ')
assert(reference:find('@6m30s') and reference:find('365 days') and reference:find('/todo list'))
infoText = {}
render({ click = 'Info', collect = true })
assert(not table.concat(infoText, ' '):find('@6m30s'))
render({click='Options'})
assert(not command('/other') and command('/vl settings'))
render()
assert(not cfg.grow_up and top == 160)
local function matches(a, b)
    for i = 1, 4 do if a[i] ~= b[i] then return false end end
    return true
end
local painted = { 0.25, 0.35, 0.45, 0.55 }
local defaults = require('hud').defaultColors()
local accent = cfg.colors.accent
for _, key in ipairs({ 'task_bg', 'remaining', 'elapsed', 'divider', 'text' }) do
    painted[4] = key == 'text' and 1 or 0.55
    render({ openColor = key, paint = painted })
    assert(matches(frame.Current, painted) and matches(frame.Original, defaults[key]))
    picker = nil
    render({ openColor = key, swatch = 'Default' })
    assert(matches(cfg.colors[key], defaults[key]) and matches(frame.Original, painted))
    render({ swatch = 'Original' })
    assert(matches(cfg.colors[key], painted) and matches(frame.Default, defaults[key]))
    render({ swatch = 'Default' })
    assert(matches(cfg.colors[key], defaults[key]) and cfg.colors.accent == accent)
    picker = nil
end
render({ direction = 'Up' })
assert(cfg.grow_up and cfg.y == 260)
render()
assert(top == 160)
render({ height = 140 })
assert(top == 120)
render({ height = 140, move = true, y = 125 })
render({ height = 140, move = true, y = 185 })
render({ height = 140 })
assert(top == 180 and cfg.y == 320)
command('/todo resetpos')
render({ height = 100 })
assert(top == 200 and cfg.y == 300)
render({ height = 100, direction = 'Down' })
command('/todo resetpos')
render({ direction = 'Up' })
command('/todo collapse')
render({ height = 40 })
assert(top == 220)
command('/todo expand')
render({ height = 300 })
assert(top == 0 and cfg.y == 260)
render({ height = 140, direction = 'Down' })
assert(not cfg.grow_up and cfg.y == 120)
render({ height = 180 })
assert(top == 120)
command('/todo resetpos')
assert(cfg.y == 160)
-- The HUD timer is silent by default. Opting in only affects new timers.
assert(cfg.chat == false and cfg.sound == false)
assert(cfg.tasks[1].chat == false and cfg.tasks[1].sound == false)
cfg.chat, cfg.sound = true, true
assert(command('/todo add First --timer 30s'))
assert(command('/todo add Second --timer 1h 20m'))
assert(command('/todo add Invalid --timer 0s'))
assert(#cfg.tasks == 3 and cfg.tasks[3].due == 5800)
command('/todo hide')
now = 1030
render()
assert(sounds == 1 and messages[#messages] == 'Due: First')
now = 1040
render()
assert(sounds == 1)
command('/todo done 3')
assert(tasks.find(cfg, 3).clear_at == now + 30)
command('/todo clear completed')
assert(#cfg.tasks == 2)
local previous = cfg
cfg = { tasks = {}, next_id = 1, visible = false, chat = false, sound = false }
switch(cfg)
command('/vanalist add Personal')
assert(#cfg.tasks == 1 and #previous.tasks == 2)
settings.logged_in = false
command('/todo delete 1')
assert(#cfg.tasks == 1)
settings.logged_in = true
switch(previous)
now = 9000
render()
assert(sounds == 2 and previous.tasks[1].notified and messages[#messages] == 'Due: Second')
command('/todo show')
render({ ['##title'] = 'Hide test', enter = '##title', hovered = true })
assert(ioState.MouseDrawCursor)
command('/todo hide')
render()
assert(not ioState.MouseDrawCursor)
command('/todo show')
render({ ['##title'] = 'Switch test', enter = '##title', hovered = true })
assert(ioState.MouseDrawCursor)
switch(previous)
assert(not ioState.MouseDrawCursor)
render({ ['##title'] = 'Unload test', enter = '##title', hovered = true })
assert(ioState.MouseDrawCursor)
local function windows(lp)
    local e = { wparam = 13, lparam = lp }
    events.key(e)
    return e.blocked
end
local count = #previous.tasks
render() -- Leave the previous submission frame.
assert(not windows(0))
render({ typing = '##title', ['##title'] = 'Numpad' })
assert(windows(0x01000000))
assert(key(0x9C, true))
poll(0x9C, false)
render({ held = ImGuiKey_KeypadEnter })
render({ held = ImGuiKey_KeypadEnter })
assert(poll(0x9C, true) == 0 and windows(0x41000000))
assert(windows(0xC1000000) and key(0x9C, false))
render()
assert(#previous.tasks == count + 1 and previous.tasks[count+1].title == 'Numpad')
assert(not windows(0x01000000) and poll(0x9C, true) == 128)
render({ typing = '##title', ['##title'] = 'Main' })
assert(windows(0))
render({ enter = '##title', held = ImGuiKey_Enter })
render({ held = ImGuiKey_Enter })
assert(poll(0x1C, true) == 0 and key(0x1C, true))
assert(windows(0xC0000000) and key(0x1C, false))
render()
assert(#previous.tasks == count + 2)
command('/todo inputdebug')
assert(messages[#messages]:find('windows=3'))
render({ ['##title'] = 'check for respawns @6m30s', enter = '##title', hovered = true })
local respawn = previous.tasks[#previous.tasks]
assert(respawn.title == 'check for respawns' and respawn.due == now + 390)
assert(command('/todo add Fish @15s'))
local fish = previous.tasks[#previous.tasks]
assert(fish.title == 'Fish' and fish.due == now + 15)
command('/todo add Conflict @2m --timer 5m')
assert(previous.tasks[#previous.tasks] == fish)
-- Keep works even when the deadline passes with the popup open.
cfg = previous
switch(cfg)
now = now + 0.25
local key = 'task' .. fish.id
render({ menu = 'Complete', id = key })
assert(fish.clear_at == now + 30)
now = now + 7.5
render({ width = 400 })
assert(frame.bar == 400 and frame.sweep == 100 and frame.remaining == 300)
now = now + 7.5
render()
assert(frame.bar == 300 and frame.sweep == 150 and frame.remaining == 150)
now = now + 15
render({ menu = 'open', id = key })
assert(frame.sweep == frame.bar and frame.bar == 300)
assert(tasks.find(cfg, fish.id) == fish)
render({ menu = 'Keep completed', id = key })
assert(fish.done and not fish.clear_at and not frame.bar)
command('/todo done ' .. fish.id)
assert(not fish.clear_at)
switch(cfg)
render()
assert(tasks.find(cfg, fish.id) == fish)
command('/todo settings')
render({ delay = 5 })
assert(cfg.clear_delay == 5)
command('/todo restore ' .. fish.id)
command('/todo done ' .. fish.id)
assert(fish.clear_at == now + 5)
render({ toggle = 'Auto-clear completed tasks' })
assert(not cfg.auto_clear and not fish.clear_at)
command('/todo restore ' .. fish.id)
command('/todo done ' .. fish.id)
assert(fish.done and not fish.clear_at)
render({ toggle = 'Auto-clear completed tasks' })
assert(cfg.auto_clear and not fish.clear_at)
command('/todo done ' .. respawn.id)
command('/todo hide')
switch(cfg)
now = now + 4.99
render()
assert(tasks.find(cfg, respawn.id))
now = now + 0.02
render()
assert(not tasks.find(cfg, respawn.id) and tasks.find(cfg, fish.id))
events.unload()
assert(not ioState.MouseDrawCursor)
assert(saves > 0)
command('/todo show')
render({click='+##timer', ['##title']='Night shift', direction='Night   @night   18:00-06:00'})
render({click='Add'})
local night = cfg.tasks[#cfg.tasks]
render({click='+##timer', ['##title']='Extended shift', direction='Dusk to dawn   @dusktodawn   17:00-07:00'})
render({click='Add'})
local extended = cfg.tasks[#cfg.tasks]
assert(extended.startVT==2448 and extended.endVT==1008 and extended.suffix==' @dusktodawn')
assert(night.startVT==2592 and night.endVT==864 and night.suffix==' @night')
command('/todo add Farm silk #Weaving 0/12')
local silk = cfg.tasks[#cfg.tasks]
command('/todo progress ' .. silk.id .. ' 7')
render({id = 'task' .. silk.id, menu = 'Increase progress'})
assert(silk.progress == 8 and silk.category == 'Weaving')
command('/todo done ' .. silk.id)
command('/todo history')
render({['##search'] = 'weaving', id = 'entry1', small = 'Repeat'})
local fresh = cfg.tasks[#cfg.tasks]
assert(fresh.id ~= silk.id and fresh.progress == 0 and fresh.category == 'Weaving')
render({id='entry1', small='Restore'})
assert(not silk.done and silk.progress == 8)
command('/todo delete ' .. fresh.id)
command('/todo undo')
assert(tasks.find(cfg,fresh.id))
local counter = tasks.find(cfg, fresh.id)
local clickCounter = {click = '##task', id = 'task' .. counter.id}
local historyCount = #cfg.history
for n = 1, counter.goal do
    render(clickCounter)
    assert(frame.fill == 300 * n / counter.goal)
    assert(counter.progress == n and not counter.done and not counter.clear_at)
    assert(#cfg.history == historyCount)
end
render(clickCounter)
assert(counter.done and counter.progress == counter.goal and counter.clear_at)
assert(cfg.history[1].id == counter.id and cfg.history[1].progress == counter.goal)
render(clickCounter)
assert(not tasks.find(cfg, counter.id))
render({id = 'task' .. silk.id, menu = 'Complete'})
assert(silk.done and silk.progress == 8)
render({click = '##task', id = 'task' .. silk.id})
assert(not tasks.find(cfg, silk.id))
command('/todo history')
-- Exercise the actual editor, packet callback, batched save and completion path.
render({click='+##timer', ['##title']='Practice', toggle='Enabled'})
render({toggle='Auto-increment', width=400, captions={}})
local fields='Task,Shortcut,Timer,Notify,Schedule,Counter,Progress,Event,Monster,Credit,At goal'
assert(table.concat(frame.captions,','):find(fields,1,true))
assert(frame.progressGap == 12)
render({width=260, captions={}})
assert(frame.progressGap == 12 and table.concat(frame.captions,','):find('Counter,Tracking,Progress',1,true))
render({width=211, captions={}})
assert(not frame.progressGap and table.concat(frame.captions,','):find(fields,1,true))
render({direction='Synthesis attempt', ['##progress']='0/2'})
render({toggle='Complete task',click='Add'})
local practice=cfg.tasks[#cfg.tasks]
assert(practice.tracker=='synth' and practice.goal==2 and practice.autoFinish)
local oldCore=AshitaCore
AshitaCore={GetMemoryManager=function() return {
    GetInventory=function() return {GetContainerCountMax=function() return 0 end} end,
    GetParty=function() return {GetMemberTargetIndex=function() return 9 end} end,
    GetPlayer=function() return nil end, GetEntity=function() return nil end,
} end}
local anim={id=0x030,data=string.rep(string.char(0),8)..string.char(9,0,0,0,2,0,0,0)}
local savesBefore=saves
events.packet_in(anim)
events.packet_in(anim)
render()
assert(practice.progress==1 and frame.fill==150 and frame.flash and saves==savesBefore+1)
render({id='task'..practice.id,menu='Pause tracking'})
now=now+3
events.packet_in(anim)
render()
assert(practice.progress==1 and practice.paused)
render({id='task'..practice.id,menu='Resume tracking'})
render({id='task'..practice.id,menu='Edit / timer'})
events.packet_in(anim)
render({click='Save'})
assert(practice.done and practice.progress==2 and practice.clear_at and cfg.history[1].tracker=='synth')
local again=tasks.recover(cfg,cfg.history[1],true,now)
assert(again.progress==0 and again.autoFinish and again.tracker=='synth')
AshitaCore.GetResourceManager=function() return {
    GetItemById=function(_,id)
        if id==123 then return {Id=id,Name={'Silk Thread'}} end
        if id==200 then return {Id=id,Name={'Gun of Trials'}} end
    end
} end
local countBefore=#cfg.tasks
render({click='+##timer', ['##title']='Find silk', toggle='Enabled'})
render({toggle='Auto-increment', direction='Item obtained', ['##progress']='0/8', ['##subject']='silk th'})
render({click='Add',captions={}})
assert(table.concat(frame.captions,','):find('Event,Item,Quantity,At goal',1,true))
assert(#cfg.tasks==countBefore)
render({direction='Silk Thread  [123]'})
render({click='Add'})
local picked=cfg.tasks[#cfg.tasks]
assert(#cfg.tasks==countBefore+1 and picked.subject=='123' and picked.tracker=='obtain')
-- Main-input shorthand shares the picker but must preserve the rest of the draft.
for _,case in ipairs({
    {'wsp','Gun','Gun of Trials  [200]','200'},
    {'CRAFT','silK_th','Silk Thread  [123]','123'},
    {'obtain','12','Silk Thread  [123]','123'},
}) do
    local before=#cfg.tasks
    local prefix='Trials 0/300 @'..case[1]..':'
    render({['##title']=prefix..case[2],typing='##title'})
    assert(frame.suggestion==case[3])
    render({direction=case[3]})
    render({})
    assert(frame.draft==prefix..case[4]..' ' and not frame.suggestion and #cfg.tasks==before)
    render({enter='##title'})
    local saved=cfg.tasks[#cfg.tasks]
    assert(#cfg.tasks==before+1 and saved.title=='Trials' and saved.goal==300)
    assert(saved.tracker==case[1]:lower() and saved.subject==case[4])
end
for _,text in ipairs({'@kill:Gun','Look@wsp:Gun','@wsp:Gun ','@wsp:Gun @complete','@wsp:','@synth:Gun'}) do
    render({['##title']=text,typing='##title'})
    assert(not frame.suggestion and frame.draft==text)
end
AshitaCore=oldCore
-- Exercise both input paths and the actual reminder menu with the HUD hidden.
render({escape=true,typing='##title'})
render({click='+##timer',['##title']='Break',toggle='Repeat'})
render({['##duration']='5s',toggle='Sound',click='Add'})
local reminder=cfg.tasks[#cfg.tasks]
assert(reminder.title=='Break' and reminder.recurring and reminder.duration==5)
local reminderKey='task'..reminder.id
render({id=reminderKey,menu='Pause reminders'})
assert(reminder.remindersPaused)
render({id=reminderKey,menu='Resume reminders'})
assert(not reminder.remindersPaused)
render({id=reminderKey,menu='Edit / timer'})
render({click='Save'})
assert(reminder.recurring and reminder.duration==5)
render({id=reminderKey,menu='Complete'})
assert(reminder.done)
cfg.chat,cfg.sound=false,false
assert(command('/vl add Chime @5s @repeat @sound'))
local chime=cfg.tasks[#cfg.tasks]
assert(chime.recurring and chime.sound and not chime.chat and not cfg.sound)
local before=sounds
command('/vl hide')
-- Slash commands use os.time, while this harness supplies a synthetic frame clock.
chime.due=math.floor(now)+5
render()
now=now+5
render()
render()
assert(sounds==before+1)
now=now+5
render()
assert(sounds==before+2)
command('/vl show')
render({click='Clear',width=211,captions={}})
assert(table.concat(frame.captions,' '):find('Clear all '..#cfg.tasks..' tasks'))
local total = #cfg.tasks
render({click='Cancel'})
render({click='Confirm clear all'})
assert(total>0 and #cfg.tasks==total)
render({click='Clear'})
render({escape=true})
render({click='Confirm clear all'})
assert(#cfg.tasks==total)
render({click='Clear'})
command('/vl add Changed')
render({click='Confirm clear all'})
assert(#cfg.tasks==total+1)
command('/vl collapse')
render({click='Clear'})
render({click='Confirm clear all'})
assert(#cfg.tasks==0 and #cfg.history>0)
-- Repeating alarms wait for the click by default.
assert(cfg.wait_for_ack == true)
command('/vl show')
command('/vl expand')
render({['##title']='Event 0/3 @30s @repeat @alarm @chat',enter='##title'})
local alarm=cfg.tasks[#cfg.tasks]
local key='task'..alarm.id
assert(alarm.alarm and not alarm.sound and alarm.recurring)
local noise, lines = sounds, #messages
now=now+30
render()
assert(alarm.ringing and sounds==noise+1 and #messages==lines+1)
assert(alarm.due==math.floor(now))
now=now+10
render()
assert(sounds==noise+2 and #messages==lines+1)
render({click='##task',id=key})
assert(not alarm.ringing and not alarm.done and alarm.progress==0 and alarm.due==math.floor(now)+30)
now=now+10
render({click='##task',id=key})
assert(sounds==noise+2 and alarm.progress==1)
now=now+20
render()
assert(alarm.ringing and sounds==noise+3)
command('/vl history')
now=now+7
render({['##search']='Event',id='entry1',small='Silence'})
assert(not alarm.ringing and alarm.due==math.floor(now)+30)
command('/vl history')
render({click='Options'})
render({toggle='Wait for acknowledgement'})
assert(cfg.wait_for_ack==false)
render({click='Options'})
now=now+30
render()
local fixedDeadline=math.floor(now)+30
assert(alarm.ringing and alarm.due==fixedDeadline)
now=now+7
render({click='##task',id=key})
assert(not alarm.ringing and alarm.due==fixedDeadline)
render({id=key,menu='Complete'})
assert(alarm.done and not alarm.ringing)
render({click='+##timer',['##title']='Alarm test',['##duration']='3s',toggle='Sound'})
render({toggle='Alarm',click='Add'})
local single=cfg.tasks[#cfg.tasks]
assert(single.alarm and not single.sound)
now=now+3
render()
assert(single.ringing)
local leftClick={click='##task',id='task'..single.id}
do
    local restart={id=leftClick.id,menu='Restart timer (00:00:03)',timerId=leftClick.id}
    render(restart)
    assert(not restart.restartLabel and single.ringing)
    render(leftClick)
    assert(not single.ringing and not single.done)
    now=now+4
    render()
    local before,noise=saves,sounds
    render(restart)
    assert(restart.restartLabel==restart.menu and restart.timerText=='00:00:03')
    assert(saves==before+1 and single.due==math.floor(now)+3 and not single.notified)
    render({id=leftClick.id,menu=restart.menu})
    assert(not frame.restartLabel and saves==before+1)
    now=now+3
    render()
    assert(single.ringing and sounds==noise+1)
    render(leftClick)
end
render(leftClick)
assert(single.done)
-- Timer audio defaults are optional and mutually exclusive.
assert(cfg.alarm == false and cfg.sound == false)
render({click='Options'})
render({toggle='Play chime'})
assert(cfg.sound and not cfg.alarm)
render({toggle='Play alarm'})
assert(cfg.alarm and not cfg.sound)
render({click='Options'})
local function newest() return cfg.tasks[#cfg.tasks] end
render({['##title']='Plain',enter='##title'})
assert(newest().title=='Plain' and not newest().alarm)
render({['##title']='Default @1m',enter='##title'})
local inherited = newest()
assert(inherited.alarm and not inherited.sound)
command('/vl add From command @midnight')
assert(newest().alarm and not newest().sound)
command('/vl add Once @2m @sound')
assert(newest().sound and not newest().alarm)
render({click='+##timer',['##title']='Silent',['##duration']='1m',toggle='Alarm'})
render({click='Add'})
assert(not newest().sound and not newest().alarm)
render({click='Options'})
render({toggle='Play chime'})
assert(cfg.sound and not cfg.alarm and inherited.alarm and not inherited.sound)
command('/vl add Override @2m @alarm')
assert(newest().alarm and not newest().sound)
render({toggle='Play chime'})
assert(not cfg.sound and not cfg.alarm)
render({toggle='Play alarm'})
render({toggle='Play alarm'})
assert(not cfg.alarm and not cfg.sound)
render({click='Options'})
local mixed = { tasks = {
    { id = 1, done = true }, -- legacy
    { id = 2, done = true, clear_at = now },
    { id = 3, done = true, clear_at = now },
    { id = 4, done = true, clear_at = now },
    { id = 5, done = true, clear_at = now + 10 },
} }
local changed, nextClear = tasks.clearExpired(mixed, now, nil, 2, 3)
assert(changed and nextClear == now and #mixed.tasks == 4)
changed, nextClear = tasks.clearExpired(mixed, now)
assert(changed and nextClear == now + 10 and #mixed.tasks == 2 and mixed.tasks[1].id == 1)
report('VanaList task, auto-clear, timer, command, HUD and character-switch tests passed.')
dofile('tests/listeners.lua')
do
    render({click='Clear'})
    render({click='Confirm clear all'})
    assert(#cfg.tasks==0)
    local parses,open,draft=0,false,''
    local manager = {
        ParseAutoTranslate=function(_,raw,brackets)
            assert(brackets)
            parses=parses+1
            return (raw:gsub('<city>','{Bastok}'))
        end,
        IsInputOpen=function() return open and 0x11 or 0 end,
        GetInputTextRaw=function() return draft end,
        SetInputText=function(_,s) draft=s end,
    }
    local party={GetMemberName=function() return 'Player' end}
    AshitaCore={GetChatManager=function() return manager end,
        GetMemoryManager=function() return {GetParty=function() return party end, GetPlayer=noop, GetEntity=noop} end}
    string.strip_colors=function(s) return s end
    string.strip_translate=function(s) return s end
    local function incoming(mode,body,sender,flags)
        local e=flags or {}
        sender=sender or 'Recruiter'
        e.id=0x017
        e.data=string.rep('\0',4)..string.char(mode,0,0,0)..sender..string.rep('\0',15-#sender)..body..'\0'
        events.packet_in(e)
    end
    local noise=sounds
    incoming(26,'eco <city>')
    assert(parses==0)
    render({click='+##timer',['##title']='Weekly',toggle='Listen for messages'})
    render({['##expression']='(eco | ecowarrior) & bastok & !full',toggle='Alarm'})
    render({['##sample']='Eco Warrior (Bastok)',enter='##sample',typing='##sample'})
    assert(#cfg.tasks==0 and sounds==noise and frame.preview=='Match')
    render({['##sample']='Bastok Eco-Warrior full'})
    assert(frame.preview=='No match')
    render({toggle='Repeat',click='Add'})
    local task=newest()
    assert(task.channel=='yell' and task.recurring and task.alarm)
    local key='task'..task.id
    incoming(1,'eco bastok')
    incoming(26,'eco bastok','Player')
    incoming(26,'eco bastok',nil,{injected=true})
    incoming(26,'eco bastok',nil,{blocked=true})
    assert(parses==0)
    incoming(26,'eco <city> full')
    render()
    assert(not task.matched)
    incoming(26,'Eco-Warrior <city> 3/18')
    incoming(26,'eco bastok','Another')
    render()
    assert(task.matched and task.ringing and sounds==noise+1)
    assert(not task.sender and not task.text)
    render({id=key,menu='Send Tell##Recruiter',captions={}})
    assert(table.concat(frame.captions):find('Eco%-Warrior {Bastok}'))
    render()
    open,draft=true,'/'
    render()
    assert(draft=='/tell Recruiter ')
    draft='draft'
    render({id=key,menu='Send Tell##Recruiter'})
    render()
    assert(draft=='draft')
    now=now+cfg.alarm_interval
    render()
    assert(sounds==noise+2)
    render({click='##task',id=key})
    assert(not task.matched and not task.done and not task.ringing)
    render({menu='Pause listening',id=key})
    now=now+12
    incoming(26,'eco bastok')
    render()
    assert(not task.matched and task.remindersPaused)
    render({menu='Resume listening',id=key})
    incoming(26,'eco bastok')
    render()
    assert(task.matched)
    render({menu='Edit / timer',id=key})
    render({click='Save',['##expression']='windurst',direction='Tell',toggle='Repeat'})
    assert(not task.matched and task.channel=='tell' and not task.recurring and task.alarm)
    incoming(3,'Windurst')
    render()
    assert(task.matched and task.ringing)
    switch(cfg)
    render()
    assert(task.matched and task.ringing)
    render({menu='Send Tell##Recruiter',id=key,captions={}})
    assert(not table.concat(frame.captions):find('Recruiter'))
    render({click='##task',id=key})
    assert(task.done and not task.ringing and not cfg.history[1].matched)
    command('/vl add Monitor @listen:"eco" @continuous @cooldown:5')
    local continuous=newest()
    assert(continuous.continuous and continuous.sound)
    noise=sounds
    for i,mode in ipairs({0,1,3,4,5,26,27}) do
        incoming(mode,'eco')
        render()
        assert(sounds==noise+i and not continuous.matched)
        now=now+1
        incoming(mode,'eco')
        render()
        assert(sounds==noise+i)
        now=now+4
    end
    incoming(26,'eco')
    switch(cfg)
    render()
    assert(sounds==noise+7)
    command('/vl add Shell @ls:"Bastok" @sound')
    incoming(27,'\0<city>')
    render()
    assert(newest().matched and not newest().ringing)
    render({click='##task',id='task'..newest().id})
    assert(newest().done)
    if jit.os=='Windows' then
        command('/vl add Japanese @say:"あ" @sound')
        incoming(0,'\130\160') -- Windows-932 for the hiragana character above
        render()
        assert(newest().matched)
    end
end
report('Chat expressions, auto-translate stub, listener HUD, cooldown, draft and alarm tests passed.')
dofile('tests/proposals.lua')()
do
    local wire=require('vlwire')
    local reply
    local manager={RaiseEvent=function(_,name,data)
        local id,status,body=wire.read({name=name,size=#data,data=data},wire.reply)
        assert(id=='example')
        reply={status,body}
    end}
    function string:totable()
        local result={}
        for i=1,#self do result[i]=self:byte(i) end
        return result
    end
    AshitaCore.GetPluginManager=function() return manager end
    local function request(verb,text)
        local raw='example\n'..verb..'\n'..text
        events.plugin_event({name=wire.request,data=raw,size=#raw})
        render()
        return unpack(reply)
    end
    local count=#cfg.tasks
    local status,body=request('preview','Recast @6m30s @alarm @repeat')
    assert(status=='ready' and #cfg.tasks==count)
    assert(request('edit',body:match('^[^\n]+'))=='edited')
    assert(frame.draft=='Recast' and #cfg.tasks==count)
    render({click='Add'})
    assert(newest().title=='Recast' and newest().duration==390 and newest().recurring and newest().alarm)
    status,body=request('preview','Weekly @yell:"eco & bastok" @alarm')
    assert(status=='ready' and request('edit',body:match('^[^\n]+'))=='edited')
    render({click='Cancel'})
    assert(#cfg.tasks==count+1)
end
report('VanaList v1 validation, batch commit, expiry, replay and editor tests passed.')
