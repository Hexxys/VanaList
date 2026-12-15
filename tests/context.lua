local tasks = require('tasks')
local s = require('schedule')
local day = 3456
local epoch = 1009810800
local function options(tokens)
    local title, opts = s.parse('Task ' .. tokens)
    assert(title == 'Task', title or opts)
    return opts
end
local function window(tokens, now, start, finish)
    local a,b = s.window(options(tokens),now)
    assert(a == start and b == finish, tokens .. ' at ' .. now .. ': ' .. tostring(a) .. ', ' .. tostring(b))
end
for alias, hours in pairs({
    ['@dusktodawn']='17:00-07:00', ['@night']='18:00-06:00',
}) do
    local named = options(alias:upper())
    local explicit = options('@' .. hours .. 'VT')
    assert(named.startVT == explicit.startVT and named.endVT == explicit.endVT)
    for _, raw in ipairs({0, named.startVT-1, named.startVT, named.endVT-1, named.endVT, day-1}) do
        local a,b = s.window(explicit,raw)
        window(alias,raw,a,b)
    end
end
assert(not s.parse('Conflict @night @dusktodawn'))
assert(not s.parse('Conflict @dusktodawn @18:00VT'))
for _, literal in ipairs({'@morning','@dawn','@dusk'}) do
    assert(s.parse('Test '..literal) == 'Test '..literal)
end
window('@fullmoon @dusktodawn',0,42*day,42*day+1008)
window('@dusktodawn',day-1,2448,day+1008)
window('@dusktodawn',day+1008,day+2448,2*day+1008)
window('@night',day-1,2592,day+864)
window('@newmoon',0,0,7*day)
window('@fullmoon',0,42*day,49*day)
window('@fullmoon',48*day,48*day,49*day)
window('@fullmoon',49*day,126*day,133*day)
window('@firesday',day,8*day,9*day)
window('@18:00VT',2592,2592)
window('@18:00VT',2593,day+2592)
window('@00:01VT',0,3)
window('@18:00-06:00VT',2592,2592,day+864)
window('@18:00-06:00VT',day+864,day+2592,2*day+864)
window('@18:00-06:00VT @fullmoon',42*day-1,42*day,42*day+864)
window('@18:00-06:00VT @fullmoon',48*day+2700,48*day+2592,49*day)
window('@newmoon @darksday',0,87*day,88*day)
window('@fullmoon @firesday @18:00VT',1,48*day+2592)

local old = AshitaCore
AshitaCore = {
    GetMemoryManager = function() return {
        GetParty = function() return {GetMemberZone=function() return 245 end} end,
        GetPlayer = function() return {GetLoginStatus=function() return 2 end, GetMainJob=function() return 11 end} end,
    } end,
    GetResourceManager=function() return {GetString=function(_,key,id)
        assert(key=='zones.names' and id==245)
        return 'Lower Jeuno'
    end} end
}
local live = s.context(epoch)
assert(s.matches(options('@zone:245 @job:RNG'),live))
assert(s.matches(options('@zone:Jeuno'),live) and not s.matches(options('@job:COR'),live))
AshitaCore = old
local cfg = {tasks={},next_id=1,history={},auto_clear=true,clear_delay=10,retention=3}
local function add(title) return assert(tasks.put(cfg,nil,title,nil,true,false,epoch)) end
for _, bad in ipairs({'@job:xxx','@zone:', '@only','@25:00VT','@00:60VT','@01:00-01:00VT',
    '@1m @newmoon','@1m @18:00VT','@fullmoon @newmoon','3/2','0/0','@daily @daily'}) do
    assert(not tasks.put(cfg,nil,'Test '..bad,nil,true,false,epoch),bad)
end
assert(cfg.next_id==1 and #cfg.tasks==0)
local note = add('Ask @friend #literal --')
assert(note.title=='Ask @friend #literal' and not note.category)
local t = add('Buy oils @zone:Jeuno @job:RNG #Shopping 0/12 @6m30s')
assert(t.title=='Buy oils' and t.goal==12 and t.category=='Shopping' and t.due==epoch+390)
assert(s.describe(t)=='Buy oils @zone:Jeuno @job:RNG #Shopping 0/12')
local other = add('Visit @zone:Lower_Jeuno @only')
local ui,alerts={},{}
local function tick(raw,zone,job)
    tasks.tick(cfg,epoch+raw,{raw=raw,zone=zone,job=job},function(task,event)
        alerts[#alerts+1] = event .. ' ' .. task.title
    end,ui)
end
tick(0,'lower jeuno','COR')
assert(ui.hidden[t.id] and not ui.hidden[other.id])
tick(1,'lower jeuno','RNG')
assert(t.triggered and not ui.hidden[t.id])
tick(2,'bastok','COR')
assert(not ui.hidden[t.id] and ui.hidden[other.id])
tick(390)
assert(alerts[#alerts]=='Due Buy oils')
local count = #alerts
tick(391)
assert(#alerts==count)
local moon = add('Fish @fullmoon')
tick(42*day)
assert(ui.windows[moon.id].active and alerts[#alerts]=='Active Fish')
count = #alerts
tick(43*day)
assert(#alerts==count and ui.windows[moon.id].left==6*day)
tick(49*day)
assert(not ui.windows[moon.id].active)
local point = add('Visit NPC @18:00VT')
tick(2593)
assert(alerts[#alerts]=='Due Visit NPC')
count=#alerts
tick(day+2593)
assert(#alerts==count)
tasks.setDone(cfg,t,true,epoch)
tasks.setDone(cfg,t,true,epoch+1)
assert(#cfg.history==1)
tasks.clearExpired(cfg,epoch+11)
assert(not tasks.find(cfg,t.id))
local copy=tasks.recover(cfg,cfg.history[1],true,epoch+12)
assert(copy.id~=t.id and copy.due==epoch+402 and not copy.triggered)
local original=tasks.recover(cfg,cfg.history[1],false,epoch+12)
assert(original.id==t.id and original.due==epoch+390 and #cfg.history==0)
tasks.remove(cfg,original.id)
assert(cfg.history[1].kind=='Deleted')
tasks.recover(cfg,cfg.history[1],false,epoch)
assert(tasks.find(cfg,t.id))
local daily=add('Collect 2/3 @daily')
tasks.setDone(cfg,daily,true,epoch)
local reset=daily.tomorrow
assert(os.date('%H:%M',reset)=='00:00' and reset>epoch)
tasks.clearExpired(cfg,epoch+20)
assert(daily.parked)
tick(reset-epoch)
assert(not daily.done and not daily.parked and daily.progress==0)
local earlier = tasks.recover(cfg,cfg.history[1],false,reset)
assert(earlier.id~=daily.id and earlier.progress==2 and daily.progress==0)
for i=1,5 do tasks.remove(cfg,add('Item '..i).id) end
assert(#cfg.history==3 and cfg.history[1].title=='Item 5')
print('Calendar, context, recurrence and recovery tests passed.')
