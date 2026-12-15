-- Adapted from Hexxys' VanaClock visibility helpers for Ashita v4.
local bit = require('bit')
local display = {
    ptrs              = {
        game_menu        = 0,
        event_system     = 0,
        interface_hidden = 0,
        chat_expanded    = 0,
    },
};

local alt_maps = {
    ['menu    cnqframe'] = true,
    ['menu    scanlist'] = true,
};

function display.InitPointers()
    if (ashita == nil or ashita.memory == nil or type(ashita.memory.find) ~= 'function') then
        return;
    end
    display.ptrs.game_menu        = ashita.memory.find('FFXiMain.dll', 0, '8B480C85C974??8B510885D274??3B05', 16, 0) or 0;
    display.ptrs.event_system     = ashita.memory.find('FFXiMain.dll', 0, 'A0????????84C0741AA1????????85C0741166A1????????663B05????????0F94C0C3', 0, 0) or 0;
    display.ptrs.interface_hidden = ashita.memory.find('FFXiMain.dll', 0, '8B4424046A016A0050B9????????E8????????F6D81BC040C3', 0, 0) or 0;
    display.ptrs.chat_expanded    = ashita.memory.find('FFXiMain.dll', 0, '83EC??B9????????E8????????0FBF4C24??84C0', 0x04, 0) or 0;
end

local function GetMenuName()
    if (display.ptrs.game_menu == 0) then
        return '';
    end
    local subPointer = ashita.memory.read_uint32(display.ptrs.game_menu);
    if (subPointer == 0) then
        return '';
    end
    local subValue = ashita.memory.read_uint32(subPointer);
    if (subValue == 0) then
        return '';
    end
    local menuHeader = ashita.memory.read_uint32(subValue + 4);
    if (menuHeader == 0) then
        return '';
    end
    local menuName = ashita.memory.read_string(menuHeader + 0x46, 16) or '';
    return string.gsub(menuName, '\x00', '');
end

local function GetChatExpanded()
    if (display.ptrs.chat_expanded == 0) then
        return false;
    end
    local ptr = ashita.memory.read_uint32(display.ptrs.chat_expanded);
    if (ptr == 0) then
        return false;
    end
    return (ashita.memory.read_uint8(ptr + 0xF1) ~= 0);
end

local function GetEventSystemActive()
    if (display.ptrs.event_system == 0) then
        return false;
    end
    local ptr = ashita.memory.read_uint32(display.ptrs.event_system + 1);
    if (ptr == 0) then
        return false;
    end
    return (ashita.memory.read_uint8(ptr) == 1);
end

local function GetInterfaceHidden()
    if (display.ptrs.interface_hidden == 0) then
        return false;
    end
    local ptr = ashita.memory.read_uint32(display.ptrs.interface_hidden + 10);
    if (ptr == 0) then
        return false;
    end
    return (ashita.memory.read_uint8(ptr + 0xB4) == 1);
end

local function IsLoggedIn()
    if (AshitaCore == nil) then
        return true;
    end
    local mem = AshitaCore:GetMemoryManager();
    if (mem == nil) then
        return true;
    end
    local player = mem:GetPlayer();
    if (player ~= nil and player:GetLoginStatus() ~= 2) then
        return false;
    end
    local party = mem:GetParty();
    local entity = mem:GetEntity();
    if (party ~= nil and entity ~= nil) then
        local idx = party:GetMemberTargetIndex(0);
        if (idx == 0) then
            return false;
        end
        local flags = entity:GetRenderFlags0(idx);
        if (bit.band(flags, 0x200) == 0) or (bit.band(flags, 0x4000) ~= 0) then
            return false;
        end
    end
    return true;
end

function display.ShouldHide(cfg)
    if (not cfg.visible) then
        return true;
    end
    if (cfg.hide_while_zoning and not IsLoggedIn()) then
        return true;
    end
    if (cfg.hide_while_cutscene and GetEventSystemActive()) then
        return true;
    end
    if (cfg.hide_while_map) then
        local activeMenu = GetMenuName();
        if (string.sub(activeMenu, 1, 11) == 'menu    map') or (alt_maps[activeMenu]) then
            return true;
        end
    end
    if (cfg.hide_while_chat and GetChatExpanded()) then
        return true;
    end
    if (GetInterfaceHidden()) then
        return true;
    end
    return false;
end

return display
