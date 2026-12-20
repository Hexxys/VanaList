-- Chat expressions are literal phrases combined with !, & and |. No Lua patterns.
local L = {}
L.channels = {{'yell','Yell'}, {'shout','Shout'}, {'say','Say'}, {'tell','Tell'},
    {'party','Party'}, {'ls','Linkshells'}, {'listen','All player chat'}}
local modes = {[0]='say',[1]='shout',[3]='tell',[4]='party',[5]='ls',[26]='yell',[27]='ls'}
local channels = {}
for _, pair in ipairs(L.channels) do channels[pair[1]]=true end

local function normalize(text, sensitive)
    text = text:gsub('[%p%s%c]+',' '):gsub('^ ', ''):gsub(' $','')
    return sensitive and text or text:lower()
end

function L.compile(expr, sensitive, partial)
    if #expr > 180 then return nil, 'Use up to 180 bytes for the expression.' end
    local pos, count = 1, 0
    local function take(token)
        pos = expr:find('%S',pos) or (#expr+1)
        if expr:sub(pos,pos) ~= token then return false end
        pos = pos+1
        return true
    end
    local parse
    local function atom(depth)
        count = count+1
        if depth > 12 or count > 48 then error('Simplify the expression.',0) end
        if take('!') then
            local child = atom(depth+1)
            return function(s) return not child(s) end
        end
        if take('(') then
            local child = parse(depth+1)
            if not take(')') then error('Missing closing parenthesis.',0) end
            return child
        end
        local stop = expr:find('[!&|()"]',pos) or (#expr+1)
        local word = normalize(expr:sub(pos,stop-1),sensitive)
        if word == '' then error('Expected a word or phrase at byte '..pos..'.',0) end
        pos = stop
        if not partial then word = ' '..word..' ' end
        return function(s) return s:find(word,1,true) ~= nil end
    end
    local function conjunction(depth)
        local match = atom(depth)
        while take('&') do
            local a,b = match,atom(depth)
            match = function(s) return a(s) and b(s) end
        end
        return match
    end
    parse = function(depth)
        local match = conjunction(depth)
        while take('|') do
            local a,b = match,conjunction(depth)
            match = function(s) return a(s) or b(s) end
        end
        return match
    end
    local ok, match = pcall(parse,0)
    if not ok then return nil, match end
    if pos <= #expr then return nil, 'Unexpected symbol at byte '..pos..'.' end
    return function(text,cache)
        local key = sensitive and 'exact' or 'folded'
        local s = cache and cache[key]
        if not s then
            s = ' '..normalize(text,sensitive)..' '
            if cache then cache[key] = s end
        end
        return #s>2 and match(s)
    end
end

-- Pull one quoted shortcut out before the regular whitespace-based suffix parser.
function L.extract(title)
    local lower = title:lower()
    local start, finish, pos = 1, 1, 1
    local channel, expr
    while true do
        local a,b,key = lower:find('@(%a+):',pos)
        if not a then break end
        pos = b+1
        if channels[key] and (a==1 or title:sub(a-1,a-1):match('%s')) then
            if channel then return nil,'Choose one chat channel.' end
            local stop = title:find('"',b+2,true)
            if title:sub(b+1,b+1) ~= '"' or not stop or (stop<#title and not title:sub(stop+1,stop+1):match('%s')) then
                return nil,'Use quotes, e.g. @yell:"eco & bastok".'
            end
            channel,expr,start,finish,pos = key,title:sub(b+2,stop-1),a,stop+1,stop+1
        end
    end
    if not channel then return title end
    local name = title:sub(1,start-1):gsub('%s+$','')..title:sub(finish)
    return name:match('^%s*(.-)%s*$'),channel,expr
end

function L.format(t)
    if not t.channel then return '' end
    return ' @'..t.channel..':"'..t.expression..'"'..(t.sensitive and ' @case' or '')
        ..(t.partial and ' @partial' or '')..(t.continuous and ' @continuous' or '')
        ..(t.cooldown and t.cooldown~=10 and ' @cooldown:'..t.cooldown or '')
end

-- This state belongs to one character session. Never serialize senders or chat.
function L.watch(ui,cfg)
    local active,states = {},{}
    for _,t in ipairs(cfg.tasks) do
        if t.channel and not t.done then
            local key = L.format(t)
            local state = ui.listeners and ui.listeners[t.id]
            if not state or state.key~=key or state.task~=t then
                state = {key=key,task=t,match=L.compile(t.expression,t.sensitive,t.partial)}
            end
            states[t.id] = state
            if state.match and not t.remindersPaused and not t.matched then
                active[t.channel] = active[t.channel] or {}
                table.insert(active[t.channel],state)
            end
        end
    end
    ui.listeners,ui.activeChat = states,active
end

local ffi = require('ffi')
ffi.cdef[[
    int __stdcall MultiByteToWideChar(unsigned int,unsigned long,const char*,int,wchar_t*,int);
    int __stdcall WideCharToMultiByte(unsigned int,unsigned long,const wchar_t*,int,char*,int,const char*,int*);
]]
-- Chat is Windows-932. ImGui and saved expressions use UTF-8.
local function utf8(s)
    if not s:find('[\128-\255]') then return s end
    local wide = ffi.new('wchar_t[?]',#s)
    local n = ffi.C.MultiByteToWideChar(932,0,s,#s,wide,#s)
    if n==0 then return '' end
    local buf = ffi.new('char[?]',n*3)
    return ffi.string(buf,ffi.C.WideCharToMultiByte(65001,0,wide,n,buf,n*3,nil,nil))
end

function L.receive(ui,e,now)
    if e.blocked or e.injected then return end
    local data = e.data_modified or e.data
    if not data or #data<24 then return end
    local channel = modes[data:byte(5)]
    if not channel or not (ui.activeChat[channel] or ui.activeChat.listen) then return end
    local sender = data:sub(9,23):match('^[^%z]+')
    if not sender or not sender:match('^[A-Za-z]+$') then return end
    local mem = AshitaCore:GetMemoryManager()
    local party = mem and mem:GetParty()
    local self = party and party:GetMemberName(0)
    if not self or self=='' or sender:lower()==self:lower() then return end
    -- The message normally starts at offset 0x17. Some builds pad the name to 16 bytes.
    local raw = data:match('^%z?([^%z]+)',24)
    if not raw then return end
    local parsed = AshitaCore:GetChatManager():ParseAutoTranslate(raw,true) or raw
    local text = utf8(parsed:strip_colors():strip_translate(true):gsub('%c',' '))
    -- Share normalization across listeners for this packet only.
    local cache = {}
    local function check(group)
        if not group then return end
        for _,state in ipairs(group) do
            local t = state.task
            if not state.pending and (not state.time or now-state.time >= (t.cooldown or 10) or now<state.time)
                and state.match(text,cache) then
                state.time,state.sender,state.text,state.source = now,sender,text,channel
                state.pending,ui.chatPending = true,true
            end
        end
    end
    check(ui.activeChat[channel])
    check(ui.activeChat.listen)
end

-- Send notifications outside the packet callback. The normal task tick repeats alarms.
function L.flush(ui,notify)
    if not ui.chatPending then return end
    ui.chatPending = nil
    local changed = false
    for id,state in pairs(ui.listeners) do
        if state.pending then
            state.pending = nil
            local t = state.task
            if not t.done and not t.remindersPaused and not t.matched then
                if not t.continuous then t.matched,changed = true,true end
                if t.alarm then
                    t.ringing = true
                    ui.chimes = ui.chimes or {}
                    ui.chimes[id] = math.floor(state.time)
                end
                notify(t,'Matched')
            end
        end
    end
    return changed
end

function L.tell(sender)
    if not sender or not sender:match('^[A-Za-z]+$') or #sender>15 then return end
    local manager = AshitaCore:GetChatManager()
    if manager:IsInputOpen()~=0x11 then return end
    local draft = manager:GetInputTextRaw()
    if draft~='' and draft~='/' then return 'Existing chat draft kept.' end
    manager:SetInputText('/tell '..sender..' ')
    return 'Tell ready in game chat.'
end

return L
