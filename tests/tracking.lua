-- Synthetic Ashita events. Nothing here sends packets or needs a live client.
local tasks = require('tasks')
local schedule = require('schedule')
local track = require('tracking')
local observe = require('observations')
local oldCore = AshitaCore
local cfg = {tasks={}, history={}, next_id=1, auto_clear=true, clear_delay=10, group_done=true}
local ui = {flashes={}}
local names={[123]='Silk Thread',[100]='Sword',[200]='Gun of Trials',[300]='.',[700]='Silk'}
local lookups=0
local resources={}
function resources:GetItemById(id)
    lookups=lookups+1
    if names[id] then return {Id=id,Name={names[id]},LogNameSingular={id==123 and 'spool of silk thread' or nil}} end
end
function resources:GetItemByName(text,lang)
    assert(lang==0)
    for id,name in pairs(names) do
        if text:lower()==name:lower() then return self:GetItemById(id) end
    end
end
AshitaCore={GetResourceManager=function() return resources end}
local items=require('itemlookup')
items.step()
assert(lookups==0)
local function add(title)
    local item = assert(tasks.put(cfg,nil,title,nil,false,false,100))
    local _,round = schedule.parse(schedule.describe(item))
    assert(round.tracker == item.tracker and round.goal == item.goal and round.subject == item.subject)
    return item
end
local a = add('First 0/2 @kill @complete')
local b = add('Second')
local c = add('Third')
tasks.setDone(cfg,a,true,1)
tasks.setDone(cfg,b,true,1)
local view, active, edge = tasks.view(cfg)
assert(view[1]==a and view[2]==b and view[3]==c and active==1 and edge==3)
tasks.keep(a)
view,active,edge=tasks.view(cfg)
assert(view[1]==b and view[2]==c and view[3]==a and active==1 and edge==2)
assert(not tasks.move(cfg,a.id,c.id))
tasks.setDone(cfg,a,false,2)
tasks.clearExpired(cfg,15)
assert(not tasks.find(cfg,b.id))
for _,bad in ipairs({'@kill','0/5 @credit:party','0/3 @synth:oops','0/3 @kill @synth',
    '1/4 @kill @count:events','0/4 @kill @credit:bad','0/1 @wsp @obtain'}) do
    assert(not tasks.put(cfg,nil,'Bad '..bad,nil,false,false,1),bad)
end
local me=add('Just me 0/30 @kill @credit:self')
local team=add('Crabs 0/30 @kill:Robber_Crab @credit:party')
local ally=add('Anyone 0/30 @kill @credit:alliance')
local synth=add('Attempts 0/15 @synth')
local good=add('Success 0/15 @synth:success')
local hq=add('HQ 0/15 @synth:hq')
local broken=add('Broken 0/15 @synth:failure')
local made=add('Make silk 0/20 @craft:Silk_Thread')
local batches=add('Batches 0/20 @craft:123 @count:events')
local silk=add('Loot 0/12 @obtain:Silk_Thread')
local gains=add('Gains 0/20 @obtain:123 @count:events')
local points=add('Trial 10/300 @wsp')
local main=add('Sword 0/300 @wsp:100')
local ranged=add('Gun 0/300 @wsp:Gun_of_Trials')
local function invalid(filter)
    local before=cfg.next_id
    local saved,err=tasks.put(cfg,ranged.id,'Oops 0/100 '..filter,nil,false,false,100)
    assert(not saved and err and cfg.next_id==before,filter)
    assert(ranged.subject=='Gun of Trials' and ranged.goal==300 and ranged.tracker=='wsp')
end
for _,kind in ipairs({'wsp','craft','obtain'}) do
    for _,bad in ipairs({'0','65535','300','999999999999','101','Silk_Thred','1e2'}) do
        invalid('@'..kind..':'..bad)
    end
    assert(not items.validate({tracker=kind}))
