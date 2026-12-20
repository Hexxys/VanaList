-- Offline API tests. Use the real parser, item lookup, editor and task model.
return function()
    local api=require('proposals')
    local wire=require('vlwire')
    local hud=require('hud')
    local cfg={tasks={},next_id=9,chat=false,sound=false,alarm=true}
    local ui=hud.new(11)
    local saves,now=0,10000
    local function save() saves=saves+1 end
    local function run(verb,body) return api.handle(cfg,ui,save,now,verb,body) end
    local function preview(line)
        local result,body=run('preview',line)
        assert(result=='ready',body)
        return assert(body:match('^([%d.]+)\n')),body
    end
    local prior=AshitaCore
    local resource={
        GetItemById=function(_,id)
            if id==321 then return {Id=id,Name={'Gun of Trials'}} end
        end,
        GetItemByName=function(_,name)
            if name=='Gun of Trials' then return {Id=321,Name={name}} end
        end,
    }
    local mem={GetParty=function() end,GetPlayer=function() end}
    AshitaCore={GetResourceManager=function() return resource end,GetMemoryManager=function() return mem end}
    assert(run('describe','')=='syntax')
    for _,line in ipairs({'','/vl clear','/tell Foo hi','X @tomorrow','Y @zone:', 'X @kill',
        'Bad @1s @repeat @daily','Bad @job:GGG','Bad @chat','Bad @alarm @sound',
        'X @1m\nOther','Test @yell:"a &"','Wrong 0/12 @wsp:99999','Test @alarm @daily',
        'Bad 0/10 @kill @credit:everyone','Test @1h @midnight','No @1y','x @night @repeat'}) do
        assert(run('preview',line)=='error',line)
    end
    local lines={
        'Buy sushi #Supplies','Watch @6m30s @sound','Reset @midnight @repeat @alarm',
        'Unlock DRK 0/100 @kill @credit:party @complete','Weekly @yell:"(eco | ecowarrior) & bastok" @alarm',
        'Trials 75/300 @wsp:Gun_of_Trials','Restock @zone:Jeuno @job:RNG @only @chat',
        'Practice 0/50 @synth:hq @fullmoon @night',
    }
    local keys={}
    for i,line in ipairs(lines) do keys[i]=preview(line) end
    assert(#cfg.tasks==0 and cfg.next_id==9 and saves==0)
    assert(run('create',keys[1]..'\nunknown')=='error')
    assert(run('create',keys[1]..'\n'..keys[1])=='error')
    assert(run('delete',keys[1])=='error')
    assert(not next(cfg.tasks) and saves==0)
    now=now+70
    local batch=table.concat(keys,'\n')
    assert(run('create',batch)=='created')
    local t=cfg.tasks
    assert(saves==1 and #t==8 and t[1].id==9 and cfg.next_id==17)
    assert(t[2].due==now+390 and t[2].sound and not t[2].alarm)
    assert(t[3].startVT==0 and t[3].recurring and t[3].alarm)
    assert(t[4].credit=='party' and t[4].autoFinish and t[4].goal==100)
    assert(t[5].channel=='yell' and t[5].expression:find('bastok'))
    assert(t[6].subject=='Gun of Trials' and t[6].progress==75)
    assert(t[7].zone=='jeuno' and t[7].job=='RNG' and t[7].only)
    assert(t[8].tracker=='hq' and t[8].moon=='fullmoon')
    assert(run('create',batch)=='error' and #t==8)
    for _,line in ipairs({'Repeat @daily','Test 0/8 @craft:321 @count:events',
        'Loot 0/7 @obtain:321','Fish @firesday @dusktodawn','Node @18:30VT',
        'Attack 0/10','Test @ls:"abc" @continuous @partial @cooldown:0'}) do
        local key=preview(line)
        assert(run('discard',key)=='discarded' and run('create',key)=='error')
    end
    local key=preview('Test @1m')
    cfg.alarm=false
    assert(run('create',key)=='error')
    now=now+601
    cfg.alarm=true
    assert(run('create',key)=='error')
    key=preview('Weekly @yell:"eco & bastok" @repeat @alarm')
    ui.title[1]='My draft'
    assert(run('edit',key)=='busy' and ui.title[1]=='My draft')
    ui.title[1]=''
    assert(run('edit',key)=='edited' and not ui.edit and ui.more)
    assert(ui.listener.expression[1]=='eco & bastok' and ui.alarm[1] and ui.recurring[1])
    assert(run('create',key)=='error' and #t==8)
    ui=hud.new(22)
    key=preview('Timer @30s')
    assert(run('edit',key)=='edited' and ui.timer[1]=='30s')
    assert(not wire.read({name=wire.request,size=9000},wire.request))
    assert(not wire.read({name=wire.request,size=5,data='x\na\n\0'},wire.request))
    AshitaCore=prior
end
