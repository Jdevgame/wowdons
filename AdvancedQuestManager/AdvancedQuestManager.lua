-- Advanced Quest Manager: a window with your whole quest log. See which quests hold items in your bags,
-- group by zone, sort, pick many quests and abandon them in one go, track / untrack everything.
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Advanced Quest Manager"] = "Менеджер квестов",
    ["Sort: %s"] = "Сортировка: %s",
    ["level"] = "уровень", ["name"] = "название", ["items"] = "предметы",
    ["Levels"] = "Уровни",
    ["Items"] = "Предметы",
    ["Zones"] = "Локации",
    ["Collapse all"] = "Свернуть все",
    ["Expand all"] = "Развернуть все",
    ["Too hard (red)"] = "Слишком сложные (красные)",
    ["Hard (orange)"] = "Сложные (оранжевые)",
    ["Good (yellow)"] = "Подходящие (жёлтые)",
    ["Easy (green)"] = "Лёгкие (зелёные)",
    ["Trivial (grey)"] = "Мало опыта (серые)",
    ["With items in bags"] = "С предметами в сумках",
    ["Without items"] = "Без предметов",
    ["Select all"] = "Выбрать все",
    ["Select none"] = "Снять выбор",
    ["With items"] = "С предметами",
    ["Abandon selected (%d)"] = "Сбросить выбранные (%d)",
    ["Track all"] = "Отслеживать все",
    ["Untrack all"] = "Не отслеживать",
    ["Abandon %d quest(s)? Quest items will stay in your bags and the quests can be taken again later."] =
        "Сбросить квестов: %d? Предметы останутся в сумках, квесты можно будет взять заново.",
    ["Abandoned %d quest(s)"] = "Сброшено квестов: %d",
    ["Tracking: %d of %d"] = "Отслеживается: %d из %d",
    ["Quests: %d, with items: %d, selected: %d"] = "Квестов: %d, с предметами: %d, выбрано: %d",
    ["turn in"] = "сдать",
    ["Items in bags: %d"] = "Предметов в сумках: %d",
    ["Click: track / untrack"] = "Нажмите: отслеживать / не отслеживать",
    ["Tracked"] = "Отслеживается",
    ["Not tracked"] = "Не отслеживается",
    ["Not enough room to track more quests (%d tracked)"] = "Больше квестов отслеживать нельзя (отслеживается %d)",
    ["No quests"] = "Нет квестов",
    ["loaded. /aqm opens the quest manager."] = "загружен. /aqm - открыть менеджер квестов.",
    ["Reset position"] = "Сбросить позицию",
} })

local TITLE = "|cff7fd1ffAdvanced Quest Manager|r"
local DEFAULTS = { sort = "level", tab = "levels", collapsed = {} }
local db

local SORTS = { "level", "name", "items" }
local TABS = { { "levels", "Levels" }, { "items", "Items" }, { "zones", "Zones" } }
local ROW_H, VISIBLE = 20, 17
local LIST_W = 510

local frame, rows, scroll, header, summary, tabBtns
local allQuests = {}
local sel = {}        -- questID -> true
local view = {}       -- flat list of display entries
local offset = 0
local dirty = true
local btnAbandon

---------------------------------------------------------------------
-- Quest data (every call guarded: the client API differs between builds)
---------------------------------------------------------------------
local QL = C_QuestLog

local function IsTracked(q)
    if QL and QL.GetQuestWatchType then
        local ok, v = pcall(QL.GetQuestWatchType, q.id)
        if ok then return v ~= nil end
    end
    if QL and QL.IsQuestWatched then
        local ok, v = pcall(QL.IsQuestWatched, q.id)
        if ok then return v and true or false end
    end
    if IsQuestWatched then
        local ok, v = pcall(IsQuestWatched, q.index)
        if ok then return v and true or false end
    end
    return false
end

local function SetTracked(q, on)
    local f1 = QL and (on and QL.AddQuestWatch or (not on and QL.RemoveQuestWatch)) or nil
    if f1 then
        local ok, r = pcall(f1, q.id)
        if ok then return r ~= false end
    end
    local f = on and AddQuestWatch or RemoveQuestWatch
    if f then local ok, r = pcall(f, q.index); return ok and r ~= false end
    return false
