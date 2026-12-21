-- Local, creation-only interface. No model, game commands or task-list queries.
local wire = require('vlwire')
local syntax = require('vlsyntax')
local tasks = require('tasks')
local rules = require('rules')
local hud = require('hud')
local P = {}

local function summary(t)
    local parts = {}
    local function add(text) parts[#parts+1] = text end
    if t.category then add('#'..t.category) end
    if t.duration then add('Timer '..tasks.remaining(t.duration)) end
    if t.channel then
        local channels={ls='Linkshells',listen='All player chat',yell='Yell',shout='Shout',party='Party',say='Say',tell='Tell'}
        add('Channel '..(channels[t.channel] or t.channel))
        add('Match '..t.expression)
        add((t.sensitive and 'Case sensitive' or 'Ignore case')..' / '..(t.partial and 'Partial' or 'Whole words'))
        if t.continuous or t.recurring then add('Cooldown '..(t.cooldown or 10)..'s') end
    end
    if t.job then add('Job '..t.job) end
    if t.zone then add('Zone '..t.zone) end
    if t.only then add('Only while matching') end
    if t.daily then add('Reset completed at local midnight') end
    if t.startVT or t.moon or t.weekday then
        local calendar={midnight='00:00',night='18:00-06:00',dusktodawn='17:00-07:00',
            fullmoon='Full moon',newmoon='New moon'}
        for token in t.suffix:lower():gmatch('@([^%s]+)') do
            if calendar[token] or token:match('day$') or token:match('^%d.*vt$') then
                add('Vana time '..(calendar[token] or token:gsub('vt$','')))
            end
        end
    end
    if t.goal then
        add(('Count %d/%d'):format(t.progress,t.goal))
        for _,pair in ipairs(rules.events) do if pair[1]==t.tracker then add(pair[2]) end end
        if t.subject then add('Filter '..t.subject) end
        if t.tracker=='kill' then
            for _,pair in ipairs(rules.scopes) do if pair[1]==(t.credit or 'pet') then add(pair[2]) end end
        end
        if t.tracker=='craft' or t.tracker=='obtain' then add(t.countMode=='events' and 'Events' or 'Quantity') end
        if t.autoFinish then add('Complete at goal') end
    end
    if t.continuous then add('Continuous') elseif t.recurring then add(t.channel and 'Rearm after click' or 'Repeat') end
    if t.channel or t.duration or t.startVT or t.weekday or t.moon or t.job or t.zone then
        add(t.alarm and 'Alarm until clicked' or t.sound and 'Chime once' or 'Silent')
        if t.chat then add('Chat notice') end
    end
    return t.title..'\n'..(#parts>0 and table.concat(parts,'\n') or 'Standard task')
end

local function stage(cfg,rows,line,now)
    if #line>500 or line:find('%c') or line:match('^%s*/') or line:match('%s%-%-$') then
        return nil,'Use one task line of up to 500 bytes without commands.'
    end
    local t,err = tasks.put(rows,nil,line,nil,cfg.chat,cfg.sound,now,nil,cfg.alarm)
    if not t then return nil,err end
    -- Manual input accepts unknown suffixes as literal titles. Fail closed here.
    if t.title:find('[@#]') or t.title:find('%d+/%d+') or t.title:match('^%s*/') then
        return nil,'Unrecognized shortcut or misplaced counter. Check the shorthand.'
    end
    if t.zone and (t.zone:find('[@#]') or not t.zone:find('%S')) then return nil,'Check the zone name.' end
    if not (t.channel or t.duration or t.startVT or t.weekday or t.moon or t.job or t.zone)
        and (line:lower():find('%s@sound%f[%s%z]') or line:lower():find('%s@chat%f[%s%z]')) then
        return nil,'A notification needs a timer, calendar, context or listener.'
    end
    return t,summary(t)
end

local function scratch(cfg)
    return {tasks={},next_id=cfg.next_id}
end

function P.handle(cfg,ui,save,now,verb,body)
    if verb=='describe' then return 'syntax',syntax end
    local tickets = ui.tickets or {}
    ui.tickets = tickets
    local count = 0
    for key,v in pairs(tickets) do
        if now>=v.expires then tickets[key]=nil else count=count+1 end
    end
    if verb=='preview' then
        if count>=80 then return 'error','Too many pending previews. Cancel older ones or wait.' end
        local task,details = stage(cfg,scratch(cfg),body,now)
        if not task then return 'error',details end
        local key = wire.id()
        tickets[key]={line=body,expires=now+600,details=details}
        return 'ready',key..'\n'..details
    end
    if verb=='discard' then tickets[body]=nil; return 'discarded','' end
    if verb~='create' and verb~='edit' then return 'error','Unsupported action.' end
    local rows,seen = scratch(cfg),{}
    for key in (body..'\n'):gmatch('(.-)\n') do
        local v = tickets[key]
        if not v or seen[key] or #rows.tasks>=8 then return 'error','Preview expired or already used. Check again.' end
        seen[key]=true
        local t,details = stage(cfg,rows,v.line,now)
        if not t then return 'error',details end
        if details~=v.details then return 'error','Preferences changed. Check the preview again.' end
    end
    if verb=='edit' then
        if #rows.tasks~=1 then return 'error','Edit one task at a time.' end
        local err = hud.propose(ui,cfg,rows.tasks[1])
        if err then return 'busy',err end
        tickets[body]=nil
        save()
        return 'edited','Finish in VanaList with Add or Cancel.'
    end
    -- Only publish rows after every ticket passes. Timers start at confirmation.
    for key in pairs(seen) do tickets[key]=nil end
    for _,t in ipairs(rows.tasks) do table.insert(cfg.tasks,t) end
    cfg.next_id,ui.reveal = rows.next_id,rows.tasks[1].id
    save()
    return 'created',tostring(#rows.tasks)
end

-- Queue for the next frame to avoid re-entering the caller inside RaiseEvent.
function P.receive(ui,e)
    local id,verb,body = wire.read(e,wire.request)
    if not id then return end
    ui.requests = ui.requests or {}
    if #ui.requests<32 then table.insert(ui.requests,{id,verb,body}) end
end

function P.flush(ui,cfg,save,now)
    local queue = ui.requests
    if not queue then return end
    ui.requests=nil
    for _,q in ipairs(queue) do
        local ok,status,body = pcall(P.handle,cfg,ui,save,now,q[2],q[3])
        -- Do not invite a retry if a save failed after the task was inserted.
        if not ok then
            status=(q[2]=='create' or q[2]=='edit') and 'uncertain' or 'error'
            body='Could not validate this proposal. Check VanaList.'
        end
        wire.send(wire.reply,q[1],status,body)
    end
end

return P
