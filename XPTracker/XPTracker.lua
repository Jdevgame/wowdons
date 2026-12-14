-- XPTracker: shows how fast you level and where your experience comes from.
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Experience"] = "Опыт",
    ["XP per hour"] = "Опыта в час",
    ["Time to level"] = "До уровня",
    ["XP left"] = "осталось",
    ["Kills left"] = "Убийств до уровня",
    ["Quests left"] = "Квестов до уровня",
    ["Sources"] = "Источники",
    ["Ready here"] = "Готово к сдаче здесь",
    ["of the level"] = "уровня",
    ["No quests ready to turn in here"] = "Готовых к сдаче квестов здесь нет",
    ["Reward unknown for %d"] = "награда неизвестна у %d",
    ["kills"] = "убийства",
    ["quests"] = "квесты",
    ["other"] = "прочее",
    ["Session: %s, gained %s XP"] = "Сессия: %s, получено %s опыта",
    ["Max level reached"] = "Максимальный уровень",
    ["Waiting for the first experience..."] = "Жду первого опыта...",
    ["Rate is measured over the last %d minutes."] = "Скорость считается за последние %d мин.",
    ["Right-click: reset the session"] = "ПКМ: сбросить сессию",
    ["Drag to move"] = "Перетащите, чтобы двигать",
    ["XPTracker settings"] = "Настройки XPTracker",
    ["Lock position"] = "Закрепить окно",
    ["Reset position"] = "Сбросить позицию",
    ["Reset session"] = "Сбросить сессию",
    ["Rate window: 5 minutes"] = "Окно скорости: 5 минут",
    ["Rate window: 15 minutes"] = "Окно скорости: 15 минут",
    ["Rate window: 60 minutes"] = "Окно скорости: 60 минут",
    ["loaded. /xpt toggles the window, /xpt reset starts a new session, /xpt config opens settings."] =
        "загружен. /xpt — показать/скрыть окно, /xpt reset — новая сессия, /xpt config — настройки.",
    ["Session reset"] = "Сессия сброшена",
    ["h"] = "ч", ["m"] = "м", ["s"] = "с",
} })

local TITLE = "|cff5ec8ffXPTracker|r"
local DEFAULTS = { shown = true, locked = false, window = 15 }
local db

-- session state (not saved)
local startTime, firstGain
local events = {}            -- { t, xp } rolling gains
local totalXP, killXP, questXP, killCount, questCount = 0, 0, 0, 0, 0
local recentKills, recentQuests = {}, {}   -- last xp values, for averages
local lastXP, lastMax
local readyCount, readyXP, readyUnknown, readyDirty = 0, 0, 0, true

local function Num(n)
    n = math.floor(n + 0.5)
    local s = tostring(n)
    local k
    repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1 %2") until k == 0
    return s
end
local function Dur(sec)
    if not sec or sec ~= sec or sec == math.huge or sec < 0 then return "--" end
    sec = math.floor(sec)
    local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
    if h > 0 then return ("%d%s %02d%s"):format(h, T("h"), m, T("m")) end
    if m > 0 then return ("%d%s %02d%s"):format(m, T("m"), s, T("s")) end
    return ("%d%s"):format(s, T("s"))
end
local function Push(list, v) list[#list + 1] = v; if #list > 20 then table.remove(list, 1) end end
local function Avg(list)
    if #list == 0 then return nil end
    local s = 0
    for _, v in ipairs(list) do s = s + v end
    return s / #list
end

local function ResetSession()
    startTime, firstGain = GetTime(), nil
    wipe(events); wipe(recentKills); wipe(recentQuests)
    totalXP, killXP, questXP, killCount, questCount = 0, 0, 0, 0, 0
    lastXP, lastMax = UnitXP("player"), UnitXPMax("player")
end

local function AddGain(gain)
    if gain <= 0 then return end
    local now = GetTime()
    firstGain = firstGain or now
    events[#events + 1] = { now, gain }
    totalXP = totalXP + gain
end

-- kill experience message -> number (client is English; falls back to the first number before "experience")
local function KillXPFromMessage(msg)
    return tonumber(msg:match("(%d+)%s+[Ee]xperience")) or tonumber(msg:match("(%d+)"))
end

-- completed quests in this zone (log header = zone name, or the quest is on this map) and their XP
local function QuestRewardXP(questID)
    local f = (C_QuestLog and C_QuestLog.GetQuestLogRewardXP) or GetQuestLogRewardXP
    if not f then return nil end
    local prev = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    if C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, questID) end
    local ok, v = pcall(f, questID)
    if prev and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, prev) end
    if ok and type(v) == "number" and v > 0 then return v end
    return nil
end

