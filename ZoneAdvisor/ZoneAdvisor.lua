local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Mobs of level %d-%d"] = "Мобы уровня %d-%d",
    ["Skill %d-%d"] = "Навык %d-%d",
    ["Skill is maxed"] = "Навык максимальный",
    ["maxed"] = "максимум",
    ["good zone"] = "хорошая зона",
    ["no zone"] = "нет зоны",
    ["wrong zone"] = "не та зона",
    ["low reward"] = "малая награда",
    ["orange"] = "оранжевые",
    ["red"] = "красные",
    ["grey"] = "серые",
    ["poor"] = "слабые",
    ["so-so"] = "так себе",
    ["quests "] = "квесты ",
    ["Zones for your level"] = "Зоны для вашего уровня",
    ["drop ~%.2g%%"] = "дроп ~%.2g%%",
    ["drop"] = "дроп",
    ["vendor"] = "торговец",
    ["map marker set:"] = "маркер на карте поставлен:",
    ["map marker not available here, coordinates:"] = "маркер недоступен, координаты:",
    ["Recipes in "] = "Рецепты: ",
    ["Nothing here for your professions."] = "Здесь ничего для ваших профессий.",
    ["  (yours)"] = "  (ваша)",
    ["Hold Shift: other professions (%d)"] = "Shift: другие профессии (%d)",
    ["Click: full list and map marker"] = "Клик: полный список и маркер на карте",
    ["Click a recipe to put a marker on the map where it comes from."] = "Клик по рецепту ставит маркер на карте там, откуда он берётся.",
    ["Show other professions"] = "Показать другие профессии",
    ["Click: set a map marker"] = "Клик: поставить маркер",
    ["Recipes: "] = "Рецепты: ",
    ["lvl "] = "ур. ",
    ["Unknown zone"] = "Неизвестная зона",
    ["not zone-based"] = "не зависит от зоны",
    ["Good zones for this skill:"] = "Подходящие зоны для навыка:",
    ["Skill is at its cap - train the next rank."] = "Навык на пределе - выучите следующий ранг.",
    ["Quests"] = "Квесты",
    ["Questing at level "] = "Квесты на уровне ",
    ["Level progress: %d%% (%d%% left)"] = "Прогресс уровня: %d%% (осталось %d%%)",
    ["Recipes"] = "Рецепты",
    ["none for you - click for all"] = "для вас нет - клик: все",
    ["for your professions"] = "для ваших профессий",
    ["Mining"] = "Горное дело",
    ["Herbalism"] = "Травничество",
    ["Skinning"] = "Снятие шкур",
    ["Fishing"] = "Рыбная ловля",
    ["Cooking"] = "Кулинария",
    ["First Aid"] = "Первая помощь",
    ["Show these rows:"] = "Показывать строки:",
    ["Lock panel position"] = "Закрепить панель",
    ["Reset position"] = "Сбросить положение",
    ["locked"] = "закреплено",
    ["unlocked (drag to move)"] = "откреплено (перетащите)",
    ["Cooking does not depend on a zone: skill comes from recipes and ingredients."] = "Кулинария не зависит от зоны: навык растёт от рецептов и ингредиентов.",
    ["First Aid does not depend on a zone: craft bandages from cloth."] = "Первая помощь не зависит от зоны: делайте бинты из ткани.",
} })
local TITLE = "|cff33ccffZoneAdvisor|r"

local COLORS = {
    good = { 0.1, 0.8, 0.2 },
    ok   = { 0.95, 0.78, 0.1 },
    bad  = { 0.85, 0.15, 0.15 },
    idle = { 0.45, 0.45, 0.45 },
}
local QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local ROW_W, ROW_H = 220, 32

local db
local frame
local rows = {}

---------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------
local function Faction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Alliance" then return "A" elseif f == "Horde" then return "H" end
end

local function ZoneName(id)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    return (info and info.name) or (ZA_Zones[id] and ZA_Zones[id].name) or tostring(id)
end

local function AllowedFor(zone, fac)
    return not zone.f or not fac or zone.f == fac
end

-- Current zone: walk up the map hierarchy until we hit a zone from our table
local function CurrentZoneId()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local m = C_Map.GetBestMapForUnit("player")
    local guard = 0
    while m and m > 0 and guard < 8 do
        if ZA_Zones[m] then return m end
        local info = C_Map.GetMapInfo(m)
        m = info and info.parentMapID
        guard = guard + 1
    end
end

local function Range(z) return ("%d-%d"):format(z.min, z.max) end

