-- QuestRoute: an arrow in the middle of the screen that points to the next stop of the
-- shortest route through your quests (tracked ones by default) in the current zone.
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Quest route"] = "Маршрут по квестам",
    ["No quests to route"] = "Нет квестов для маршрута",
    ["Position unknown here"] = "Позиция здесь неизвестна",
    ["%d yd"] = "%d ярд.",
    ["Stop %d of %d"] = "Точка %d из %d",
    ["turn in"] = "сдать",
    ["Right-click: skip this stop"] = "ПКМ: пропустить точку",
    ["Drag to move"] = "Перетащите, чтобы двигать",
    ["Total: about %d yd"] = "Всего около %d ярд.",
    ["QuestRoute settings"] = "Настройки QuestRoute",
    ["Only tracked quests"] = "Только отслеживаемые квесты",
    ["Set map marker at the next stop"] = "Ставить маркер на карте на следующей точке",
    ["Lock position"] = "Закрепить окно",
    ["Finish the quest here"] = "Выполните квест здесь",
    ["Right-click to skip"] = "ПКМ: пропустить",
    ["Show travel button"] = "Показывать кнопку ускорения",
    ["Click: summon a mount"] = "Нажмите: призвать скакуна",
    ["Click: cast %s"] = "Нажмите: %s",
    ["Nothing to speed up travel"] = "Нечем ускорить путь",
    ["Already mounted or in travel form"] = "Уже верхом или в походной форме",
    ["Speeds up travel. You still have to move yourself."] = "Ускоряет путь. Бежать всё равно нужно самому.",
    ["Alert when a stop is reached"] = "Сигнал при прибытии в точку",
    ["Arrived: %s"] = "Прибыли: %s",
    ["Show route on the world map"] = "Показывать маршрут на карте мира",
    ["Reset position"] = "Сбросить позицию",
    ["Skip this stop"] = "Пропустить точку",
    ["Rebuild route"] = "Пересчитать маршрут",
    ["loaded. /qr turns it on/off, /qr config opens settings."] = "загружен. /qr включает и выключает, /qr config - настройки.",
    ["Previous stop (go back along the route)"] = "Назад: вернуться к прошлой точке маршрута",
    ["Skip to the next stop"] = "Вперёд: пропустить точку",
    ["No earlier stop to go back to"] = "Нет прошлой точки, к которой можно вернуться",
    ["Going back to: %s"] = "Возвращаемся к: %s",
    ["shown"] = "показан",
    ["hidden"] = "скрыт",
} })

local TITLE = "|cff5cc8ffQuestRoute|r"
local ARRIVE = 25        -- yards: closer than this counts as "reached"
local SKIP_SECONDS = 120 -- how long a reached / skipped stop stays out of the route
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local DEFAULTS = { shown = true, tracked = false, marker = false, locked = false, worldmap = true, alert = true, travel = true }
local db

local frame, arrow, nameText, distText, stepText, hintText
local route, current, routeMap = {}, 1, nil
local visited = {}
local routeKey = ""
local dirty = true
local markerKey, markerPlaced
local flashUntil = 0
local hold -- { id, done }: we reached this stop and wait until the quest there is finished or skipped
local history = {} -- ids of stops we left (skipped or reached), newest last: "back" walks through them
local pinned       -- id of a stop the player picked with "back": it becomes the next destination

---------------------------------------------------------------------
-- Quest data (all calls guarded: the client API differs between builds)
---------------------------------------------------------------------
local function CurrentMap()
    return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
end

local function PlayerXY(mapID)
    if not (mapID and C_Map.GetPlayerMapPosition) then return end
    local ok, p = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if ok and p and p.GetXY then
        local x, y = p:GetXY()
        if x and y and (x ~= 0 or y ~= 0) then return x, y end
    end
end

local function WorldSize(mapID)
    local w, h
    if C_Map.GetMapWorldSize then
        local ok, a, b = pcall(C_Map.GetMapWorldSize, mapID)
        if ok then w, h = a, b end
    end
    if not w or w <= 0 or not h or h <= 0 then w, h = 1000, 667 end
    return w, h