local function ScanReady()
    readyDirty = false
    readyCount, readyXP, readyUnknown = 0, 0, 0
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.IsComplete) then return end
    local zones = {}
    for _, z in ipairs({ GetRealZoneText and GetRealZoneText() or "", GetZoneText and GetZoneText() or "" }) do
        if z ~= "" then zones[z] = true end
    end
    local onMap = {}
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if mapID and C_QuestLog.GetQuestsOnMap then
        local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
        if ok and type(list) == "table" then
            for _, q in ipairs(list) do onMap[q.questID or q] = true end
        end
    end
    local header
    for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
        local info = C_QuestLog.GetInfo(i)
        if info then
            if info.isHeader then
                header = info.title
            elseif info.questID and not info.isHidden and C_QuestLog.IsComplete(info.questID)
                and ((header and zones[header]) or onMap[info.questID]) then
                readyCount = readyCount + 1
                local xp = QuestRewardXP(info.questID)
                if xp then readyXP = readyXP + xp else readyUnknown = readyUnknown + 1 end
            end
        end
    end
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
local frame, lines
local function FontPath()
    if AddonLang.Get() == "ru" then return "Fonts\\ARIALN.TTF" end
    return select(1, GameFontNormal:GetFont())
end

local function PlaceFrame()
    frame:ClearAllPoints()
    local p = db.point
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("LEFT", UIParent, "LEFT", 30, 120) end
end