end
local before=lookups
local matches,busy=items.search('siLk')
assert(#matches==0 and busy)
items.step()
matches,busy=items.search('siLk')
assert(lookups==before+512 and busy and #matches==1 and matches[1].id=='123')
items.step()
matches=items.search('siLk')
assert(matches[1].id=='700' and matches[2].id=='123')
assert(items.search('of_tri')[1].id=='200' and items.search('12')[1].id=='123')
assert(items.search('spool')[1].id=='123' and #items.search('[')==0)
for i=1,130 do items.step() end
matches,busy=items.search('silk')
assert(not busy and lookups==before+65534)
invalid('@craft:Silk_Thred')
assert(not items.validate({tracker='obtain',subject='Spool of Silk Thread'}))
local numeric={tracker='wsp',subject='00200'}
assert(not items.validate(numeric) and numeric.subject=='200')
local state=track.new(cfg)
local members = {[0]=10,[1]=11,[6]=12}
local party={
    GetMemberServerId=function(_,i) return members[i] or 0 end,
    GetMemberTargetIndex=function(_,i) return members[i] or 0 end,
    GetMemberIsActive=function(_,i) return members[i] and 1 or 0 end,
}
local monster='Robber Crab'
local entities={
    GetServerId=function(_,i) return i end,
    GetPetTargetIndex=function(_,i) return i+10 end,
    GetSpawnFlags=function(_,i) return i==50 and 16 or 1 end,
    GetName=function() return monster end,
}
local bags={[0]={{Id=123,Count=4},{Id=100,Count=1},{Id=200,Count=1}},[1]={}}
local scans=0
local inv={
    GetContainerCountMax=function(_,bag) scans=scans+1; return bags[bag] and 5 or 0 end,
    GetContainerItem=function(_,bag,i) return bags[bag][i] end,
    GetEquippedItem=function(_,slot) return {Index=slot==0 and 2 or 3} end,
}
local mem={
    GetParty=function() return party end, GetEntity=function() return entities end,
    GetInventory=function() return inv end,
}
AshitaCore.GetMemoryManager=function() return mem end
local now=50
local function flush(dt)
    now=now+dt
    local changed=track.flush(state,cfg,ui,now)
    if changed then track.watch(state,cfg) end
end
local function send(id, data)
    track.packet(state,{id=id,data=data},now)
end
local function le(n) return string.char(n%256,math.floor(n/256)%256) end
local function zero(n) return string.rep(string.char(0),n) end
local function kill(actor,victim)
    send(0x029,zero(4)..le(actor)..zero(2)..le(victim)..zero(10)..le(actor)..le(victim)..le(6)..zero(2))
end
flush(0)
assert(scans==17 and silk.progress==0)
flush(1)
assert(scans==17)
kill(10,50); kill(10,50); flush(2)
assert(a.progress==1 and not a.done and me.progress==1)
kill(20,50); flush(2)
assert(a.done and a.progress==2 and a.clear_at and me.progress==1)
assert(cfg.history[1].tracker=='kill' and cfg.history[1].progress==2)
kill(21,50); flush(2)
kill(11,50); flush(2)
kill(12,50); flush(2)
kill(99,50); flush(2)
kill(10,11); flush(2)
assert(team.progress==4 and ally.progress==5)
monster='Crawler'
kill(10,50); flush(2)
assert(team.progress==4 and ally.progress==6)
local function animation(who,code)
    send(0x030,zero(8)..le(who)..zero(2)..string.char(code)..zero(3))
end
animation(11,0); animation(10,0); animation(10,0); flush(2)
animation(10,1); flush(2)
animation(10,4); flush(2)
send(0x06F,zero(6)..le(6)..le(123)..zero(6)); flush(2)
assert(synth.progress==3 and good.progress==2 and broken.progress==1 and hq.progress==1)
assert(made.progress==6 and batches.progress==1)
bags[0][1],bags[1][1]=nil,{Id=123,Count=4}
send(0x020); send(0x01F); flush(1)
assert(silk.progress==0)
bags[1][1].Count=9
send(0x01E); flush(1)
assert(silk.progress==5 and gains.progress==1)
send(0x00B); send(0x00A)
bags[1][1].Count=12
send(0x020); send(0x01D); flush(1)
assert(silk.progress==5)
bags[1][1].Count=25
send(0x01E); flush(1)
assert(silk.progress==12 and not silk.done and gains.progress==2)

-- Build a packed action containing one or more targets, including zero-damage results.
local function action(actor, ws, msg, sc, count)
    local bits={}
    local function put(value,width)
        for i=1,width do
            bits[#bits+1]=value%2
            value=math.floor(value/2)
        end
    end
    put(0,40); put(actor,32); put(count or 1,6); put(0,4); put(3,4); put(ws,32); put(0,32)
    for n=1,count or 1 do
        put(50+n,32); put(1,4); put(0,44); put(msg,10); put(0,31); put(sc and 1 or 0,1)
        if sc then put(0,27); put(sc,10) end
        put(0,1)
    end
    local bytes={}
    for i=1,#bits,8 do
        local v=0
        for b=0,7 do v=v+(bits[i+b] or 0)*2^b end
        bytes[#bytes+1]=string.char(v)
    end
    return table.concat(bytes)
end
for _,id in ipairs({0x028,0x029,0x030,0x06F}) do assert(not observe.decode(id,zero(3),mem)) end
assert(not observe.decode(0x028,action(10,42,185,288):sub(1,-3),mem))
send(0x028,action(11,42,185,288)); send(0x028,action(10,42,188))
flush(2)
assert(points.progress==10)
for _,case in ipairs({{false,1},{294,2},{291,3},{288,5},{289,5},{385,5}}) do
    local before=points.progress
    local pkt=action(10,42,185,case[1],2)
    send(0x028,pkt); send(0x028,pkt); flush(2)
    assert(points.progress==before+case[2])
end
assert(main.progress==21 and ranged.progress==0)
send(0x028,action(10,212,185,288)); flush(2)
assert(points.progress==36 and ranged.progress==5 and main.progress==21)
bags[0][3].Id=100
send(0x028,action(10,212,185,288)); flush(2)
assert(ranged.progress==5 and points.progress==41)
local gated=add('Night 0/3 @synth @night @job:RNG @only')
local event={kind='synth',result='success'}
for _,ctx in ipairs({{raw=1200,job='RNG'},{raw=2800,job='COR'},{raw=2800,job='RNG'}}) do
    track.apply(cfg,event,now,ui,ctx)
end
assert(gated.progress==1)
local daily=add('Daily 0/1 @daily @kill @credit:self @complete')
track.apply(cfg,{kind='kill',rank=1,name='crawler'},now,ui)
assert(daily.done and daily.tomorrow and daily.clear_at)
tasks.clearExpired(cfg,now+12)
assert(daily.parked)
tasks.tick(cfg,daily.tomorrow,{raw=3000},function() end,ui)
assert(not daily.done and daily.progress==0 and daily.tracker=='kill' and daily.autoFinish)
local idle=track.new({tasks={}})
assert(not track.wants(idle,0x028) and not track.wants(idle,0x020))
AshitaCore=oldCore
print('Tracking, WS scoring, inventory, credit, crafting and stable completion tests passed.')
