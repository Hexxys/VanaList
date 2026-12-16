-- Shared by the task parser, event dispatcher and the optional tracker editor.
local R = {}
R.events = {
    {'kill','Monster defeated'}, {'wsp','WS points (estimate)'}, {'synth','Synthesis attempt'}, {'success','Successful synth'},
    {'failure','Failed synth'}, {'hq','HQ synth'}, {'craft','Crafted item'}, {'obtain','Item obtained'},
}
R.scopes = { {'self','Just me'}, {'pet','Me and my pet'}, {'party','Party and pets'}, {'alliance','Alliance and pets'} }
local ranks = { self=1, pet=2, party=3, alliance=4 }

function R.token(word)
    local key, arg = word:lower():match('^@([a-z]+):(.+)$')
    if not key then key = word:lower():match('^@([a-z]+)$') end
    if word:match('^@%a+:$') then
        local empty = word:lower():match('^@(%a+):$')
        if empty == 'wsp' or empty == 'obtain' or empty == 'craft' or empty == 'kill' or empty == 'synth' then
            return 'tracker', nil, 'Remove the colon or supply a filter.'
        end
    end
    if key == 'wsp' or key == 'kill' or key == 'obtain' or key == 'craft' then
        return 'tracker', key, arg and word:sub(#key+3):gsub('_',' ')
    elseif key == 'synth' then
        if arg == 'fail' or arg == 'break' then arg = 'failure' end
        if arg and arg ~= 'success' and arg ~= 'failure' and arg ~= 'hq' then
            return 'tracker', nil, 'Use @synth, @synth:success, @synth:failure or @synth:hq.'
        end
        return 'tracker', arg or 'synth'
    elseif key == 'credit' then
        return 'credit', arg and ranks[arg] and arg, 'Use @credit:self, pet, party or alliance.'
    elseif key == 'count' then
        return 'countMode', (arg == 'events' or arg == 'quantity') and arg, 'Use @count:events or @count:quantity.'
    elseif word:lower() == '@complete' then
        return 'autoFinish', true
    end
end

function R.validate(o)
    if o.tracker and not o.goal then return 'Add a counter like 0/12 to track events.' end
    if o.credit and o.tracker ~= 'kill' then return 'Use @credit with @kill.' end
    if o.countMode and o.tracker ~= 'obtain' and o.tracker ~= 'craft' then return 'Use @count with @obtain or @craft.' end
    if o.autoFinish and not o.goal then return 'Use @complete with a counter.' end
    if o.subject and not o.subject:find('%S') then return 'Enter an item or monster name.' end
end

function R.format(o)
    local k, result = o.tracker, ''
    if k then
        if k == 'success' or k == 'failure' or k == 'hq' then
            result = ' @synth:' .. k
        else
            result = ' @' .. k
            if o.subject then result = result .. ':' .. o.subject:gsub('%s+', '_') end
        end
        if o.credit then result = result .. ' @credit:' .. o.credit end
        if o.countMode then result = result .. ' @count:' .. o.countMode end
    end
    return result .. (o.autoFinish and ' @complete' or '')
end

function R.amount(t, event)
    local k = t.tracker
    if event.kind == 'synth' then
        if k == 'synth' or k == event.result or (k == 'success' and event.result == 'hq') then return 1 end
        return 0
    end
    if k ~= event.kind then return 0 end
    if k == 'kill' and event.rank > ranks[t.credit or 'pet'] then return 0 end
    if t.subject then
        local name = t.subject:lower()
        local byId = event.itemId and tonumber(name) == event.itemId
        if not byId and name ~= event.name and name ~= event.longName then return 0 end
    end
    return t.countMode == 'events' and 1 or event.quantity or 1
end
return R