local function BuildFrame()
    frame = CreateFrame("Frame", "XPTrackerFrame", UIParent, "BackdropTemplate")
    frame:SetSize(250, 122)
    frame:SetFrameStrata("MEDIUM")
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(0.05, 0.06, 0.09, 0.85)
    frame:SetBackdropBorderColor(0.2, 0.25, 0.35, 1)
    frame:SetMovable(true); frame:SetClampedToScreen(true); frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.point = { p, rp, x, y }
    end)
    frame:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then ResetSession(); print(TITLE .. " " .. T("Session reset")) end end)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(T("Experience"), 1, 0.82, 0)
        GameTooltip:AddLine(T("Session: %s, gained %s XP"):format(Dur(GetTime() - startTime), Num(totalXP)), 1, 1, 1)
        GameTooltip:AddLine(T("Rate is measured over the last %d minutes."):format(db.window), 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine(T("Right-click: reset the session"), 0.5, 0.8, 0.5)
        GameTooltip:AddLine(T("Drag to move"), 0.5, 0.8, 0.5)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    lines = {}
    for i = 1, 6 do
        local fs = frame:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("TOPLEFT", 8, -6 - (i - 1) * 18)
        fs:SetWidth(236); fs:SetJustifyH("LEFT"); fs:SetWordWrap(false)
        fs:SetFont(FontPath(), i == 1 and 13 or 11, "")
        lines[i] = fs
    end
    PlaceFrame()
    frame:SetShown(db.shown)
end

local function Refresh()
    if not frame or not frame:IsShown() then return end
    local now = GetTime()
    if readyDirty then pcall(ScanReady) end
    local maxLvl = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
    if UnitLevel("player") >= maxLvl then
        lines[1]:SetText("|cff9aa5b1" .. T("Max level reached") .. "|r")
        for i = 2, 6 do lines[i]:SetText("") end
        return
    end
    -- rate over the rolling window
    local windowSec = db.window * 60
    local gained, oldest = 0, now
    for i = #events, 1, -1 do
        local e = events[i]
        if now - e[1] <= windowSec then gained = gained + e[2]; oldest = math.min(oldest, e[1]) else break end
    end
    local span = 0
    if firstGain then span = math.min(windowSec, now - math.min(firstGain, oldest)) end
    local rate -- XP per second
    if gained > 0 and span >= 20 then rate = gained / span end

    local cur, max = UnitXP("player"), UnitXPMax("player")
    local left = max - cur
    if readyCount > 0 then
        local pct = max > 0 and math.floor(readyXP / max * 100 + 0.5) or 0
        local txt = "|cff5cff8a" .. T("Ready here") .. ":|r " .. readyCount .. " (+" .. Num(readyXP) .. " XP, " .. pct .. "% " .. T("of the level") .. ")"
        if readyUnknown > 0 then txt = txt .. " |cff9aa5b1" .. T("Reward unknown for %d"):format(readyUnknown) .. "|r" end
        lines[6]:SetText(txt)
    else
        lines[6]:SetText("|cff9aa5b1" .. T("No quests ready to turn in here") .. "|r")
    end
    if not rate then
        lines[1]:SetText("|cff5ec8ff" .. T("Experience") .. "|r  |cff9aa5b1" .. T("Waiting for the first experience...") .. "|r")
        lines[2]:SetText(T("XP left") .. ": " .. Num(left))
        for i = 3, 5 do lines[i]:SetText("") end
        return
    end
    lines[1]:SetText("|cff5ec8ff" .. T("XP per hour") .. ":|r |cffffffff" .. Num(rate * 3600) .. "|r")
    lines[2]:SetText(T("Time to level") .. ": |cffffd24d" .. Dur(left / rate) .. "|r  |cff9aa5b1(" .. T("XP left") .. " " .. Num(left) .. ")|r")
    local ak, aq = Avg(recentKills), Avg(recentQuests)
    lines[3]:SetText(T("Kills left") .. ": " .. (ak and ("~" .. Num(math.ceil(left / ak))) or "--"))
    lines[4]:SetText(T("Quests left") .. ": " .. (aq and ("~" .. Num(math.ceil(left / aq))) or "--"))
    local other = math.max(0, totalXP - killXP - questXP)
    if totalXP > 0 then
        lines[5]:SetText("|cff9aa5b1" .. T("Sources") .. ":|r " ..
            T("kills") .. " " .. math.floor(killXP / totalXP * 100 + 0.5) .. "%  " ..
            T("quests") .. " " .. math.floor(questXP / totalXP * 100 + 0.5) .. "%  " ..
            T("other") .. " " .. math.floor(other / totalXP * 100 + 0.5) .. "%")
    else
        lines[5]:SetText("")
    end
end

---------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------
local cfg
local function ToggleConfig()
    if cfg then cfg:SetShown(not cfg:IsShown()); return end
    cfg = CreateFrame("Frame", "XPTrackerConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(300, 230)
    cfg:SetPoint("CENTER")
    cfg:SetFrameStrata("DIALOG")
    cfg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    cfg:SetBackdropColor(0.05, 0.06, 0.09, 0.95)
    cfg:SetBackdropBorderColor(0.2, 0.25, 0.35, 1)
    cfg:SetMovable(true); cfg:EnableMouse(true)
    cfg:RegisterForDrag("LeftButton")
    cfg:SetScript("OnDragStart", cfg.StartMoving)
    cfg:SetScript("OnDragStop", cfg.StopMovingOrSizing)
    local title = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -12); title:SetText(T("XPTracker settings"))
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)

    local cb = CreateFrame("CheckButton", nil, cfg, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", 14, -40)
    cb.text = cb.text or cb.Text
    if cb.text then cb.text:SetText(T("Lock position")) end
    cb:SetChecked(db.locked)
    cb:SetScript("OnClick", function(self) db.locked = self:GetChecked() and true or false end)

    local radios = {}
    for i, w in ipairs({ 5, 15, 60 }) do
        local rb = CreateFrame("CheckButton", nil, cfg, "UIRadioButtonTemplate")
        rb:SetPoint("TOPLEFT", 18, -72 - (i - 1) * 24)
        local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("LEFT", rb, "RIGHT", 4, 0)
        fs:SetText(T("Rate window: " .. w .. " minutes"))
        rb:SetChecked(db.window == w)
        rb:SetScript("OnClick", function()
            db.window = w
            for _, o in ipairs(radios) do o:SetChecked(o.w == w) end
        end)
        rb.w = w
        radios[i] = rb
    end
    local function Btn(label, x, fn)
        local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
        b:SetSize(130, 24); b:SetPoint("BOTTOMLEFT", x, 14); b:SetText(T(label)); b:SetScript("OnClick", fn)
    end
    Btn("Reset position", 14, function() db.point = nil; PlaceFrame() end)
    Btn("Reset session", 156, function() ResetSession() end)
end

---------------------------------------------------------------------
-- Init / events
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    XPTrackerDB = XPTrackerDB or {}
    db = XPTrackerDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    ResetSession()
    BuildFrame()
    if AddonHub then
        AddonHub.Register({
            id = "XPTracker", name = "XPTracker",
            icon = "Interface\\Icons\\INV_Misc_Book_09",
            isEnabled = function() return frame:IsShown() end,
            setEnabled = function(on) db.shown = on; frame:SetShown(on) end,
            config = ToggleConfig,
        })
    end
    C_Timer.NewTicker(1, Refresh)
    print(TITLE .. " " .. T("loaded. /xpt toggles the window, /xpt reset starts a new session, /xpt config opens settings."))
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif not db then
        return
    elseif event == "QUEST_LOG_UPDATE" or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED"
        or event == "PLAYER_ENTERING_WORLD" then
        readyDirty = true
    elseif event == "PLAYER_XP_UPDATE" then
        local cur, max = UnitXP("player"), UnitXPMax("player")
        local gain
        if lastMax and max ~= lastMax then gain = (lastMax - (lastXP or 0)) + cur else gain = cur - (lastXP or cur) end
        lastXP, lastMax = cur, max
        AddGain(gain)
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local n = KillXPFromMessage(a1 or "")
        if n then killXP = killXP + n; killCount = killCount + 1; Push(recentKills, n) end
    elseif event == "QUEST_TURNED_IN" then
        local xp = tonumber(a2)
        if xp and xp > 0 then questXP = questXP + xp; questCount = questCount + 1; Push(recentQuests, xp) end
    elseif event == "PLAYER_LEVEL_UP" then
        lastXP, lastMax = UnitXP("player"), UnitXPMax("player")
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_XP_UPDATE", "CHAT_MSG_COMBAT_XP_GAIN",
    "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "QUEST_LOG_UPDATE", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    pcall(ev.RegisterEvent, ev, e)
end

SLASH_XPTRACKER1 = "/xpt"
SlashCmdList["XPTRACKER"] = function(msg)
    if not db then return end
    msg = (msg or ""):lower():match("^%s*(%S*)")
    if msg == "reset" then ResetSession(); print(TITLE .. " " .. T("Session reset"))
    elseif msg == "config" then ToggleConfig()
    else db.shown = not frame:IsShown(); frame:SetShown(db.shown) end
end
