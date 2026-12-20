addon.name = 'vanalist'
addon.author = 'Hexxys'
addon.version = '1.7.0'
addon.desc = 'A per-character task list with optional countdowns and reminders.'

require('common')
local ffi = require('ffi')
local bit = require('bit')
local gettime = require('socket').gettime
local settings = require('settings')
local chat = require('chat')
local tasks = require('tasks')
local commands = require('commands')
local visibility = require('visibility')
local hud = require('hud')
local items = require('itemlookup')
local tracking = require('tracking')
local listeners = require('listeners')
local proposals = require('proposals')

local cfg = settings.load(T{
    tasks = T{}, next_id = 1, history = T{}, retention = 100,
    x = 30, y = 160, visible = true, collapsed = false, locked = false,
    progress_fill = true, progress_flash = true,
    auto_clear = true, clear_delay = 30,
    grow_up = false, group_done = true, chat = false, sound = false, alarm = false, alarm_interval = 10, wait_for_ack = true, warning = 300,
    hide_while_zoning = true, hide_while_cutscene = true,
    hide_while_map = true, hide_while_chat = false,
    width = 330, rows = 7, scale = 1, opacity = 0.90, padding = 10,
    colors = hud.defaultColors(),
})

local ui = hud.new(settings.server_id)
listeners.watch(ui,cfg)
local tracker = tracking.new(cfg)
local lastTick
local function save()
    ui.rows, ui.nextClear, lastTick = nil, nil, nil
    listeners.watch(ui,cfg)
    tracking.watch(tracker, cfg)
    settings.save()
end

local function message(text)
    print(chat.header('VanaList'):append(chat.message(text)))
end

local function notify(task, event)
    if task.chat and event then message(event .. ': ' .. task.title) end
    if task.alarm or task.sound then ashita.misc.play_sound(addon.path .. '\\chime.wav') end
end

settings.register('settings', 'vanalist_settings', function(nextCfg)
    hud.releaseCursor(ui)
    cfg = nextCfg
    tracker = tracking.new(cfg)
    ui = hud.new(settings.server_id)
    listeners.watch(ui,cfg)
    lastTick = nil
end)

ashita.events.register('load', 'vanalist_load', function()
    visibility.InitPointers()
end)

ashita.events.register('command', 'vanalist_command', function(e)
    commands.handle(e, cfg, ui, save, message, settings.logged_in)
end)

-- Windows messages, buffered DirectInput and keyboard state can arrive in
-- different frames. A neutral poll must not cancel a buffered key-down.
local enter, keypadEnter = 0x1C, 0x9C
local function editing()
    return settings.logged_in and (ui.searching or (cfg.visible and not cfg.collapsed
        and (ui.typing or ui.enterSubmitted or ui.captureEnter or ui.pendingEnter)))
end

ashita.events.register('key', 'vanalist_return', function(e)
    if e.wparam ~= 0x0D then return end
    local code = bit.band(e.lparam, 0x01000000) ~= 0 and keypadEnter or enter
    local down = bit.band(e.lparam, 0x80000000) == 0
    local repeatPress = bit.band(e.lparam, 0x40000000) ~= 0
    if down and editing() then
        ui.windowsHeld[code] = true
        if ui.typing and not repeatPress then ui.pendingEnter = true end
    elseif down and not repeatPress then
        ui.windowsHeld[code] = nil
    end
    if ui.windowsHeld[code] then
        e.blocked = true
        if down then ui.trace.windows = ui.trace.windows + 1 end
        if not down then ui.windowsHeld[code] = nil end
    end
end)

ashita.events.register('key_data', 'vanalist_enter', function(e)
    local key = e.key
    if key ~= enter and key ~= keypadEnter then return end
    if e.down and (editing() or ui.windowsHeld[key]) then ui.dataHeld[key] = true end
    if ui.dataHeld[key] then
        e.blocked = true
        if e.down then
            ui.trace.buffer = ui.trace.buffer + 1
        else
            ui.dataHeld[key], ui.stateHeld[key] = nil, nil
            ui.enterSubmitted = false
        end
    end
end)

local function filterEnter(keys, size, key, focused)
    if key >= size then return end
    if keys[key] == 0 then
        ui.stateHeld[key] = nil
    elseif focused or ui.dataHeld[key] or ui.windowsHeld[key] or ui.stateHeld[key] then
        ui.stateHeld[key] = true
        keys[key] = 0
        ui.trace.poll = ui.trace.poll + 1
    end
end

ashita.events.register('key_state', 'vanalist_enter_state', function(e)
    local focused = editing()
    if not focused and not next(ui.dataHeld) and not next(ui.windowsHeld) and not next(ui.stateHeld) then return end
    if not e.size or not e.data_raw or e.data_raw == 0 then return end
    local keys = ffi.cast('uint8_t*', e.data_raw)
    if keys == nil then return end
    filterEnter(keys, e.size, enter, focused)
    filterEnter(keys, e.size, keypadEnter, focused)
end)

ashita.events.register('plugin_event', 'vanalist_proposals', function(e)
    if settings.logged_in then proposals.receive(ui,e) end
end)

ashita.events.register('packet_in', 'vanalist_tracking', function(e)
    local id = e.id
    if id == 0x017 and settings.logged_in and next(ui.activeChat) then
        listeners.receive(ui,e,gettime())
    elseif id == 0x00A or id == 0x00B or id == 0x01D then
        tracking.packet(tracker, e, gettime())
    elseif settings.logged_in and tracking.wants(tracker, id) then
        tracking.packet(tracker, e, gettime())
    end
end)

ashita.events.register('d3d_present', 'vanalist_frame', function()
    ui.enterSubmitted = false
    if not settings.logged_in then ui.ticking, lastTick = nil, nil; hud.releaseCursor(ui); return end
    items.step()
    ui.now = gettime()
    local now = math.floor(ui.now)
    if ui.reply then
        local reply = ui.reply
        if ui.now >= reply.expires then
            ui.reply = nil
        else
            local result = listeners.tell(reply.sender)
            if result then
                message(result)
                ui.reply = nil
            elseif not reply.prompted then
                message('Press / within 10 seconds to draft a Tell to '..reply.sender..'.')
                reply.prompted = true
            end
        end
    end
    proposals.flush(ui,cfg,save,now)
    if listeners.flush(ui,notify) then save() end
    if now ~= lastTick then
        if tasks.tick(cfg, now, nil, notify, ui) then save() end
        lastTick = now
    end
    if tracking.flush(tracker, cfg, ui, ui.now) then save() end
    if not visibility.ShouldHide(cfg) then
        hud.render(ui, cfg, save, now)
    else
        hud.release(ui, save)
    end
    hud.settings(ui, cfg, save)
    hud.history(ui, cfg, save, now)
    -- Let menu actions on the last frame take priority over expiry.
    if cfg.auto_clear and ui.now >= (ui.nextClear or 0) then
        local changed, deadline = tasks.clearExpired(cfg, ui.now, ui.contextId, ui.edit, ui.drag)
        if changed then save() end
        ui.nextClear = deadline
    end
end)

ashita.events.register('unload', 'vanalist_unload', function()
    hud.releaseCursor(ui)
    if settings.logged_in then tracking.flush(tracker, cfg, ui, gettime()) end
    save()
end)