end

local function LogQuestIDs()
    local ids = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and not info.isHidden then
                ids[#ids + 1] = info.questID
            end
        end
    end
    return ids
end

local function IsTracked(qid)
    local ok, res = pcall(function()
        if C_QuestLog.GetQuestWatchType then return C_QuestLog.GetQuestWatchType(qid) ~= nil end
        if C_QuestLog.IsQuestWatched then return C_QuestLog.IsQuestWatched(qid) end
        return true
    end)
    if ok then return res and true or false end
    return true
end

local function QuestTitle(qid)
    local t = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(qid)
    return t or ("Quest " .. qid)
end

local function GatherStops(mapID)
    local stops, seen = {}, {}
    local now = GetTime()
    local function add(qid, x, y)
        if seen[qid] or not x or not y then return end
        if visited[qid] and visited[qid] > now then return end
        if db.tracked and not IsTracked(qid) then return end
        seen[qid] = true
        local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(qid)
        stops[#stops + 1] = { id = qid, title = QuestTitle(qid), x = x, y = y, done = done and true or false }
    end
    local ids = LogQuestIDs()
    local inLog = {}
    for _, q in ipairs(ids) do inLog[q] = true end

    if C_QuestLog.GetQuestsOnMap then
        local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
        if ok and type(list) == "table" then
            for _, q in ipairs(list) do
                if q.questID and inLog[q.questID] then add(q.questID, q.x, q.y) end
            end
        end
    end
    if C_QuestLog.GetNextWaypoint then -- quests without a pin on this map
        for _, qid in ipairs(ids) do
            if not seen[qid] then
                local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, qid)
                if ok and m == mapID then add(qid, x, y) end
            end
        end
    end
    return stops
end

---------------------------------------------------------------------
-- Route: nearest neighbour + 2-opt on an open path that starts at the player
---------------------------------------------------------------------
local function Solve(stops, sx, sy, w, h)
    local n = #stops
    if n <= 1 then return stops, 0 end
    local function dist(ax, ay, bx, by)
        local dx, dy = (ax - bx) * w, (ay - by) * h
        return math.sqrt(dx * dx + dy * dy)
    end
    local order, used = {}, {}
    local cx, cy = sx, sy
    for k = 1, n do
        local best, bd
        for i = 1, n do
            if not used[i] then
                local d = dist(cx, cy, stops[i].x, stops[i].y)
                if not bd or d < bd then best, bd = i, d end
            end
        end
        used[best] = true
        order[k] = stops[best]
        cx, cy = stops[best].x, stops[best].y
    end
    -- 2-opt: reverse order[i..j] while that shortens the path
    local improved, guard = true, 0
    while improved and guard < 50 do
        improved, guard = false, guard + 1
        for i = 1, n - 1 do
            for j = i + 1, n do
                local px, py = sx, sy
                if i > 1 then px, py = order[i - 1].x, order[i - 1].y end
                local a, b = order[i], order[j]
                local before = dist(px, py, a.x, a.y)
                local after = dist(px, py, b.x, b.y)
                local nx = order[j + 1]
                if nx then
                    before = before + dist(b.x, b.y, nx.x, nx.y)
                    after = after + dist(a.x, a.y, nx.x, nx.y)
                end
                if after < before - 0.5 then
                    local lo, hi = i, j
                    while lo < hi do
                        order[lo], order[hi] = order[hi], order[lo]
                        lo, hi = lo + 1, hi - 1
                    end
                    improved = true
                end
            end
        end
    end
    local total, px, py = 0, sx, sy
    for _, s in ipairs(order) do
        total = total + dist(px, py, s.x, s.y)
        px, py = s.x, s.y
    end
    return order, total
end

local totalYards = 0

local function Rebuild()
    dirty = false
    local mapID = CurrentMap()
    if mapID ~= routeMap then wipe(history); pinned = nil end -- another zone: old stops mean nothing
    routeMap = mapID
    if not mapID then route, current = {}, 1; return end
    local stops = GatherStops(mapID)
    local w, h = WorldSize(mapID)
    local px, py = PlayerXY(mapID)
    if not px and stops[1] then px, py = stops[1].x, stops[1].y end
    if px then
        route, totalYards = Solve(stops, px, py, w, h)
    else
        route, totalYards = stops, 0
    end
    current = 1
    if hold then
        for i, st in ipairs(route) do
            if st.id == hold.id then
                table.remove(route, i)
                table.insert(route, 1, st)
                break
            end
        end
    end
    if pinned then -- a stop picked with "back" goes first
        local found
        for i, st in ipairs(route) do
            if st.id == pinned then
                table.remove(route, i)
                table.insert(route, 1, st)
                found = true
                break
            end
        end
        if not found then pinned = nil end -- the quest is gone (handed in / abandoned)
    end
    local keyParts = {}
    for _, s in ipairs(stops) do keyParts[#keyParts + 1] = s.id .. (s.done and "d" or "") end
    table.sort(keyParts)
    routeKey = mapID .. "|" .. table.concat(keyParts, ",")
end

-- Cheap check: did the set of stops change? (called by a ticker)
local function CheckChanged()
    local mapID = CurrentMap()
    if mapID ~= routeMap then dirty = true; return end
    if not mapID then return end
    local stops = GatherStops(mapID)
    local keyParts = {}
    for _, s in ipairs(stops) do keyParts[#keyParts + 1] = s.id .. (s.done and "d" or "") end
    table.sort(keyParts)
    if mapID .. "|" .. table.concat(keyParts, ",") ~= routeKey then dirty = true end
end

---------------------------------------------------------------------
-- Map marker (optional)
---------------------------------------------------------------------
local function ApplyMarker()
    if not db.marker then
        if markerPlaced then
            pcall(function() C_Map.ClearUserWaypoint() end)
            markerPlaced, markerKey = false, nil
        end
        return
    end
    local s = route[current]
    if not s or not routeMap then return end
    local key = s.id .. ":" .. routeMap
    if key == markerKey then return end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(routeMap, s.x, s.y))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if ok then markerKey, markerPlaced = key, true end
end

---------------------------------------------------------------------
-- Route on the world map
---------------------------------------------------------------------
local mapOverlay
local mapLines, mapDots = {}, {}
local RefreshMap
local mapStage = "not run"

local function HideMapRoute()
    for _, l in ipairs(mapLines) do l:Hide() end
    for _, d in ipairs(mapDots) do d.tex:Hide(); d.num:Hide() end
end

-- The map may live in a different frame on some clients (e.g. a combined "Map & Quest Log"):
-- look for any visible frame that has a map canvas.
local mapHostName
local hostHooked = {}

local function IsMapHost(f)
    if type(f) ~= "table" then return false end
    local ok, res = pcall(function()
        return f.IsVisible and f:IsVisible() and f.GetMapID and (f.GetCanvas or (f.ScrollContainer and f.ScrollContainer.Child)) and true or false
    end)
    return ok and res
end

local nextScan = 0
local function FindMapHost()
    for _, name in ipairs({ "WorldMapFrame", "QuestLogFrame", "QuestMapFrame", "QuestLogMapFrame" }) do
        local f = _G[name]
        if IsMapHost(f) then mapHostName = name; return f end
    end
    if mapHostName and IsMapHost(_G[mapHostName]) then return _G[mapHostName] end
    if GetTime() < nextScan then return end
    nextScan = GetTime() + 4 -- scanning all globals is not free: do it at most every few seconds
    for name, f in pairs(_G) do
        if type(name) == "string" and name:find("Map", 1, true) and IsMapHost(f) then
            mapHostName = name
            return f
        end
    end
end

local function HostCanvas(host)
    if host.GetCanvas then return host:GetCanvas() end
    return host.ScrollContainer.Child
end

local function RefreshMapImpl()
    if not db then return end
    local host = FindMapHost()
    if not host then
        mapStage = "no visible map frame found"
        if mapOverlay then HideMapRoute() end
        return
    end
    if not hostHooked[host] and host.HookScript then
        hostHooked[host] = true
        host:HookScript("OnShow", function() RefreshMap() end)
    end
    if not db.worldmap or not frame or not frame:IsShown() or #route == 0
        or host:GetMapID() ~= routeMap then
        mapStage = ("hidden: worldmap=%s frame=%s route=%d shownMap=%s routeMap=%s"):format(tostring(db.worldmap),
            tostring(frame and frame:IsShown()), #route, tostring(host:GetMapID()), tostring(routeMap))
        HideMapRoute()
        return
    end
    local canvas = HostCanvas(host)
    if not mapOverlay then
        mapOverlay = CreateFrame("Frame", nil, canvas)
    end
    if mapOverlay:GetParent() ~= canvas then mapOverlay:SetParent(canvas) end
    mapOverlay:ClearAllPoints()
    mapOverlay:SetAllPoints(canvas)
    mapOverlay:SetFrameStrata(host:GetFrameStrata())
    mapOverlay:SetFrameLevel(math.min(canvas:GetFrameLevel() + 3000, 65000))
    mapOverlay:Show()
    local W, H = canvas:GetWidth(), canvas:GetHeight()
    local pts = {}
    local px, py = PlayerXY(routeMap)
    if px then pts[#pts + 1] = { x = px, y = py, player = true } end
    for i, s in ipairs(route) do pts[#pts + 1] = { x = s.x, y = s.y, n = i, done = s.done } end

    for i = 1, #pts - 1 do
        local l = mapLines[i]
        if not l then
            l = mapOverlay:CreateLine(nil, "ARTWORK")
            l:SetThickness(3)
            mapLines[i] = l
        end
        local a, b = pts[i], pts[i + 1]
        l:SetColorTexture(0.36, 0.78, 1, 0.85)
        l:SetStartPoint("TOPLEFT", mapOverlay, a.x * W, -a.y * H)
        l:SetEndPoint("TOPLEFT", mapOverlay, b.x * W, -b.y * H)
        l:Show()
    end
    for i = #pts, #mapLines do if i >= #pts then mapLines[i]:Hide() end end

    local used = 0
    for _, p in ipairs(pts) do
        if p.n then
            used = used + 1
            local d = mapDots[used]
            if not d then
                d = {}
                d.tex = mapOverlay:CreateTexture(nil, "OVERLAY")
                d.tex:SetSize(20, 20)
                local mask = mapOverlay:CreateMaskTexture()
                mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(d.tex)
                d.tex:AddMaskTexture(mask)
                d.num = mapOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                mapDots[used] = d
            end
            if p.n == current then d.tex:SetColorTexture(1, 0.82, 0.3, 1)
            elseif p.done then d.tex:SetColorTexture(0.36, 1, 0.54, 1)
            else d.tex:SetColorTexture(0.2, 0.5, 0.85, 1) end
            d.tex:ClearAllPoints()
            d.tex:SetPoint("CENTER", mapOverlay, "TOPLEFT", p.x * W, -p.y * H)
            d.num:ClearAllPoints()
            d.num:SetPoint("CENTER", d.tex, "CENTER", 0, 0)
            d.num:SetText(p.n)
            d.tex:Show(); d.num:Show()
        end
    end
    for i = used + 1, #mapDots do mapDots[i].tex:Hide(); mapDots[i].num:Hide() end
    mapStage = ("drawn: %d points, canvas %dx%d, overlay shown=%s visible=%s alpha=%.2f strata=%s level=%d | canvas strata=%s level=%d scale=%.2f | line1 shown=%s")
        :format(used, W, H, tostring(mapOverlay:IsShown()), tostring(mapOverlay:IsVisible()), mapOverlay:GetEffectiveAlpha(),
            mapOverlay:GetFrameStrata(), mapOverlay:GetFrameLevel(), canvas:GetFrameStrata(), canvas:GetFrameLevel(),
            canvas:GetEffectiveScale(), tostring(mapLines[1] and mapLines[1]:IsShown()))
end

local lastMapErr
RefreshMap = function()
    local ok, err = pcall(RefreshMapImpl)
    lastMapErr = (not ok) and tostring(err) or nil
end

local mapHooked = false
local function HookMap()
    if mapHooked or not (WorldMapFrame and WorldMapFrame.HookScript) then return end
    mapHooked = true
    WorldMapFrame:HookScript("OnShow", RefreshMap)
    pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", RefreshMap)
end

---------------------------------------------------------------------
-- Travel button: a secure button (your click is needed for every cast) that uses
-- the fastest travel option you have: mount first, then Ghost Wolf / Cheetah / Travel Form / Sprint.
---------------------------------------------------------------------
local TRAVEL_SPELLS = { 2645, 5118, 783, 2983 } -- Ghost Wolf, Aspect of the Cheetah, Travel Form, Sprint
local travelBtn, travelDirty = nil, true

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return (GetSpellInfo(id))
end
local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    return GetSpellTexture and GetSpellTexture(id)
end
local function SpellKnown(id)
    if IsPlayerSpell then return IsPlayerSpell(id) end
    return IsSpellKnown and IsSpellKnown(id)
end
local function HasAura(id)
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        return ok and a ~= nil
    end
    return false
end
local function HaveMount()
    if not (C_MountJournal and C_MountJournal.SummonByID and C_MountJournal.GetMountIDs and C_MountJournal.GetMountInfoByID) then return false end
    local ok, ids = pcall(C_MountJournal.GetMountIDs)
    if not ok or type(ids) ~= "table" then return false end
    for _, id in ipairs(ids) do
        local ok2, _, _, _, _, _, _, _, _, _, _, collected = pcall(C_MountJournal.GetMountInfoByID, id)
        if ok2 and collected then return true end
    end
    return false
end

-- returns macro, icon, tooltip text
local function BestTravel()
    if IsMounted and IsMounted() then return nil, nil, T("Already mounted or in travel form") end
    if HaveMount() then
        return "/run C_MountJournal.SummonByID(0)", "Interface\\Icons\\Ability_Mount_RidingHorse", T("Click: summon a mount")
    end
    for _, id in ipairs(TRAVEL_SPELLS) do
        if SpellKnown(id) then
            if HasAura(id) then return nil, SpellIcon(id), T("Already mounted or in travel form") end
            local name = SpellName(id)
            if name then return "/cast " .. name, SpellIcon(id), T("Click: cast %s"):format(name) end
        end
    end
    return nil, nil, T("Nothing to speed up travel")
end

local travelTip = ""
local function RefreshTravel()
    if not travelBtn then return end
    if InCombatLockdown() then travelDirty = true; return end
    travelDirty = false
    travelBtn:SetShown(db.travel and true or false)
    local macro, icon, tip = BestTravel()
    travelTip = tip or ""
    travelBtn:SetAttribute("type", "macro")
    travelBtn:SetAttribute("macrotext", macro or "")
    travelBtn.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    travelBtn.icon:SetDesaturated(macro == nil)
    travelBtn.icon:SetAlpha(macro and 1 or 0.5)
end

local function CreateTravelButton()
    travelBtn = CreateFrame("Button", "QuestRouteTravel", frame, "SecureActionButtonTemplate")
    travelBtn:SetSize(36, 36)
    travelBtn:SetPoint("LEFT", frame, "RIGHT", 4, 0)
    travelBtn:RegisterForClicks("AnyUp")
    pcall(travelBtn.RegisterForClicks, travelBtn, "AnyUp", "AnyDown")
    travelBtn.icon = travelBtn:CreateTexture(nil, "ARTWORK")
    travelBtn.icon:SetAllPoints()
    local hl = travelBtn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.2)
    travelBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(T("Quest route"), 0.36, 0.78, 1)
        GameTooltip:AddLine(travelTip, 1, 1, 1)
        GameTooltip:AddLine(T("Speeds up travel. You still have to move yourself."), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    travelBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    RefreshTravel()
end

---------------------------------------------------------------------
-- Arrow frame
---------------------------------------------------------------------
local function Remember(id)
    if not id then return end
    for i = #history, 1, -1 do if history[i] == id then table.remove(history, i) end end
    history[#history + 1] = id
    while #history > 30 do table.remove(history, 1) end
end

local function Skip()
    local s = route[current]
    if s then
        Remember(s.id)
        if pinned == s.id then pinned = nil end
        visited[s.id] = GetTime() + SKIP_SECONDS; hold = nil; dirty = true
    end
end

-- Go back along the route: the most recent stop we left becomes the next destination
local function GoBack()
    local cur = route[current]
    local tried = 0
    while #history > 0 and tried < 30 do
        tried = tried + 1
        local id = table.remove(history)
        if not (cur and cur.id == id) then
            pinned = id
            visited[id] = nil
            hold = nil
            dirty = true
            -- the stop is looked up after the rebuild; the title is shown by the arrow itself
            return
        end
    end
    pcall(print, TITLE .. ": " .. T("No earlier stop to go back to"))
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(T("Quest route"), 0.36, 0.78, 1)
    for i, s in ipairs(route) do
        local mark = (i == current) and "|cffffd24d>|r " or "   "
        local extra = s.done and (" |cff5cff8a(" .. T("turn in") .. ")|r") or ""
        GameTooltip:AddLine(("%s%d. %s%s"):format(mark, i, s.title, extra), 1, 1, 1)
    end
    if totalYards > 0 then
        GameTooltip:AddLine(T("Total: about %d yd"):format(totalYards), 0.6, 0.6, 0.7)
    end
    GameTooltip:AddLine(T("Right-click: skip this stop"), 0.6, 0.6, 0.6)
    GameTooltip:AddLine("< / >  " .. T("Previous stop (go back along the route)"), 0.6, 0.6, 0.6)
    GameTooltip:AddLine(T("Drag to move"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function SavePos()
    local p, _, rp, x, y = frame:GetPoint()
    db.point = { p, rp, x, y }
end

local function PlaceFrame()
    frame:ClearAllPoints()
    local pt = db.point
    if pt then
        frame:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

local function CreateFrameUI()
    frame = CreateFrame("Frame", "QuestRouteFrame", UIParent, "BackdropTemplate")
    frame:SetSize(210, 84)
    frame:SetFrameStrata("MEDIUM")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetClampedToScreen(true)
    PlaceFrame()

    arrow = frame:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(52, 52)
    arrow:SetPoint("LEFT", 12, 0)
    arrow:SetTexture("Interface\\AddOns\\QuestRoute\\arrow")

    nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nameText:SetPoint("TOPLEFT", arrow, "TOPRIGHT", 8, 2)
    nameText:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    nameText:SetJustifyH("LEFT"); nameText:SetHeight(28); nameText:SetJustifyV("TOP")

    distText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    distText:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -2)
    distText:SetJustifyH("LEFT")

    stepText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    stepText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 76, 6)
    stepText:SetJustifyH("LEFT")

    for _, fs in ipairs({ nameText, distText, stepText }) do
        local path, size = fs:GetFont()
        if AddonLang.Get() == "ru" then path = "Fonts\\ARIALN.TTF" end -- the default font has no Cyrillic glyphs on non-Russian clients
        if path then fs:SetFont(path, size, "OUTLINE") end
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 1)
    end

    local function NavBtn(text, x, tip, fn)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(22, 18)
        b:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", x, 5)
        b:SetText(text)
        b:SetScript("OnClick", fn)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(T(tip), 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    NavBtn(">", -6, "Skip to the next stop", Skip)
    NavBtn("<", -30, "Previous stop (go back along the route)", GoBack)

    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePos() end)
    frame:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Skip() end end)
    frame:SetScript("OnEnter", ShowTooltip)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local acc = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.05 then return end
        acc = 0
        if dirty then Rebuild(); ApplyMarker(); RefreshMap() end
        if travelDirty then RefreshTravel() end
        local s = route[current]
        if hold then
            -- waiting at a stop: release when the quest changed state (finished / handed in) or vanished
            local held
            for _, st in ipairs(route) do if st.id == hold.id then held = st; break end end
            if not held then
                hold = nil; dirty = true
            elseif held.done ~= hold.done then
                hold = nil; dirty = true
            else
                s = held
            end
        end
        if not s then
            arrow:SetAlpha(0.25)
            nameText:SetText("|cff8a8a99" .. T("No quests to route") .. "|r")
            distText:SetText("")
            stepText:SetText("")
            return
        end
        local suffix = s.done and ("  |cff5cff8a[" .. T("turn in") .. "]|r") or ""
        nameText:SetText(s.title .. suffix)
        if hold then
            arrow:SetVertexColor(1, 1, 1)
            arrow:SetAlpha(0.3)
            distText:SetText("|cffffd24d" .. T("Finish the quest here") .. "|r")
            stepText:SetText(T("Right-click to skip"))
            return
        end
        if GetTime() < flashUntil then
            arrow:SetVertexColor(0.3, 1, 0.4)
            arrow:SetAlpha(0.5 + 0.5 * math.abs(math.sin(GetTime() * 8)))
        else
            arrow:SetVertexColor(1, 1, 1)
            arrow:SetAlpha(1)
        end
        stepText:SetText(T("Stop %d of %d"):format(current, #route))
        local px, py = PlayerXY(routeMap)
        if not px then
            distText:SetText("|cff8a8a99" .. T("Position unknown here") .. "|r")
            return
        end
        local w, h = WorldSize(routeMap)
        local dx, dy = (s.x - px) * w, (s.y - py) * h
        local d = math.sqrt(dx * dx + dy * dy)
        distText:SetText(T("%d yd"):format(d))
        local facing = GetPlayerFacing and GetPlayerFacing()
        if facing then arrow:SetRotation(atan2(-dx, -dy) - facing) end
        if d < ARRIVE then
            hold = { id = s.id, done = s.done }
            Remember(s.id)
            if pinned == s.id then pinned = nil end
            if db.alert then
                flashUntil = GetTime() + 2
                pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE) or 619)
                if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
                    pcall(RaidNotice_AddMessage, RaidWarningFrame, T("Arrived: %s"):format(s.title), ChatTypeInfo["RAID_WARNING"])
                end
            end
        end
    end)
    frame:SetShown(db.shown)
    CreateTravelButton()
end

---------------------------------------------------------------------
-- Settings window
---------------------------------------------------------------------
local cfg
local function MakeCheck(parent, y, label, key, onChange)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", 14, y)
    cb.text = cb.text or cb.Text
    if cb.text then cb.text:SetText(T(label)) end
    cb:SetChecked(db[key] and true or false)
    cb:SetScript("OnClick", function(self)
        db[key] = self:GetChecked() and true or false
        if onChange then onChange() end
    end)
    return cb
end

local function ToggleConfig()
    if cfg then cfg:SetShown(not cfg:IsShown()); return end
    cfg = CreateFrame("Frame", "QuestRouteConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(300, 286)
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
    title:SetPoint("TOP", 0, -12)
    title:SetText(T("QuestRoute settings"))
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    MakeCheck(cfg, -40, "Only tracked quests", "tracked", function() dirty = true end)
    MakeCheck(cfg, -68, "Set map marker at the next stop", "marker", function() markerKey = nil; ApplyMarker() end)
    MakeCheck(cfg, -96, "Lock position", "locked")
    MakeCheck(cfg, -152, "Alert when a stop is reached", "alert")
    MakeCheck(cfg, -180, "Show travel button", "travel", function() RefreshTravel() end)
    MakeCheck(cfg, -124, "Show route on the world map", "worldmap", function() HideMapRoute(); RefreshMap() end)

    local function Btn(label, x, y, fn)
        local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
        b:SetSize(130, 24)
        b:SetPoint("BOTTOMLEFT", x, y)
        b:SetText(T(label))
        b:SetScript("OnClick", fn)
        return b
    end
    Btn("Reset position", 14, 40, function() db.point = nil; PlaceFrame() end)
    Btn("Skip this stop", 156, 40, Skip)
    Btn("Rebuild route", 14, 12, function() wipe(visited); hold = nil; dirty = true end)
end

---------------------------------------------------------------------
-- Init, events, slash
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    QuestRouteDB = QuestRouteDB or {}
    db = QuestRouteDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    if not db.allQuestsDefault then -- 1.4.5: route through all quests by default (the old default was "tracked only")
        db.allQuestsDefault = true
        db.tracked = false
    end

    CreateFrameUI()
    if AddonHub then
        AddonHub.Register({
            id = "QuestRoute", name = "QuestRoute",
            icon = "Interface\\Icons\\INV_Misc_Map_01",
            isEnabled = function() return frame:IsShown() end,
            setEnabled = function(on) db.shown = on; frame:SetShown(on); dirty = true end,
            config = ToggleConfig,
        })
    end
    HookMap()
    C_Timer.NewTicker(1.5, function() if frame:IsShown() then CheckChanged() end; RefreshMap() end)
    print(TITLE .. " " .. T("loaded. /qr turns it on/off, /qr config opens settings."))
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif event == "PLAYER_REGEN_ENABLED" or event == "SPELLS_CHANGED" or event == "UNIT_AURA"
        or event == "NEW_MOUNT_ADDED" or event == "PLAYER_MOUNT_DISPLAY_CHANGED" or event == "COMPANION_UPDATE" then
        travelDirty = true
    else
        dirty = true
        travelDirty = true
        if db then HookMap() end
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
    pcall(ev.RegisterEvent, ev, e)
end
for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED", "NEW_MOUNT_ADDED", "PLAYER_MOUNT_DISPLAY_CHANGED", "COMPANION_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")

SLASH_QUESTROUTE1 = "/qr"
SlashCmdList["QUESTROUTE"] = function(msg)
    if not db then return end
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "config" then
        ToggleConfig()
    elseif msg == "skip" or msg == "next" then
        Skip()
    elseif msg == "back" or msg == "prev" then
        GoBack()
    elseif msg == "refresh" then
        wipe(visited); hold = nil; dirty = true
    elseif msg == "debug" then
        RefreshMap()
        local mapID = CurrentMap()
        local n = 0
        if mapID and C_QuestLog.GetQuestsOnMap then
            local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
            n = ok and type(list) == "table" and #list or -1
        end
        print(TITLE, "map", tostring(mapID), "log quests", #LogQuestIDs(), "on map", n,
            "route", #route,
            "GetQuestsOnMap", tostring(C_QuestLog.GetQuestsOnMap ~= nil),
            "GetNextWaypoint", tostring(C_QuestLog.GetNextWaypoint ~= nil))
        local shownMap
        if WorldMapFrame and WorldMapFrame.GetMapID then shownMap = WorldMapFrame:GetMapID() end
        local canvas = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
        print(TITLE, "WorldMapFrame", tostring(WorldMapFrame ~= nil), "shown", tostring(WorldMapFrame and WorldMapFrame:IsShown()),
            "map shown/route", tostring(shownMap), tostring(routeMap),
            "canvas", canvas and ("%dx%d"):format(canvas:GetWidth(), canvas:GetHeight()) or "nil",
            "lines", #mapLines, "dots", #mapDots, "hooked", tostring(mapHooked),
            "worldmap opt", tostring(db.worldmap), "host", tostring(mapHostName), "error", tostring(lastMapErr))
        print(TITLE, "map stage:", mapStage)
    else
        db.shown = not frame:IsShown()
        frame:SetShown(db.shown)
        dirty = true
        print(TITLE .. ": " .. (db.shown and T("shown") or T("hidden")))
    end
end