---------------------------------------------------------------------
-- Skinning: by mob level
---------------------------------------------------------------------
local function SkinReq(L)
    if L <= 10 then return 1 elseif L < 20 then return (L - 10) * 10 else return L * 5 end
end

local function SkinBand(skill)
    local hi = 1
    for L = 1, 60 do if SkinReq(L) <= skill then hi = L end end
    local lo = math.max(1, math.ceil(skill / 5) - 2)
    if lo > hi then lo = hi end
    return lo, hi
end

---------------------------------------------------------------------
-- Evaluation. Each returns: state, status text, {zone ids}, header text
---------------------------------------------------------------------
local function SortByCenter(list, center)
    table.sort(list, function(a, b)
        local za, zb = ZA_Zones[a], ZA_Zones[b]
        return math.abs((za.min + za.max) / 2 - center) < math.abs((zb.min + zb.max) / 2 - center)
    end)
end

local function EvalGather(key, skill, zoneId)
    local fac = Faction()
    local list = {}
    local header
    if key == "skinning" then
        local lo, hi = SkinBand(skill)
        header = (T("Mobs of level %d-%d")):format(lo, hi)
        for id, z in pairs(ZA_Zones) do
            if AllowedFor(z, fac) and z.min <= hi and z.max >= lo then list[#list + 1] = id end
        end
        SortByCenter(list, (lo + hi) / 2)
    else
        local brackets = ZA_Brackets[key] or {}
        for _, b in ipairs(brackets) do
            if skill >= b[1] and skill < b[2] then
                header = (T("Skill %d-%d")):format(b[1], b[2] - 1)
                for _, id in ipairs(b[3]) do
                    if ZA_Zones[id] and AllowedFor(ZA_Zones[id], fac) then list[#list + 1] = id end
                end
            end
        end
    end
    if skill >= 300 then return "idle", T("maxed"), {}, T("Skill is maxed") end
    local here = false
    for _, id in ipairs(list) do if id == zoneId then here = true end end
    if here then return "good", T("good zone"), list, header end
    if not zoneId then return "idle", T("no zone"), list, header end
    return "bad", T("wrong zone"), list, header
end

local function EvalQuests(level, zoneId)
    local fac = Faction()
    local trivial = level - (GetQuestGreenRange and GetQuestGreenRange() or 7)
    local function state(z)
        if level >= z.min - 1 and level <= z.max then return "good" end
        if level < z.min - 1 and level >= z.min - 3 then return "ok", T("orange") end
        if level < z.min - 3 then return "bad", T("red") end
        if z.max >= trivial then return "ok", T("low reward") end
        return "bad", T("grey")
    end
    local list = {}
    for id, z in pairs(ZA_Zones) do
        if AllowedFor(z, fac) and state(z) == "good" then list[#list + 1] = id end
    end
    SortByCenter(list, level)
    if #list == 0 then -- nothing matches: show the closest zones by level
        local all = {}
        for id, z in pairs(ZA_Zones) do if AllowedFor(z, fac) then all[#all + 1] = id end end
        SortByCenter(all, level)
        for i = 1, math.min(3, #all) do list[i] = all[i] end
    end
    if not zoneId then return "idle", T("no zone"), list, T("Zones for your level") end
    local st, why = state(ZA_Zones[zoneId])
    local texts = { good = T("good zone"), ok = why or T("so-so"), bad = T("quests ") .. (why or T("poor")) }
    return st, texts[st], list, T("Zones for your level")
end

---------------------------------------------------------------------
-- Detect the player's professions
---------------------------------------------------------------------
-- Detection is tolerant: skill line ID first, then the icon, then the English name.
local NAME_KEYS = { mining = 186, herbalism = 182, skinning = 393, fishing = 356, cooking = 185, ["first aid"] = 129 }
local ICON_IDS = { [136248] = 186, [136246] = 182, [134366] = 393, [136245] = 356, [133971] = 185, [135966] = 129 }

local function DefFor(skillLine, name, icon)
    local def = skillLine and ZA_Professions[skillLine]
    if def then return def end
    if icon and ICON_IDS[icon] then return ZA_Professions[ICON_IDS[icon]] end
    local id = name and NAME_KEYS[name:lower()]
    return id and ZA_Professions[id]
end

local function GetAllProfessions()
    local out, seen = {}, {}
    local function add(def, name, icon, rank, maxRank)
        if not def or seen[def.key] then return end
        seen[def.key] = true
        out[#out + 1] = { key = def.key, name = name, icon = icon or def.icon, zoneless = def.zoneless,
                          rank = rank or 0, maxRank = maxRank or 0 }
    end
    if GetProfessions then
        local idx = { GetProfessions() }
        for i = 1, 5 do
            local p = idx[i]
            if p then
                local name, icon, rank, maxRank, _, _, skillLine = GetProfessionInfo(p)
                add(DefFor(skillLine, name, icon), name, icon, rank, maxRank)
            end
        end
    end
    -- classic-style skill list: secondary professions may only appear here
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
            if name and not isHeader then add(DefFor(nil, name, nil), name, nil, rank, maxRank) end
        end
    end
    return out
end

-- only the rows the player has not switched off in the configuration
local function GetMyProfessions()
    local out = {}
    for _, p in ipairs(GetAllProfessions()) do
        if not (db and db.hidden and db.hidden[p.key]) then out[#out + 1] = p end
    end
    return out
end

local function DumpProfessions()
    print(TITLE, "raw professions:")
    if GetProfessions then
        local idx = { GetProfessions() }
        for i = 1, 5 do
            local p = idx[i]
            if p then
                local name, icon, rank, maxRank, _, _, skillLine = GetProfessionInfo(p)
                print(("  slot %d: %s | skillLine %s | icon %s | %s/%s"):format(i, tostring(name), tostring(skillLine), tostring(icon), tostring(rank), tostring(maxRank)))
            else
                print(("  slot %d: -"):format(i))
            end
        end
    else
        print("  GetProfessions not available")
    end
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
            if name and not isHeader then print(("  skill: %s %s/%s"):format(name, tostring(rank), tostring(maxRank))) end
        end
    end
end

---------------------------------------------------------------------
-- UI
---------------------------------------------------------------------
local FLAT = "Interface\\Buttons\\WHITE8X8"
local HEADER_H = 32
local ADDON_ICON = "Interface\\AddOns\\ZoneAdvisor\\icon"

local function NewRow(i)
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(ROW_W, ROW_H)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -(HEADER_H + 6) - (i - 1) * (ROW_H + 4))
    row:EnableMouse(true)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0.10, 0.11, 0.15, 0.95)

    row.stripe = row:CreateTexture(nil, "BORDER")
    row.stripe:SetPoint("TOPLEFT")
    row.stripe:SetPoint("BOTTOMLEFT")
    row.stripe:SetWidth(4)

    row.glow = row:CreateTexture(nil, "BORDER")
    row.glow:SetPoint("TOPLEFT", 4, 0)
    row.glow:SetPoint("BOTTOMRIGHT")
    row.glow:SetColorTexture(1, 1, 1, 0.05)

    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.07)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", 11, 2)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 7, 1)
    row.name:SetJustifyH("LEFT")

    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.status:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
    row.status:SetJustifyH("LEFT")

    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.value:SetPoint("RIGHT", -8, 3)
    row.value:SetJustifyH("RIGHT")

    row.barBg = row:CreateTexture(nil, "ARTWORK")
    row.barBg:SetPoint("BOTTOMLEFT", 4, 0)
    row.barBg:SetPoint("BOTTOMRIGHT", 0, 0)
    row.barBg:SetHeight(3)
    row.barBg:SetColorTexture(0, 0, 0, 0.6)
    row.bar = row:CreateTexture(nil, "OVERLAY")
    row.bar:SetPoint("BOTTOMLEFT", 4, 0)
    row.bar:SetHeight(3)

    -- drag the whole panel by its rows
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local p, _, rp, x, y = frame:GetPoint()
        db.point = { p, rp, x, y }
    end)
    row:SetScript("OnDragStart", function(self) self.dragging = true; if not db.locked then frame:StartMoving() end end)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" and not self.dragging and self.click then self.click() end
        self.dragging = false
    end)
    local function ShowTip(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end
    row:SetScript("OnEnter", function(self)
        ShowTip(self)
        pcall(self.RegisterEvent, self, "MODIFIER_STATE_CHANGED")   -- Shift reveals more in some tooltips
    end)
    row:SetScript("OnEvent", function(self) if GameTooltip:GetOwner() == self then ShowTip(self) end end)
    row:SetScript("OnLeave", function(self)
        pcall(self.UnregisterEvent, self, "MODIFIER_STATE_CHANGED")
        GameTooltip_Hide()
    end)
    return row
end

local STATE_TEXT = { good = "Great place", ok = "Acceptable", bad = "Move on", idle = "" }

local function SetRow(i, state, icon, name, status, value, frac, tipFn, clickFn)
    local row = rows[i] or NewRow(i)
    rows[i] = row
    local c = COLORS[state] or COLORS.idle
    row.stripe:SetColorTexture(c[1], c[2], c[3], 1)
    row.glow:SetColorTexture(c[1], c[2], c[3], state == "good" and 0.14 or 0.06)
    row.bar:SetColorTexture(c[1], c[2], c[3], 1)
    row.status:SetTextColor(c[1] + 0.15, c[2] + 0.15, c[3] + 0.15)
    row.icon:SetTexture(icon)
    row.icon:SetDesaturated(state == "idle")
    row.name:SetText(name)
    row.status:SetText(status)
    row.value:SetText(value or "")
    row.value:SetTextColor(c[1] + 0.2, c[2] + 0.2, c[3] + 0.2)
    row.name:SetWidth(ROW_W - 90)
    local w = (ROW_W - 4) * math.max(0, math.min(1, frac or 0))
    row.bar:SetWidth(math.max(0.01, w))
    row.bar:SetShown(w > 0)
    row.tip = tipFn
    row.click = clickFn
    row:Show()
end

local function ZoneLines(tt, list, zoneId, limit)
    for i = 1, math.min(#list, limit or 8) do
        local id = list[i]
        local z = ZA_Zones[id]
        local here = (id == zoneId)
        tt:AddLine(((here and "|cff33ff33> |r" or "  ") .. "%s |cff999999(%s)|r"):format(ZoneName(id), Range(z)), 1, 1, 1)
    end
    if #list > (limit or 8) then tt:AddLine(("  ...+%d"):format(#list - (limit or 8)), 0.6, 0.6, 0.6) end
end


-- Recipes that drop (or are sold) in the current zone; data in Recipes.lua
local RECIPE_ICON = "Interface\\Icons\\INV_Scroll_03"
local KEY_NAMES = { cooking = "cooking", firstaid = "first aid", fishing = "fishing" }
local function MyCraftNames()
    local set = {}
    -- primary and secondary professions reported by the game
    if GetProfessions then
        for _, idx in ipairs({ GetProfessions() }) do
            local name = idx and GetProfessionInfo(idx)
            if name then set[name:lower()] = true end
        end
    end
    -- recognised secondary professions (also found through the skill list)
    for _, p in ipairs(GetAllProfessions()) do
        if p.name then set[p.name:lower()] = true end
        if KEY_NAMES[p.key] then set[KEY_NAMES[p.key]] = true end
    end
    -- classic-style skill list: every learned profession, primary or secondary
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() do
            local name, isHeader = GetSkillLineInfo(i)
            if name and not isHeader then set[name:lower()] = true end
        end
    end
    return set
end

local function RecipesHere(zoneId)
    local z = zoneId and ZA_Zones[zoneId]
    local list = z and ZA_RecipeDrops and ZA_RecipeDrops[z.name]
    if not list then return nil end
    local mine = MyCraftNames()
    local info = { list = list, mine = mine, mineCount = 0, otherCount = 0 }
    for _, e in ipairs(list) do
        if mine[e[3]:lower()] then info.mineCount = info.mineCount + 1 else info.otherCount = info.otherCount + 1 end
    end
    return info
end

-- groups entries by profession; own professions first
local function GroupRecipes(info, includeOthers)
    local byProf, order = {}, {}
    for _, e in ipairs(info.list) do
        local isMine = info.mine[e[3]:lower()]
        if isMine or includeOthers then
            if not byProf[e[3]] then byProf[e[3]] = {}; order[#order + 1] = e[3] end
            table.insert(byProf[e[3]], e)
        end
    end
    table.sort(order, function(a, b)
        local ma, mb = info.mine[a:lower()] and 0 or 1, info.mine[b:lower()] and 0 or 1
        if ma ~= mb then return ma < mb end
        return a < b
    end)
    for _, list in pairs(byProf) do
        table.sort(list, function(a, b)   -- drops first, best chance first
            if a[4] ~= b[4] then return a[4] == "D" end
            return (a[5] or 0) > (b[5] or 0)
        end)
    end
    return byProf, order
end

local function SourceText(e)
    if e[4] == "D" then return (e[5] and e[5] > 0) and (T("drop ~%.2g%%")):format(e[5]) or T("drop") end
    return T("vendor")
end

local function SetWaypoint(zoneId, e)
    local x, y = e[6], e[7]
    if not (zoneId and x and y) then return end
    local ok = false
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        ok = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(zoneId, x / 100, y / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
    end
    print(TITLE, ok and T("map marker set:") or T("map marker not available here, coordinates:"),
        ("%s - %s (%s %.1f, %.1f)"):format(e[2], e[8] or "?", ZoneName(zoneId), x, y))
end

local function RecipeTooltip(tt, info, zoneId)
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    tt:AddLine(T("Recipes in ") .. ZoneName(zoneId), 1, 0.82, 0)
    local byProf, order = GroupRecipes(info, shift)
    if info.mineCount == 0 then
        tt:AddLine(T("Nothing here for your professions."), 0.7, 0.7, 0.7)
    end
    for _, prof in ipairs(order) do
        local mineProf = info.mine[prof:lower()]
        local list, cap = byProf[prof], mineProf and 10 or 3
        tt:AddLine(" ")
        if mineProf then tt:AddLine(prof .. T("  (yours)"), 0.3, 1, 0.5) else tt:AddLine(prof, 0.55, 0.55, 0.65) end
        for i = 1, math.min(#list, cap) do
            local e = list[i]
            local r, g, b = 1, 1, 1
            if e[4] == "V" then r, g, b = 0.75, 0.75, 0.85 end
            tt:AddDoubleLine("   " .. e[2], SourceText(e), r, g, b, 0.6, 0.6, 0.6)
        end
        if #list > cap then tt:AddLine(("   ...+%d"):format(#list - cap), 0.6, 0.6, 0.6) end
    end
    tt:AddLine(" ")
    if not shift and info.otherCount > 0 then
        tt:AddLine((T("Hold Shift: other professions (%d)")):format(info.otherCount), 0.6, 0.6, 0.8)
    end
    tt:AddLine(T("Click: full list and map marker"), 0.6, 0.6, 0.8)
end

-- Click window: every recipe is a button that puts a marker on the map
local recWin, recBtns = nil, {}
local RefreshRecipeWindow

local function CreateRecipeWindow()
    recWin = CreateFrame("Frame", "ZoneAdvisorRecipes", UIParent, "BackdropTemplate")
    recWin:SetSize(380, 420)
    recWin:SetPoint("CENTER", 200, 0)
    recWin:SetFrameStrata("DIALOG")
    recWin:SetMovable(true)
    recWin:EnableMouse(true)
    recWin:RegisterForDrag("LeftButton")
    recWin:SetScript("OnDragStart", recWin.StartMoving)
    recWin:SetScript("OnDragStop", recWin.StopMovingOrSizing)
    recWin:SetClampedToScreen(true)
    if recWin.SetBackdrop then
        recWin:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
        recWin:SetBackdropColor(0.05, 0.06, 0.09, 0.97)
        recWin:SetBackdropBorderColor(0.30, 0.38, 0.55, 1)
    end
    recWin:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "ZoneAdvisorRecipes") end

    recWin.title = recWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    recWin.title:SetPoint("TOPLEFT", 14, -12)
    local close = CreateFrame("Button", nil, recWin, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    local hint = recWin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 14, -36)
    hint:SetText(T("Click a recipe to put a marker on the map where it comes from."))

    local cb = CreateFrame("CheckButton", nil, recWin, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", 10, -52)
    local cbText = recWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cbText:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cbText:SetText(T("Show other professions"))
    cb:SetScript("OnClick", function(self)
        db.showOtherRecipes = self:GetChecked() and true or false
        RefreshRecipeWindow()
    end)
    recWin.cb = cb

    local sf = CreateFrame("ScrollFrame", "ZoneAdvisorRecipesScroll", recWin, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 10, -80)
    sf:SetPoint("BOTTOMRIGHT", -30, 10)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(330, 10)
    sf:SetScrollChild(content)
    recWin.content = content
end

local function RecipeButton(i)
    local b = recBtns[i]
    if b then return b end
    b = CreateFrame("Button", nil, recWin.content)
    b:SetSize(330, 18)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.08)
    b.left = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.left:SetPoint("LEFT", 4, 0)
    b.left:SetJustifyH("LEFT")
    b.left:SetWidth(215)
    b.left:SetWordWrap(false)
    b.right = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.right:SetPoint("RIGHT", -4, 0)
    b.right:SetJustifyH("RIGHT")
    b.right:SetWidth(105)
    b.right:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e[2], 1, 0.82, 0)
        GameTooltip:AddLine(e[3] .. " - " .. SourceText(e), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(("%s at %.1f, %.1f"):format(e[8] or "?", e[6] or 0, e[7] or 0), 1, 1, 1)
        GameTooltip:AddLine(T("Click: set a map marker"), 0.3, 1, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", function(self) if self.entry then SetWaypoint(recWin.zoneId, self.entry) end end)
    recBtns[i] = b
    return b
end

RefreshRecipeWindow = function()
    if not recWin or not recWin:IsShown() then return end
    local zoneId = recWin.zoneId
    local info = RecipesHere(zoneId)
    recWin.title:SetText(T("Recipes: ") .. (zoneId and ZoneName(zoneId) or "?"))
    recWin.cb:SetChecked(db.showOtherRecipes and true or false)
    local n, y = 0, 0
    local function Line(text, r, g, b)
        n = n + 1
        local btn = RecipeButton(n)
        btn.entry = nil
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 0, -y)
        btn.left:SetText(text)
        btn.left:SetTextColor(r, g, b)
        btn.right:SetText("")
        btn:EnableMouse(false)
        btn:Show()
        y = y + 20
    end
    if info then
        local byProf, order = GroupRecipes(info, db.showOtherRecipes)
        if #order == 0 then Line(T("Nothing here for your professions."), 0.7, 0.7, 0.7) end
        for _, prof in ipairs(order) do
            Line(prof .. (info.mine[prof:lower()] and T("  (yours)") or ""),
                 info.mine[prof:lower()] and 0.3 or 0.6, info.mine[prof:lower()] and 1 or 0.6, info.mine[prof:lower()] and 0.5 or 0.7)
            for _, e in ipairs(byProf[prof]) do
                n = n + 1
                local btn = RecipeButton(n)
                btn.entry = e
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", 0, -y)
                btn.left:SetText(e[2])
                btn.left:SetTextColor(e[4] == "V" and 0.75 or 1, e[4] == "V" and 0.75 or 1, e[4] == "V" and 0.85 or 1)
                btn.right:SetText(SourceText(e))
                btn:EnableMouse(true)
                btn:Show()
                y = y + 18
            end
        end
    end
    for i = n + 1, #recBtns do recBtns[i]:Hide() end
    recWin.content:SetHeight(math.max(10, y))
end

local function ToggleRecipeWindow(zoneId)
    if not recWin then CreateRecipeWindow() end
    if recWin:IsShown() and recWin.zoneId == zoneId then recWin:Hide() return end
    recWin.zoneId = zoneId
    recWin:Show()
    RefreshRecipeWindow()
end

local function Update()
    if not frame or not db then return end
    local zoneId = CurrentZoneId()
    local level = UnitLevel("player") or 1
    local shown = 0

    -- header: where you are
    if zoneId then
        frame.zone:SetText(ZoneName(zoneId))
        frame.range:SetText(T("lvl ") .. Range(ZA_Zones[zoneId]))
    else
        frame.zone:SetText((GetZoneText and GetZoneText() ~= "" and GetZoneText()) or T("Unknown zone"))
        frame.range:SetText("")
    end

    for _, p in ipairs(GetMyProfessions()) do
        local state, status, list, header
        if p.zoneless then
            state, status, list, header = "idle", T("not zone-based"), {}, T(ZA_ZonelessNote[p.key])
        else
            state, status, list, header = EvalGather(p.key, p.rank, zoneId)
        end
        shown = shown + 1
        local frac = (p.maxRank and p.maxRank > 0) and (p.rank / p.maxRank) or 0
        local text = (state == "good" and T("good zone")) or status
        SetRow(shown, state, p.icon, p.name, text, ("%d/%d"):format(p.rank, p.maxRank), frac, function(tt)
            tt:AddLine(p.name .. " " .. p.rank .. "/" .. p.maxRank, 1, 0.82, 0)
            tt:AddLine(status, COLORS[state][1], COLORS[state][2], COLORS[state][3])
            if header then tt:AddLine(header, 0.7, 0.7, 0.7, true) end
            if #list > 0 then
                tt:AddLine(" ")
                tt:AddLine(T("Good zones for this skill:"), 0.2, 0.8, 1)
                ZoneLines(tt, list, zoneId, 9)
            end
            if p.rank >= p.maxRank and p.maxRank < 300 then
                tt:AddLine(" ")
                tt:AddLine(T("Skill is at its cap - train the next rank."), 1, 0.5, 0.2)
            end
        end)
    end

    if not (db.hidden and db.hidden.quests) then
    local state, status, list, header = EvalQuests(level, zoneId)
    shown = shown + 1
    local xp, xpMax = UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 0
    local xpFrac = (xpMax and xpMax > 0) and (xp / xpMax) or 0
    SetRow(shown, state, QUEST_ICON, T("Quests"), status, T("lvl ") .. level, xpFrac, function(tt)
        tt:AddLine(T("Questing at level ") .. level, 1, 0.82, 0)
        tt:AddLine(status, COLORS[state][1], COLORS[state][2], COLORS[state][3])
        if zoneId then tt:AddLine(ZoneName(zoneId) .. " (" .. Range(ZA_Zones[zoneId]) .. ")", 0.7, 0.7, 0.7) end
        if xpMax and xpMax > 0 then tt:AddLine((T("Level progress: %d%% (%d%% left)")):format(xpFrac * 100, 100 - math.floor(xpFrac * 100)), 0.6, 0.6, 1) end
        if #list > 0 and state ~= "good" then
            tt:AddLine(" ")
            tt:AddLine(header .. ":", 0.2, 0.8, 1)
            ZoneLines(tt, list, zoneId, 6)
        end
    end)

    end

    if not (db.hidden and db.hidden.recipes) then
        local info = RecipesHere(zoneId)
        if info then
            shown = shown + 1
            local state, status = "idle", T("none for you - click for all")
            if info.mineCount > 0 then state, status = "good", T("for your professions") end
            SetRow(shown, state, RECIPE_ICON, T("Recipes"), status, tostring(info.mineCount), 0,
                function(tt) RecipeTooltip(tt, info, zoneId) end,
                function() ToggleRecipeWindow(zoneId) end)
        end
    end

    for i = shown + 1, #rows do rows[i]:Hide() end
    if recWin and recWin:IsShown() and recWin.zoneId ~= zoneId then recWin.zoneId = zoneId; RefreshRecipeWindow() end
    frame:SetSize(ROW_W + 12, HEADER_H + 10 + shown * (ROW_H + 4))
end

local function CreateFrameUI()
    frame = CreateFrame("Frame", "ZoneAdvisorFrame", UIParent, "BackdropTemplate")
    frame:SetSize(ROW_W + 12, 60)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:SetFrameStrata("MEDIUM")
    if frame.SetBackdrop then
        frame:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
        frame:SetBackdropColor(0.04, 0.05, 0.08, 0.92)
        frame:SetBackdropBorderColor(0.30, 0.38, 0.55, 1)
    end

    -- header
    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetSize(22, 22)
    logo:SetPoint("TOPLEFT", 7, -5)
    logo:SetTexture(ADDON_ICON)
    frame.zone = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.zone:SetPoint("TOPLEFT", logo, "TOPRIGHT", 6, 0)
    frame.zone:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    frame.zone:SetJustifyH("LEFT")
    frame.range = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.range:SetPoint("TOPLEFT", frame.zone, "BOTTOMLEFT", 0, -1)
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 6, -(HEADER_H + 1))
    line:SetPoint("TOPRIGHT", -6, -(HEADER_H + 1))
    line:SetHeight(1)
    line:SetColorTexture(0.30, 0.38, 0.55, 0.8)

    -- drag by the header too
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.point = { p, rp, x, y }
    end)

    local p = db.point
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER", UIParent, "CENTER", -350, 150) end
    frame:SetShown(db.shown ~= false)
end

---------------------------------------------------------------------
-- events and commands
---------------------------------------------------------------------
local pending = false
local function QueueUpdate()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        local ok, err = pcall(Update)
        if not ok and db and db.debug then print(TITLE, "error:", err) end
    end)
end

---------------------------------------------------------------------
-- Configuration: choose which rows are shown (everything is on by default)
---------------------------------------------------------------------
local cfg
local CFG_ROWS = {
    { "mining", "Mining" }, { "herbalism", "Herbalism" }, { "skinning", "Skinning" },
    { "fishing", "Fishing" }, { "cooking", "Cooking" }, { "firstaid", "First Aid" },
    { "quests", "Quests" }, { "recipes", "Recipes" },
}

local function IconForKey(key)
    if key == "quests" then return QUEST_ICON end
    if key == "recipes" then return RECIPE_ICON end
    for _, def in pairs(ZA_Professions) do if def.key == key then return def.icon end end
end

local function RefreshConfig()
    if not cfg then return end
    for _, r in ipairs(cfg.checks) do r.check:SetChecked(not (db.hidden and db.hidden[r.key])) end
    cfg.lock:SetChecked(db.locked and true or false)
end

local function CreateConfigWindow()
    cfg = CreateFrame("Frame", "ZoneAdvisorConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(250, 64 + #CFG_ROWS * 28 + 78)
    cfg:SetPoint("CENTER")
    cfg:SetFrameStrata("DIALOG")
    cfg:SetMovable(true)
    cfg:EnableMouse(true)
    cfg:RegisterForDrag("LeftButton")
    cfg:SetScript("OnDragStart", cfg.StartMoving)
    cfg:SetScript("OnDragStop", cfg.StopMovingOrSizing)
    cfg:SetClampedToScreen(true)
    if cfg.SetBackdrop then
        cfg:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
        cfg:SetBackdropColor(0.05, 0.06, 0.09, 0.97)
        cfg:SetBackdropBorderColor(0.30, 0.38, 0.55, 1)
    end
    cfg:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "ZoneAdvisorConfig") end

    local logo = cfg:CreateTexture(nil, "ARTWORK")
    logo:SetSize(24, 24)
    logo:SetPoint("TOPLEFT", 12, -10)
    logo:SetTexture(ADDON_ICON)
    local title = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText("ZoneAdvisor")
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    local line = cfg:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 10, -42)
    line:SetPoint("TOPRIGHT", -10, -42)
    line:SetHeight(1)
    line:SetColorTexture(0.30, 0.38, 0.55, 0.8)
    local hint = cfg:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 14, -48)
    hint:SetText(T("Show these rows:"))

    cfg.checks = {}
    for i, r in ipairs(CFG_ROWS) do
        local key, label = r[1], r[2]
        local y = -64 - (i - 1) * 28
        local cb = CreateFrame("CheckButton", nil, cfg, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", 12, y)
        local ic = cfg:CreateTexture(nil, "ARTWORK")
        ic:SetSize(18, 18)
        ic:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        ic:SetTexture(IconForKey(key))
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local fs = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("LEFT", ic, "RIGHT", 8, 0)
        fs:SetText(T(label))
        cb:SetScript("OnClick", function(self)
            db.hidden = db.hidden or {}
            db.hidden[key] = (not self:GetChecked()) or nil
            QueueUpdate()
        end)
        cfg.checks[#cfg.checks + 1] = { key = key, check = cb }
    end

    local lock = CreateFrame("CheckButton", nil, cfg, "UICheckButtonTemplate")
    lock:SetSize(24, 24)
    lock:SetPoint("BOTTOMLEFT", 12, 40)
    local lockText = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lockText:SetPoint("LEFT", lock, "RIGHT", 4, 0)
    lockText:SetText(T("Lock panel position"))
    lock:SetScript("OnClick", function(self) db.locked = self:GetChecked() and true or false end)
    cfg.lock = lock

    local reset = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
    reset:SetSize(110, 22)
    reset:SetPoint("BOTTOMLEFT", 14, 12)
    reset:SetText(T("Reset position"))
    reset:SetScript("OnClick", function()
        db.point = nil
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "CENTER", -350, 150)
    end)

    cfg:SetScript("OnShow", RefreshConfig)
end

local function ToggleConfig()
    if not cfg then CreateConfigWindow() end
    if cfg:IsShown() then cfg:Hide() else cfg:Show() end
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        ZoneAdvisorDB = ZoneAdvisorDB or {}
        db = ZoneAdvisorDB
        CreateFrameUI()
        if AddonHub then
            AddonHub.Register({
                id = "ZoneAdvisor", name = "ZoneAdvisor",
                icon = "Interface\\AddOns\\ZoneAdvisor\\icon",
                isEnabled = function() return frame:IsShown() end,
                setEnabled = function(on) db.shown = on; frame:SetShown(on) end,
                config = function() ToggleConfig() end,
            })
        end
        C_Timer.NewTicker(5, QueueUpdate)
        QueueUpdate()
    elseif db then
        QueueUpdate()
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED",
                     "ZONE_CHANGED_INDOORS", "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP", "TRADE_SKILL_LIST_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end

SLASH_ZONEADVISOR1 = "/za"
SLASH_ZONEADVISOR2 = "/zoneadvisor"
SlashCmdList["ZONEADVISOR"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if not db then return end
    if msg == "lock" or msg == "unlock" then
        db.locked = (msg == "lock")
        print(TITLE, db.locked and T("locked") or T("unlocked (drag to move)"))
    elseif msg == "config" or msg == "options" then
        ToggleConfig()
    elseif msg == "reset" then
        db.point = nil
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "CENTER", -350, 150)
    elseif msg == "debug" then
        db.debug = not db.debug
        local z = CurrentZoneId()
        print(TITLE, "debug", db.debug and "on" or "off", "| map:", C_Map.GetBestMapForUnit("player"),
              "| zone:", z and ZoneName(z) or "not in table")
        for _, p in ipairs(GetAllProfessions()) do print("  recognised:", p.key, p.name, p.rank .. "/" .. p.maxRank) end
        DumpProfessions()
    else
        db.shown = not (frame:IsShown())
        frame:SetShown(db.shown)
    end
end
