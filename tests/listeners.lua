local L = require('listeners')
local tasks = require('tasks')
local schedule = require('schedule')
local match = assert(L.compile('(eco | ecowarrior) & (bastok | windurst) & !full'))
for _,s in ipairs({'Eco (Bastok) 3/18','Eco-Warrior {Bastok}','BASTOK eco warrior','Windurst ECOWARRIOR'}) do
    assert(match(s),s)
end
for _,s in ipairs({'eco only','eco San dOria','Bastok economy','Bastok second','eco bastok full',''}) do
    assert(not match(s),s)
end
local cache = {}
assert(L.compile('eco & bastok | windurst')('Windurst',cache))
assert(L.compile('Windurst',true)('Windurst',cache))
assert(not L.compile('windurst',true)('Windurst',cache))
assert(L.compile('eco warrior')('Eco-Warrior!'))
assert(not L.compile('eco warrior')('eco a warrior'))
assert(not L.compile('Eco',true)('eco'))
assert(L.compile('eco',false,true)('economy'))
for _,s in ipairs({'', '...', '!', '()', 'a|', 'a && b', '(a','a)','a(b)', 'a!b', string.rep('!',15)..'a',string.rep('a',181)}) do
    assert(not L.compile(s),s)
end

local cfg = {tasks={},next_id=1,history={}}
local function add(title)
    return tasks.put(cfg,nil,title,nil,false,false,1000)
end
for _,tail in ipairs({'@yell:""', '@yell:"eco', '@yell:eco', '@yell:"a" @ls:"b"', '@tell:"eco" @midnight',
    '@listen:"a" @1s','0/12 @ls:"a"', '@party:"a" @continuous @alarm','@yell:"a" @repeat @continuous',
    '@yell:"eco" @cooldown:-1','@ls:"eco" @cooldown:3601','@ls:"eco" @alarm @sound'}) do
    local t,err = add('Test '..tail)
    assert(not t and err and #cfg.tasks==0,tail)
end
assert(add('Literal @yell:"eco" --').title=='Literal @yell:"eco"')
local a = assert(add('Weekly #Party @alarm @YELL:"eco & bastok" @repeat @partial @case @cooldown:5'))
assert(a.title=='Weekly' and a.category=='Party' and a.channel=='yell' and a.cooldown==5)
assert(a.sensitive and a.partial and a.recurring and a.alarm)
assert(add(schedule.describe(a)).expression==a.expression)
assert(not tasks.put(cfg,a.id,'Bad @tell:"("',nil,false,false,1000))
assert(a.title=='Weekly' and a.channel=='yell')
tasks.setDone(cfg,a,true,1000)
tasks.setDone(cfg,a,false,1001)
assert(not a.done and a.due==0)
local recovered = tasks.recover(cfg,{id=99,channel='tell',expression='hello',recurring=true,due=0},false,1001)
assert(recovered.channel=='tell' and not recovered.matched)
