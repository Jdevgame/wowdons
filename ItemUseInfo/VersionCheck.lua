-- VersionCheck: tells the player when another player's copy of this addon is newer.
-- Addons cannot download anything, so this only announces "a new version exists".
-- Copy this file into every addon folder (Build-Setup.ps1 does it) and list it in the .toc.
-- The download address is read from the "## X-Website:" line of the .toc.
local ADDON = ...
local PREFIX = "WOWADDONVER"
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local SendMsg = C_ChatInfo and C_ChatInfo.SendAddonMessage
local myVersion = GetMeta and GetMeta(ADDON, "Version")
if not (myVersion and SendMsg) then return end

local function num(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.?(%d*)%.?(%d*)")
    return (tonumber(a) or 0) * 1000000 + (tonumber(b) or 0) * 1000 + (tonumber(c) or 0)
end

local told, lastSend = false, 0
local function Broadcast()
    if GetTime() - lastSend < 30 then return end
    lastSend = GetTime()
    local text = ADDON .. ":" .. myVersion
    local function try(ch) pcall(SendMsg, PREFIX, text, ch) end
    if IsInGuild() then try("GUILD") end
    if IsInRaid() then try("RAID")
    elseif IsInGroup() then try("PARTY") end
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then try("INSTANCE_CHAT") end
end

local f = CreateFrame("Frame")
f:SetScript("OnEvent", function(_, event, prefix, text)
    if event == "CHAT_MSG_ADDON" then
        if prefix ~= PREFIX or told or type(text) ~= "string" then return end
        local name, ver = text:match("^([%w_]+):([%d%.]+)$")
        if name == ADDON and num(ver) > num(myVersion) then
            told = true
            local site = GetMeta(ADDON, "X-Website")
            print(("|cff33ccff%s|r: a newer version is available (%s, you have %s)%s"):format(
                ADDON, ver, myVersion, (site and site ~= "") and (" - get it at " .. site) or ""))
        end
    else
        Broadcast()
    end
end)
for _, ev in ipairs({ "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    pcall(f.RegisterEvent, f, ev)
end
pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