end

-- number of quest items we hold for the quest's item objectives
local function ItemCount(questID)
    local n = 0
    if QL and QL.GetQuestObjectives then
        local ok, objs = pcall(QL.GetQuestObjectives, questID)
        if ok and type(objs) == "table" then
            for _, o in ipairs(objs) do
                if o.type == "item" and (o.numFulfilled or 0) > 0 then n = n + o.numFulfilled end
            end
        end
    end
    return n
end

local function ReadLog()
    local list = {}
    if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return list end
    -- quests under collapsed headers are not listed: open them once
    local needExpand
    for i = 1, (QL.GetNumQuestLogEntries() or 0) do
        local info = QL.GetInfo(i)
        if info and info.isHeader and info.isCollapsed then needExpand = true; break end
    end
    if needExpand and QL.ExpandQuestHeader then pcall(QL.ExpandQuestHeader, 0) end
    local zone = "?"
    for i = 1, (QL.GetNumQuestLogEntries() or 0) do
        local info = QL.GetInfo(i)
        if info then
            if info.isHeader then
                zone = info.title or "?"
            elseif info.questID and not info.isHidden and info.title then
                local q = { id = info.questID, index = i, title = info.title, level = info.level or 0, zone = zone }
                q.done = QL.IsComplete and QL.IsComplete(q.id) and true or false
                q.items = ItemCount(q.id)
                q.tracked = IsTracked(q)
                list[#list + 1] = q
            end
        end
    end
    return list
end

---------------------------------------------------------------------
-- Building the display list
---------------------------------------------------------------------
local stats = { total = 0, items = 0, tracked = 0 }

local function Less(mode)
    return function(a, b)
        if mode == "level" and a.level ~= b.level then return a.level < b.level end
        if mode == "items" and a.items ~= b.items then return a.items > b.items end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end
end

-- quest difficulty colour relative to the player's level
local function Difficulty(level)
    local pl = UnitLevel("player") or 1
    if not level or level <= 0 then return "yellow" end
    local diff = level - pl
    if diff >= 5 then return "red" end
    if diff >= 3 then return "orange" end
    if diff >= -2 then return "yellow" end
    local green = (GetQuestGreenRange and GetQuestGreenRange()) or 8
    if level > pl - green then return "green" end
    return "grey"
end

local LEVEL_GROUPS = {
    { "red", "Too hard (red)", "|cffff4040" },
    { "orange", "Hard (orange)", "|cffff8a3d" },
    { "yellow", "Good (yellow)", "|cffffd24d" },
    { "green", "Easy (green)", "|cff5cff8a" },
    { "grey", "Trivial (grey)", "|cff9a9aa5" },
}

local function Rebuild()
    dirty = false
    local list = ReadLog()
    allQuests = list
    local alive = {}
    stats.total, stats.items, stats.tracked = #list, 0, 0
    for _, q in ipairs(list) do
        alive[q.id] = true
        if q.items > 0 then stats.items = stats.items + 1 end
        if q.tracked then stats.tracked = stats.tracked + 1 end
    end
    for id in pairs(sel) do if not alive[id] then sel[id] = nil end end

    -- groups for the current tab: { key, label, color, quests }
    local groups = {}
    local mode = db.sort
    if db.tab == "levels" then
        local by = {}
        for _, q in ipairs(list) do
            local d = Difficulty(q.level)
            by[d] = by[d] or {}
            table.insert(by[d], q)
        end
        for _, g in ipairs(LEVEL_GROUPS) do
            if by[g[1]] then groups[#groups + 1] = { key = "levels:" .. g[1], label = T(g[2]), color = g[3], quests = by[g[1]] } end
        end
    elseif db.tab == "items" then
        local with, without = {}, {}
        for _, q in ipairs(list) do table.insert(q.items > 0 and with or without, q) end
        if #with > 0 then groups[#groups + 1] = { key = "items:with", label = T("With items in bags"), color = "|cffffd24d", quests = with } end
        if #without > 0 then groups[#groups + 1] = { key = "items:without", label = T("Without items"), color = "|cffc8c8d0", quests = without } end
    else
        local zones, order = {}, {}
        for _, q in ipairs(list) do
            if not zones[q.zone] then zones[q.zone] = {}; order[#order + 1] = q.zone end
            table.insert(zones[q.zone], q)
        end
        local here = (GetRealZoneText and GetRealZoneText()) or ""
        table.sort(order, function(a, b)
            if (a == here) ~= (b == here) then return a == here end
            return a < b
        end)
        for _, z in ipairs(order) do
            groups[#groups + 1] = { key = "zones:" .. z, label = z, color = (z == here) and "|cff5cff8a" or "|cffffd24d", quests = zones[z] }
        end
    end

    wipe(view)
    for _, g in ipairs(groups) do
        table.sort(g.quests, Less(mode))
        view[#view + 1] = { kind = "group", g = g, quests = g.quests }
        if not db.collapsed[g.key] then
            for _, q in ipairs(g.quests) do view[#view + 1] = { kind = "quest", q = q, showZone = (db.tab ~= "zones") } end
        end
    end
    view.groups = groups
    local maxOff = math.max(0, #view - VISIBLE)
    if offset > maxOff then offset = maxOff end
end

local function SelCount()
    local n = 0
    for _ in pairs(sel) do n = n + 1 end
    return n
end

---------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------
local function DoAbandon(ids)
    local n = #ids
    for i, id in ipairs(ids) do
        C_Timer.After(0.2 * (i - 1), function()
            pcall(function()
                if QL.SetSelectedQuest then QL.SetSelectedQuest(id) end
                if QL.SetAbandonQuest then QL.SetAbandonQuest() end
                if QL.AbandonQuest then QL.AbandonQuest() end
            end)
            sel[id] = nil
            dirty = true
        end)
    end
    C_Timer.After(0.2 * n + 0.3, function()
        dirty = true
        print(TITLE .. ": " .. T("Abandoned %d quest(s)"):format(n))
    end)
end

local pendingIDs = {}
StaticPopupDialogs["ADVANCEDQUESTMANAGER_ABANDON"] = {
    text = "%s",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() DoAbandon(pendingIDs) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function AskAbandon()
    wipe(pendingIDs)
    for id in pairs(sel) do pendingIDs[#pendingIDs + 1] = id end
    if #pendingIDs == 0 then return end
    StaticPopup_Show("ADVANCEDQUESTMANAGER_ABANDON",
        T("Abandon %d quest(s)? Quest items will stay in your bags and the quests can be taken again later."):format(#pendingIDs))
end

local function TrackAll(on)
    local list = ReadLog()
    local failed
    for _, q in ipairs(list) do
        if IsTracked(q) ~= on then
            if not SetTracked(q, on) then failed = true end
        end
    end
    if failed and on then
        local n = 0
        for _, q in ipairs(ReadLog()) do if IsTracked(q) then n = n + 1 end end
        print(TITLE .. ": " .. T("Not enough room to track more quests (%d tracked)"):format(n))
    end
    dirty = true
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
local function FontPath()
    if AddonLang.Get() == "ru" then return "Fonts\\ARIALN.TTF" end
    return select(1, GameFontNormal:GetFont())
end
local function Font(fs, size) fs:SetFont(FontPath(), size, "") end

-- flat, high-contrast button (the stock red ones are hard to read)
local function FlatBtn(parent, label, w, h, fn)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h or 24)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    b.fs = b:CreateFontString(nil, "OVERLAY")
    Font(b.fs, 12)
    b.fs:SetPoint("CENTER")
    b.fs:SetText(label or "")
    b.base = { 0.16, 0.24, 0.38 }
    local function Paint(hover)
        local c = b.base
        if not b:IsEnabled() then
            b:SetBackdropColor(0.12, 0.13, 0.16, 1); b:SetBackdropBorderColor(0.2, 0.2, 0.25, 1)
            b.fs:SetTextColor(0.45, 0.45, 0.5)
        else
            local k = hover and 1.35 or 1
            b:SetBackdropColor(math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k), 1)
            b:SetBackdropBorderColor(0.45, 0.6, 0.85, 1)
            b.fs:SetTextColor(1, 1, 1)
        end
    end
    b.Paint = Paint
    b:SetScript("OnEnter", function() Paint(true) end)
    b:SetScript("OnLeave", function() Paint(false) end)
    b:SetScript("OnEnable", function() Paint(false) end)
    b:SetScript("OnDisable", function() Paint(false) end)
    if fn then b:SetScript("OnClick", fn) end
    function b:SetLabel(t) self.fs:SetText(t) end
    function b:SetBase(r, g, bl) self.base = { r, g, bl }; Paint(false) end
    Paint(false)
    return b
end

local function GroupKeys()
    local keys = {}
    for _, g in ipairs(view.groups or {}) do keys[#keys + 1] = g.key end
    return keys
end

local function Redraw()
    if not frame or not frame:IsShown() then return end
    local nsel = SelCount()
    summary:SetText(T("Quests: %d, with items: %d, selected: %d"):format(stats.total, stats.items, nsel)
        .. "   " .. T("Tracking: %d of %d"):format(stats.tracked, stats.total))
    btnAbandon:SetLabel(T("Abandon selected (%d)"):format(nsel))
    if nsel > 0 then btnAbandon:Enable() else btnAbandon:Disable() end
    btnAbandon:SetBase(0.6, 0.16, 0.16)
    header.sort:SetLabel(T("Sort: %s"):format(T(db.sort)))
    for _, t in ipairs(tabBtns) do
        local on = (db.tab == t.id)
        t:SetBase(on and 0.2 or 0.12, on and 0.45 or 0.16, on and 0.75 or 0.24)
        t.fs:SetText((on and "|cffffffff" or "|cffb8c0d0") .. T(t.label) .. "|r")
    end
    local scrollMax = math.max(0, #view - VISIBLE)
    scroll:SetMinMaxValues(0, scrollMax)
    scroll:SetValue(offset)
    scroll:SetShown(scrollMax > 0)
    for i = 1, VISIBLE do
        local row, e = rows[i], view[offset + i]
        if not e then
            row:Hide()
        else
            row:Show()
            row.entry = e
            if e.kind == "group" then
                local all = #e.quests > 0
                for _, q in ipairs(e.quests) do if not sel[q.id] then all = false; break end end
                row.check:SetChecked(all)
                row.track:Hide()
                row.name:SetText(e.g.color .. (db.collapsed[e.g.key] and "[+] " or "[-] ") .. e.g.label .. "|r |cff8a8a99(" .. #e.quests .. ")|r")
                row.name:ClearAllPoints()
                row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
                row.name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                row.info:SetText("")
                row.bg:SetColorTexture(0.2, 0.25, 0.35, 0.55)
            else
                local q = e.q
                row.check:SetChecked(sel[q.id] and true or false)
                row.track:Show()
                row.track.fs:SetText(q.tracked and "|cff5cff8aT|r" or "|cff9a9aa5-|r")
                row.track:SetBase(q.tracked and 0.12 or 0.14, q.tracked and 0.3 or 0.16, q.tracked and 0.2 or 0.2)
                local suffix = q.done and ("  |cff5cff8a[" .. T("turn in") .. "]|r") or ""
                local zone = e.showZone and ("  |cff8a8a99" .. q.zone .. "|r") or ""
                row.name:SetText("|cffc8c8d0[" .. q.level .. "]|r " .. q.title .. suffix .. zone)
                row.name:ClearAllPoints()
                row.name:SetPoint("LEFT", row.track, "RIGHT", 4, 0)
                row.name:SetPoint("RIGHT", row.info, "LEFT", -4, 0)
                row.info:SetText(q.items > 0 and ("|cffffd24dx" .. q.items .. "|r") or "")
                row.bg:SetColorTexture(0.1, 0.12, 0.17, (offset + i) % 2 == 0 and 0.4 or 0.2)
            end
        end
    end
end

local function BuildFrame()
    frame = CreateFrame("Frame", "AdvancedQuestManagerFrame", UIParent, "BackdropTemplate")
    frame:SetSize(560, 560)
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(0.05, 0.06, 0.09, 0.97)
    frame:SetBackdropBorderColor(0.2, 0.25, 0.35, 1)
    frame:SetMovable(true); frame:EnableMouse(true); frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.point = { p, rp, x, y }
    end)
    if db.point then frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
    else frame:SetPoint("CENTER") end
    tinsert(UISpecialFrames, "AdvancedQuestManagerFrame") -- Escape closes it

    local title = frame:CreateFontString(nil, "OVERLAY")
    title:SetPoint("TOP", 0, -10); Font(title, 14)
    title:SetText("|cff7fd1ff" .. T("Advanced Quest Manager") .. "|r")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    -- tabs
    tabBtns = {}
    for i, t in ipairs(TABS) do
        local b = FlatBtn(frame, T(t[2]), 170, 26, function() db.tab = t[1]; offset = 0; dirty = true end)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * 176, -34)
        b.id, b.label = t[1], t[2]
        tabBtns[i] = b
    end

    -- second row: sort / collapse / expand
    header = {}
    header.sort = FlatBtn(frame, "", 190, 24, function()
        for i, m in ipairs(SORTS) do
            if m == db.sort then db.sort = SORTS[i % #SORTS + 1]; break end
        end
        dirty = true
    end)
    header.sort:SetPoint("TOPLEFT", 12, -66)
    local bc = FlatBtn(frame, T("Collapse all"), 150, 24, function()
        for _, k in ipairs(GroupKeys()) do db.collapsed[k] = true end
        offset = 0; dirty = true
    end)
    bc:SetPoint("LEFT", header.sort, "RIGHT", 8, 0)
    local be = FlatBtn(frame, T("Expand all"), 150, 24, function()
        wipe(db.collapsed); dirty = true
    end)
    be:SetPoint("LEFT", bc, "RIGHT", 8, 0)

    summary = frame:CreateFontString(nil, "OVERLAY")
    summary:SetPoint("TOPLEFT", 14, -98); Font(summary, 11)
    summary:SetTextColor(0.7, 0.72, 0.8)

    -- list
    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", 10, -116)
    list:SetSize(LIST_W, ROW_H * VISIBLE)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, d)
        offset = math.max(0, math.min(math.max(0, #view - VISIBLE), offset - d * 3))
        Redraw()
    end)
    rows = {}
    for i = 1, VISIBLE do
        local row = CreateFrame("Button", nil, list)
        row:SetSize(LIST_W, ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
        row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.check:SetSize(22, 22); row.check:SetPoint("LEFT", 2, 0)
        row.track = FlatBtn(row, "", 18, 18, nil)
        row.track:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY"); Font(row.name, 11)
        row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
        row.info = row:CreateFontString(nil, "OVERLAY"); Font(row.info, 11)
        row.info:SetPoint("RIGHT", row, "RIGHT", -6, 0); row.info:SetWidth(36); row.info:SetJustifyH("RIGHT")
        row.check:SetScript("OnClick", function(self)
            local e = row.entry
            if not e then return end
            if e.kind == "group" then
                for _, q in ipairs(e.quests) do sel[q.id] = self:GetChecked() and true or nil end
            else
                sel[e.q.id] = self:GetChecked() and true or nil
            end
            Redraw()
        end)
        row.track:SetScript("OnClick", function()
            local e = row.entry
            if e and e.kind == "quest" then SetTracked(e.q, not e.q.tracked); dirty = true end
        end)
        row.track:HookScript("OnEnter", function(self)
            local e = row.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(T("Click: track / untrack"), 1, 1, 1)
            if e and e.q then GameTooltip:AddLine(e.q.tracked and T("Tracked") or T("Not tracked"), 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end)
        row.track:HookScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function()
            local e = row.entry
            if e and e.kind == "group" then db.collapsed[e.g.key] = (not db.collapsed[e.g.key]) or nil; dirty = true end
        end)
        row:SetScript("OnEnter", function(self)
            local e = row.entry
            if not (e and e.kind == "quest") then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.q.title, 1, 0.82, 0)
            GameTooltip:AddLine(e.q.zone .. ", " .. e.q.level, 0.7, 0.7, 0.8)
            if e.q.items > 0 then GameTooltip:AddLine(T("Items in bags: %d"):format(e.q.items), 1, 0.82, 0.3) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = row
    end

    scroll = CreateFrame("Slider", nil, frame)
    scroll:SetOrientation("VERTICAL")
    scroll:SetPoint("TOPRIGHT", -10, -118)
    scroll:SetSize(10, ROW_H * VISIBLE - 4)
    scroll:SetObeyStepOnDrag(true); scroll:SetValueStep(1)
    local bgT = scroll:CreateTexture(nil, "BACKGROUND"); bgT:SetAllPoints(); bgT:SetColorTexture(0.1, 0.12, 0.17, 0.8)
    scroll:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local th = scroll:GetThumbTexture(); th:SetSize(10, 30); th:SetColorTexture(0.36, 0.5, 0.7, 1)
    scroll:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        if v ~= offset then offset = v; Redraw() end
    end)

    -- bottom buttons: two clean rows
    local y1, y2 = 44, 12
    local b1 = FlatBtn(frame, T("Select all"), 110, 26, function()
        for _, q in ipairs(allQuests) do sel[q.id] = true end
        Redraw()
    end)
    b1:SetPoint("BOTTOMLEFT", 12, y1)
    local b2 = FlatBtn(frame, T("Select none"), 110, 26, function() wipe(sel); Redraw() end)
    b2:SetPoint("LEFT", b1, "RIGHT", 6, 0)
    local b3 = FlatBtn(frame, T("With items"), 120, 26, function()
        wipe(sel)
        for _, q in ipairs(allQuests) do if q.items > 0 then sel[q.id] = true end end
        Redraw()
    end)
    b3:SetPoint("LEFT", b2, "RIGHT", 6, 0)
    btnAbandon = FlatBtn(frame, "", 190, 26, AskAbandon)
    btnAbandon:SetPoint("BOTTOMRIGHT", -12, y1)

    local b4 = FlatBtn(frame, T("Track all"), 150, 26, function() TrackAll(true) end)
    b4:SetPoint("BOTTOMLEFT", 12, y2)
    local b5 = FlatBtn(frame, T("Untrack all"), 150, 26, function() TrackAll(false) end)
    b5:SetPoint("LEFT", b4, "RIGHT", 6, 0)
    local b6 = FlatBtn(frame, T("Reset position"), 150, 26, function()
        db.point = nil; frame:ClearAllPoints(); frame:SetPoint("CENTER")
    end)
    b6:SetPoint("BOTTOMRIGHT", -12, y2)

    local acc = 0
    frame:SetScript("OnUpdate", function(_, el)
        acc = acc + el
        if acc < 0.2 then return end
        acc = 0
        if dirty then
            local ok = pcall(Rebuild)
            if not ok then dirty = false end
            Redraw()
        end
    end)
    frame:SetScript("OnShow", function() dirty = true end)
    frame:Hide()
end

local function Toggle()
    if not frame then return end
    frame:SetShown(not frame:IsShown())
end

---------------------------------------------------------------------
-- Init / events
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    AdvancedQuestManagerDB = AdvancedQuestManagerDB or {}
    db = AdvancedQuestManagerDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    local okSort
    for _, m in ipairs(SORTS) do if m == db.sort then okSort = true end end
    if not okSort then db.sort = "level" end
    local okTab
    for _, t in ipairs(TABS) do if t[1] == db.tab then okTab = true end end
    if not okTab then db.tab = "levels" end
    db.group = nil
    BuildFrame()
    if AddonHub then
        AddonHub.Register({
            id = "AdvancedQuestManager", name = "Advanced Quest Manager",
            icon = "Interface\\Icons\\INV_Misc_Book_08",
            isEnabled = function() return frame:IsShown() end,
            setEnabled = function(on) frame:SetShown(on) end,
            config = Toggle,
        })
    end
    print(TITLE .. " " .. T("loaded. /aqm opens the quest manager."))
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    else
        dirty = true
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED",
    "BAG_UPDATE_DELAYED", "ZONE_CHANGED_NEW_AREA", "QUEST_REMOVED", "QUEST_ACCEPTED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

SLASH_ADVANCEDQUESTMANAGER1 = "/aqm"
SLASH_ADVANCEDQUESTMANAGER2 = "/questmanager"
SlashCmdList["ADVANCEDQUESTMANAGER"] = function()
    if db then Toggle() end
end
