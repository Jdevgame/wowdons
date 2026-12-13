-- SpaceSaver: helps keep your bags and quest log tidy.
--  * advises quests that are finished (hand them in to free the quest items)
--  * advises abandoning unfinished quests whose reward XP is tiny for your level
--  * a button that destroys / sells the cheapest vendor junk when the bags are full
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["SpaceSaver"] = "SpaceSaver",
    ["Bags: %d free of %d"] = "Сумки: свободно %d из %d",
    ["Nothing to tidy up"] = "Убирать нечего",
    ["Turn in: %s"] = "Сдать: %s",
    ["Abandon: %s"] = "Бросить: %s",
    ["%d quest item(s) in bags"] = "предметов для квеста в сумках: %d",
    ["reward %d XP = %.1f%% of a level"] = "награда %d опыта = %.1f%% уровня",
    ["grey quest, reward is tiny"] = "серый квест, награда мизерная",
    ["Abandon this quest?\n%s"] = "Бросить этот квест?\n%s",
    ["Drop junk"] = "Выбросить хлам",
    ["Sell junk"] = "Продать хлам",
    ["No junk to drop"] = "Хлама нет",
    ["Nothing to drop"] = "Выбросить нечего",
    ["What to get rid of (the first one goes first):"] = "Что выбросить (первый уйдёт первым):",
    ["used in a recipe, but cheap"] = "нужно для рецепта, но дёшево",
    ["cheap item"] = "дешёвая вещь",
    ["Make room: destroy the cheaper item"] = "Освободить место: уничтожить более дешёвое",
    ["to pick up %s"] = "чтобы забрать %s",
    ["Loot %s is worth more than %s in your bags"] = "Добыча %s дороже, чем %s в сумках",
    ["PICKING UP"] = "ПОДБИРАЕМ",
    ["THROW OUT"] = "ВЫКИНУТЬ",
    ["FIRST TO GO"] = "ПЕРВЫЙ НА ВЫБРОС",
    ["needed for a quest"] = "нужен для квеста",
    ["Never offer"] = "Не предлагать",
    ["Will never offer: %s"] = "Больше не предлагаю: %s",
    ["Protect profession tools automatically"] = "Автоматически беречь инструменты профессий",
    ["Never offer these items:"] = "Эти вещи никогда не предлагать:",
    ["Drag an item from your bags onto the square to add it. Or press \"Never offer\" on a suggestion."] = "Перетащите вещь из сумки на квадрат, чтобы добавить. Или нажмите «Не предлагать» в подсказке.",
    ["...and %d more"] = "...и ещё %d",
    ["The list is empty"] = "Список пуст",
    ["Destroy"] = "Удалить",
    ["Unneeded quest items (%d)"] = "Ненужные квестовые предметы (%d)",
    ["showing %d"] = "показано %d",
    ["QUEST NOT IN YOUR LOG"] = "КВЕСТА НЕТ В ЖУРНАЛЕ",
    ["grey junk"] = "серый хлам",
    ["quest not in your log"] = "квеста нет в журнале",
    ["common item, nothing needs it"] = "обычная вещь, никому не нужна",
    ["no price"] = "без цены",
    ["Destroy %s?\n%s"] = "Уничтожить %s?\n%s",
    ["Cheapest junk (the first one goes first):"] = "Самый дешёвый хлам (первый уйдёт первым):",
    ["Never touches items used in recipes or quests."] = "Не трогает предметы для рецептов и предметы активных квестов.",
    ["Dropped: %s"] = "Выброшено: %s",
    ["Sold: %s"] = "Продано: %s",
    ["Your bags are full!"] = "Сумки полны!",
    ["Drag to move"] = "Перетащите, чтобы двигать",
    ["SpaceSaver settings"] = "Настройки SpaceSaver",
    ["Suggest quests to turn in / abandon"] = "Советовать сдать/бросить квесты",
    ["Lock position"] = "Закрепить окно",
    ["Warn when bags are full"] = "Предупреждать о полных сумках",
    ["Reset position"] = "Сбросить позицию",
    ["loaded. /ss toggles the window, /ss config opens settings."] = "загружен. /ss — показать/скрыть окно, /ss config — настройки.",
    ["Free-slot threshold is now %d"] = "Порог свободных слотов: %d",
    ["Abandon threshold is now %.1f%% of a level"] = "Порог для отказа от квеста: %.1f%% уровня",
    ["/ss slots N - highlight the button when N or fewer slots are free; /ss xp P - abandon advice below P% of a level"] =
        "/ss slots N — подсвечивать кнопку при N и меньше свободных слотах; /ss xp P — советовать бросить квест, если награда меньше P%% уровня",
} })

local TITLE = "|cff5ec8ffSpaceSaver|r"
local DEFAULTS = { shown = true, locked = false, quests = true, warn = true, slots = 2, xpPct = 1.0, autoTools = true }
local db

local function Ctr() return C_Container end
-- GetItemInfo / GetItemInfoInstant moved into C_Item on newer clients
local function GetItemInfo(...)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    return f(...)
end
-- GetItemInfoInstant lives in C_Item on newer clients
local function InstantInfo(id)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not f then return nil end
    return f(id)
end
local function ItemClass(id) return select(6, InstantInfo(id)) end
local function NumSlots(bag) return (Ctr() and Ctr().GetContainerNumSlots or GetContainerNumSlots)(bag) or 0 end
local function NumFree(bag)
    local f = Ctr() and Ctr().GetContainerNumFreeSlots or GetContainerNumFreeSlots
    local n, bagType = f(bag)
    if bagType and bagType ~= 0 then return 0 end -- quiver / ammo / herb / mining bags can't take ordinary loot
    return n or 0
end
local function IsGeneral(bag)
    local f = Ctr() and Ctr().GetContainerNumFreeSlots or GetContainerNumFreeSlots
    local _, bagType = f(bag)
    return not bagType or bagType == 0
end
local function ItemAt(bag, slot)
    if Ctr() and Ctr().GetContainerItemInfo then
        local i = Ctr().GetContainerItemInfo(bag, slot)
        if not i then return nil end
        return i.itemID, i.stackCount or 1, i.hyperlink, i.iconFileID, i.quality, i.hasNoValue
    end
    local icon, count, _, quality, _, _, link, _, noValue, id = GetContainerItemInfo(bag, slot)
    if not link then return nil end
    return id, count or 1, link, icon, quality, noValue
end
local function Pickup(bag, slot) (Ctr() and Ctr().PickupContainerItem or PickupContainerItem)(bag, slot) end
local function UseItem(bag, slot) (Ctr() and Ctr().UseContainerItem or UseContainerItem)(bag, slot) end

local function BagCounts()
    local free, total = 0, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        if IsGeneral(bag) then
            total = total + NumSlots(bag)
            free = free + NumFree(bag)
        end
    end
    return free, total
end

---------------------------------------------------------------------
-- Junk detection: grey items with a vendor price that no recipe / quest needs
---------------------------------------------------------------------
local function UsedByRecipe(id)
    if IUI_StaticRecipes and IUI_StaticRecipes[id] then return true end
    local l = IUI_DB and IUI_DB.recipes and IUI_DB.recipes[id]
    if l and next(l) then return true end
    return false
end
local function UsedByQuest(id)
    local ok, bind = pcall(function() return select(14, GetItemInfo(id)) end)
    if ok and bind == 4 then return true end
    local ok2, class = pcall(ItemClass, id)
    if ok2 and class == 12 then return true end
    return false
end

-- titles of quests currently in the log
local function ActiveTitles()
    local t = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.title then t[info.title] = true end
        end
    end
    return t
end
-- true when the item is a quest item whose quests are all missing from the log (and known in the database)
local function OrphanQuestItem(id, active)
    local q = IUI_StaticQuests and IUI_StaticQuests[id]
    if not q then return false end
    for _, entry in ipairs(q) do
        local name = entry:gsub("%s*%(%d+%)$", "")
        if active[name] then return false end
    end
    return true
end
-- profession tools and similar: cheap but needed, never suggested
local KEEP = { [7005] = true, [2901] = true, [5956] = true, [6219] = true, [6256] = true, [5060] = true,
    [6365] = true, [6366] = true, [6367] = true, [12709] = true, [19022] = true, [19970] = true, [20815] = true,
    [20824] = true, [6948] = true, [5175] = true, [5176] = true, [5177] = true, [5178] = true }
-- an ordinary item (potion, leather...) that one of your ACTIVE quests asks for
local function NeededByActiveQuest(id, active)
    local q = IUI_StaticQuests and IUI_StaticQuests[id]
    if not q then return false end
    for _, entry in ipairs(q) do
        local name = entry:gsub("%s*%(%d+%)$", "")
        if active[name] then return true end
    end
    return false
end
local TOOL_PATTERNS = { "Fishing Pole", "Runed .* Rod", "Skinning Knife", "Mining Pick", "Blacksmith Hammer",
    "Arclight Spanner", "Thieves' Tools", "Hearthstone", "Philosopher's Stone", "Gyromatic", "Spanner", "Fishing Lure" }
local function IsProtected(id)
    if KEEP[id] or (db.ignore and db.ignore[id]) then return true end
    if db.autoTools then
        local name = GetItemInfo(id)
        if name then
            for _, pat in ipairs(TOOL_PATTERNS) do
                if name:find(pat) then return true end
            end
        end
        local class, sub = select(6, InstantInfo(id)), select(7, InstantInfo(id))
        if class == 2 and sub == 20 then return true end -- fishing poles
    end
    return false
end
local TIER2_CLASSES = { [2] = true, [4] = true, [5] = true, [7] = true, [15] = true, [16] = true }

-- Candidates to get rid of, best first: { bag, slot, link, icon, count, value, tier, reason }
--  tier 0: grey junk with a vendor price (cheapest first)
--  tier 1: quest items whose quest is not in your log (cannot be sold, only destroyed)
--  tier 2: cheapest white gear / goods that no recipe or quest needs
local function JunkList()
    local list = {}
    local active = ActiveTitles()
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, NumSlots(bag) do
            local id, count, link, icon, quality, noValue = ItemAt(bag, slot)
            if id and not IsProtected(id) then
                local price = select(11, GetItemInfo(link or id)) or 0
                local value = price * count
                local entry = { bag = bag, slot = slot, link = link, icon = icon, count = count, value = value, id = id }
                local isQuest = UsedByQuest(id)
                local recipe = UsedByRecipe(id)
                if isQuest then
                    if OrphanQuestItem(id, active) then
                        entry.tier, entry.reason = 1, T("quest not in your log")
                        list[#list + 1] = entry
                    end
                elseif NeededByActiveQuest(id, active) then
                    -- an active quest asks for it: not a candidate
                elseif price > 0 then
                    if quality == 0 and not noValue and not recipe then
                        entry.tier, entry.reason = 0, T("grey junk")
                    elseif quality == 1 and not recipe and TIER2_CLASSES[ItemClass(id) or -1] then
                        entry.tier, entry.reason = 2, T("common item, nothing needs it")
                    elseif quality and quality <= 2 then
                        entry.tier = 3
                        entry.reason = recipe and T("used in a recipe, but cheap") or T("cheap item")
                    end
                    if entry.tier then list[#list + 1] = entry end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.value ~= b.value then return a.value < b.value end
        if a.bag ~= b.bag then return a.bag > b.bag end
        return a.slot > b.slot
    end)
    return list
end

local function FitsInBags(id, qty, maxStack)
    if (maxStack or 1) <= 1 then return false end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        if IsGeneral(bag) then
            for slot = 1, NumSlots(bag) do
                local iid, count = ItemAt(bag, slot)
                if iid == id and (count + qty) <= maxStack then return true end
            end
        end
    end
    return false
end

-- When the loot window is open, the bags are full and something in the bags is worth less than
-- the best loot item: returns { loot = {link, value}, item = candidate }
local function LootSuggestion(list)
    if not (LootFrame and LootFrame:IsShown() and GetNumLootItems and GetLootSlotInfo) then return nil end
    if BagCounts() > 0 then return nil end
    local best
    for i = 1, (GetNumLootItems() or 0) do
        local link = GetLootSlotLink and GetLootSlotLink(i)
        if link then
            local licon, _, qty, _, _, locked = GetLootSlotInfo(i)
            qty = qty or 1
            local id = tonumber(link:match("item:(%d+)"))
            local price, maxStack = select(11, GetItemInfo(link)), select(8, GetItemInfo(link))
            if id and not locked and not FitsInBags(id, qty, maxStack) then
                local value = (price or 0) * qty
                if UsedByQuest(id) or NeededByActiveQuest(id, ActiveTitles()) then value = 1e9 end
                if not best or value > best.value then best = { link = link, value = value, qty = qty, icon = licon } end
            end
        end
    end
    if not best then return nil end
    local cheapest
    for _, c in ipairs(list) do
        if not cheapest or c.value < cheapest.value then cheapest = c end
    end
    if cheapest and cheapest.value < best.value then return { loot = best, item = cheapest } end
    return nil
end

local function Money(v)
    v = math.floor(v or 0)
    local ru = AddonLang.Get() == "ru"
    local g, sv, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
    local out = {}
    if g > 0 then out[#out + 1] = "|cffffd700" .. g .. (ru and "з" or "g") .. "|r" end
    if sv > 0 or g > 0 and c > 0 then out[#out + 1] = "|cffd0d0d0" .. sv .. (ru and "с" or "s") .. "|r" end
    if c > 0 or #out == 0 then out[#out + 1] = "|cffe08a4a" .. c .. (ru and "м" or "c") .. "|r" end
    return table.concat(out, " ")
end

---------------------------------------------------------------------
-- Quest advice
---------------------------------------------------------------------
local function QuestItemCount(questID)
    local n = 0
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, questID)
    if ok and objs then
        for _, o in ipairs(objs) do
            if o.type == "item" then n = n + (o.numFulfilled or 0) end
        end
    end
    return n
end
local function RewardXP(questID)
    local f = (C_QuestLog and C_QuestLog.GetQuestLogRewardXP) or GetQuestLogRewardXP
    if not f then return nil end
    local prev = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    if C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, questID) end
    local ok, v = pcall(f, questID)
    if prev and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, prev) end
    if ok and type(v) == "number" and v > 0 then return v end
    return nil
end
local function Maxed()
    local maxLvl = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
    return UnitLevel("player") >= maxLvl
end

local function QuestAdvice()
    local out = {}
    if not (db.quests and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
    local maxed = Maxed()
    local xpMax = UnitXPMax("player") or 0
    local plvl = UnitLevel("player")
    for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID and info.title then
            local items = QuestItemCount(info.questID)
            local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID)
            if done then
                if items > 0 then
                    out[#out + 1] = { kind = "turnin", id = info.questID, title = info.title, note = T("%d quest item(s) in bags"):format(items), prio = 1 }
                end
            elseif items > 0 and not maxed and xpMax > 0 then
                local xp = RewardXP(info.questID)
                if xp then
                    local pct = xp / xpMax * 100
                    if pct < db.xpPct then
                        out[#out + 1] = { kind = "abandon", id = info.questID, title = info.title,
                            note = T("reward %d XP = %.1f%% of a level"):format(xp, pct), prio = 2 }
                    end
                elseif info.level and info.level > 0 and info.level <= plvl - 9 then
                    out[#out + 1] = { kind = "abandon", id = info.questID, title = info.title, note = T("grey quest, reward is tiny"), prio = 2 }
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.prio ~= b.prio then return a.prio < b.prio end return a.title < b.title end)
    return out
end

local function DoAbandon(questID)
    if C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(questID) end
    if C_QuestLog.SetAbandonQuest then C_QuestLog.SetAbandonQuest() end
    if C_QuestLog.AbandonQuest then C_QuestLog.AbandonQuest() end
end

StaticPopupDialogs["SPACESAVER_ABANDON"] = {
    text = "%s",
    button1 = YES, button2 = NO,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) if data then DoAbandon(data) end end,
}

---------------------------------------------------------------------
-- UI
---------------------------------------------------------------------
local frame, dropBtn, rows, header, empty, swapBtn, swapSug, lootRow, bagRow, dropRow, qHeader, qRows
local MAX_Q = 5
local ROW_H, MAX_ROWS = 34, 6
local dirty, flashUntil = true, 0
local lastErr

local function FontPath()
    if AddonLang.Get() == "ru" then return "Fonts\\ARIALN.TTF" end
    return nil
end
local function SetFS(fs, size)
    local p = FontPath() or select(1, GameFontNormal:GetFont())
    fs:SetFont(p, size, "")
end

local function PlaceFrame()
    frame:ClearAllPoints()
    local p = db.point
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0) end
end

local function BuildFrame()
    frame = CreateFrame("Frame", "SpaceSaverFrame", UIParent, "BackdropTemplate")
    frame:SetSize(280, 90)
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

    header = frame:CreateFontString(nil, "OVERLAY")
    header:SetPoint("TOPLEFT", 8, -7)
    SetFS(header, 12)

    empty = frame:CreateFontString(nil, "OVERLAY")
    empty:SetPoint("TOPLEFT", 8, -28)
    empty:SetTextColor(0.6, 0.65, 0.7)
    SetFS(empty, 11)

    rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Frame", nil, frame)
        r:SetSize(264, ROW_H)
        r:SetPoint("TOPLEFT", 8, -24 - (i - 1) * ROW_H)
        r.title = r:CreateFontString(nil, "OVERLAY"); r.title:SetPoint("TOPLEFT", 0, 0); r.title:SetWidth(232); r.title:SetJustifyH("LEFT"); r.title:SetWordWrap(false)
        r.note = r:CreateFontString(nil, "OVERLAY"); r.note:SetPoint("TOPLEFT", 0, -14); r.note:SetWidth(232); r.note:SetJustifyH("LEFT"); r.note:SetWordWrap(false)
        r.note:SetTextColor(0.6, 0.65, 0.7)
        SetFS(r.title, 12); SetFS(r.note, 10)
        r.btn = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.btn:SetSize(24, 22); r.btn:SetPoint("TOPRIGHT", 0, -2); r.btn:SetText("X")
        r.btn:SetScript("OnClick", function()
            local a = r.advice
            if a and a.kind == "abandon" then
                StaticPopup_Show("SPACESAVER_ABANDON", T("Abandon this quest?\n%s"):format(a.title), nil, a.id)
            end
        end)
        r:Hide()
        rows[i] = r
    end

    dropBtn = CreateFrame("Button", "SpaceSaverDropButton", frame, "UIPanelButtonTemplate")
    dropBtn:SetSize(264, 28)
    dropBtn:SetNormalFontObject(GameFontNormal)
    dropBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(T("What to get rid of (the first one goes first):"), 1, 0.82, 0)
        local list = JunkList()
        if #list == 0 then GameTooltip:AddLine(T("No junk to drop"), 0.7, 0.7, 0.7) end
        for i = 1, math.min(#list, 6) do
            local j = list[i]
            GameTooltip:AddLine(((j.count > 1) and (j.count .. "x ") or "") .. (j.link or "?") .. "  " .. (j.value > 0 and Money(j.value) or T("no price")) .. "  |cff9aa5b1(" .. j.reason .. ")|r", 1, 1, 1)
        end
        GameTooltip:AddLine(T("Never touches items used in recipes or quests."), 0.5, 0.8, 0.5, true)
        GameTooltip:Show()
    end)
    dropBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local function Remove(j)
        if CursorHasItem and CursorHasItem() then ClearCursor() end
        if MerchantFrame and MerchantFrame:IsShown() and j.value > 0 then
            UseItem(j.bag, j.slot)
            print(TITLE .. " " .. T("Sold: %s"):format((j.link or "?") .. " " .. Money(j.value)))
        else
            Pickup(j.bag, j.slot)
            if CursorHasItem and CursorHasItem() then
                DeleteCursorItem()
                print(TITLE .. " " .. T("Dropped: %s"):format((j.link or "?") .. (j.value > 0 and (" " .. Money(j.value)) or "")))
            end
        end
        dirty = true
    end
    StaticPopupDialogs["SPACESAVER_DROP"] = {
        text = "%s", button1 = YES, button2 = NO,
        timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(_, data) if data then Remove(data) end end,
    }
    dropBtn:SetScript("OnClick", function()
        local ok, list = pcall(JunkList)
        local j = ok and list[1]
        if not j then dirty = true; return end
        if j.tier == 0 then
            Remove(j)
        else
            StaticPopup_Show("SPACESAVER_DROP", T("Destroy %s?\n%s"):format(j.link or "?", j.reason), nil, j)
        end
    end)

    local function MakeItemRow()
        local r = CreateFrame("Frame", nil, frame)
        r:SetSize(264, 36)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(); r.bg:SetColorTexture(1, 1, 1, 0.07)
        r.bar = r:CreateTexture(nil, "BORDER"); r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT"); r.bar:SetWidth(3)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(28, 28); r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.tag = r:CreateFontString(nil, "OVERLAY"); r.tag:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
        r.name = r:CreateFontString(nil, "OVERLAY"); r.name:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
        r.name:SetWidth(120); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.price = r:CreateFontString(nil, "OVERLAY"); r.price:SetPoint("BOTTOMRIGHT", -6, 4); r.price:SetJustifyH("RIGHT")
        SetFS(r.tag, 9); SetFS(r.name, 12); SetFS(r.price, 11)
        r.ignore = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.ignore:SetSize(70, 14); r.ignore:SetPoint("TOPRIGHT", -4, -3)
        r.ignore:SetText(T("Never offer"))
        local ifs = r.ignore:GetFontString(); if ifs then SetFS(ifs, 9) end
        r.ignore:SetScript("OnClick", function()
            local it = r.item
            if it and it.id then
                db.ignore[it.id] = true
                print(TITLE .. " " .. T("Will never offer: %s"):format(it.link or "?"))
                dirty = true
            end
        end)
        r.ignore:Hide()
        r.del = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.del:SetSize(70, 14); r.del:SetPoint("BOTTOMRIGHT", -4, 3)
        r.del:SetText(T("Destroy"))
        local dfs = r.del:GetFontString(); if dfs then SetFS(dfs, 9) end
        r.del:SetScript("OnClick", function()
            local it = r.item
            if it then
                StaticPopup_Show("SPACESAVER_DROP", T("Destroy %s?\n%s"):format(it.link or "?", it.reason or ""), nil, it)
            end
        end)
        r.del:Hide()
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            if not self.link then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local it = self.item
            local ok = false
            if it and it.bag and it.slot then ok = pcall(GameTooltip.SetBagItem, GameTooltip, it.bag, it.slot) end
            if not ok then GameTooltip:SetHyperlink(self.link) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:Hide()
        return r
    end
    lootRow, bagRow, dropRow = MakeItemRow(), MakeItemRow(), MakeItemRow()
    qHeader = frame:CreateFontString(nil, "OVERLAY")
    SetFS(qHeader, 11)
    qHeader:SetTextColor(1, 0.82, 0)
    qRows = {}
    for i = 1, MAX_Q do qRows[i] = MakeItemRow() end
    swapBtn = CreateFrame("Button", "SpaceSaverSwapButton", frame, "UIPanelButtonTemplate")
    swapBtn:SetSize(264, 26)
    swapBtn:SetText(T("Make room: destroy the cheaper item"))
    swapBtn:SetScript("OnClick", function()
        local sg = swapSug
        if not sg then return end
        StaticPopup_Show("SPACESAVER_DROP", T("Destroy %s?\n%s"):format(sg.item.link or "?", T("to pick up %s"):format(sg.loot.link)), nil, sg.item)
    end)
    swapBtn:Hide()

    PlaceFrame()
    frame:SetShown(db.shown)
end

local function Refresh()
    if not frame then return end
    dirty = false
    lastErr = nil
    local free, total = BagCounts()
    header:SetText(T("Bags: %d free of %d"):format(free, total))
    local full = free <= db.slots
    if free == 0 then header:SetTextColor(1, 0.3, 0.3) elseif full then header:SetTextColor(1, 0.8, 0.2) else header:SetTextColor(0.5, 0.9, 0.5) end

    local okA, advice = pcall(QuestAdvice)
    if not okA then lastErr = tostring(advice); advice = {} end
    local shown = math.min(#advice, MAX_ROWS)
    for i = 1, MAX_ROWS do
        local r, a = rows[i], advice[i]
        if i <= shown then
            r.advice = a
            if a.kind == "turnin" then
                r.title:SetText("|cff66ff66" .. T("Turn in: %s"):format(a.title) .. "|r")
                r.btn:Hide()
            else
                r.title:SetText("|cffffa040" .. T("Abandon: %s"):format(a.title) .. "|r")
                r.btn:Show()
            end
            r.note:SetText(a.note)
            r:Show()
        else
            r:Hide()
        end
    end
    empty:SetShown(shown == 0)
    empty:SetText(lastErr and ("|cffff5555" .. lastErr:sub(1, 120) .. "|r") or T("Nothing to tidy up"))

    local y = -24 - math.max(shown, 1) * ROW_H + (shown == 0 and 8 or 0)

    local okJ, list = pcall(JunkList)
    if not okJ then lastErr = tostring(list); list = {} end
    local okS, sug = pcall(LootSuggestion, list)
    if not okS then lastErr = tostring(sug); sug = nil end
    swapSug = sug

    local function Fill(row, tag, tagColor, icon, link, count, value, noPriceText, item)
        row.item = item
        row.link = link
        row.del:Hide()
        row.ignore:SetShown(item ~= nil)
        row.bar:SetColorTexture(tagColor[1], tagColor[2], tagColor[3], 1)
        row.tag:SetText(tag); row.tag:SetTextColor(tagColor[1], tagColor[2], tagColor[3])
        row.icon:SetTexture(icon or 134400)
        row.name:SetText(((count and count > 1) and (count .. "x ") or "") .. (link or "?"))
        if value and value > 0 and value < 1e9 then
            row.price:SetText(Money(value)); row.price:SetTextColor(1, 1, 1)
        else
            row.price:SetText(noPriceText or T("no price")); row.price:SetTextColor(0.6, 0.65, 0.7)
        end
        row:Show()
    end
    local GREEN, ORANGE, GREY = { 0.4, 1, 0.5 }, { 1, 0.65, 0.25 }, { 0.7, 0.75, 0.8 }

    local cursor = y - 4
    if sug then
        Fill(lootRow, T("PICKING UP"), GREEN, sug.loot.icon, sug.loot.link, sug.loot.qty, sug.loot.value, T("needed for a quest"))
        lootRow:ClearAllPoints(); lootRow:SetPoint("TOPLEFT", 8, cursor); cursor = cursor - 38
        local it = sug.item
        Fill(bagRow, T("THROW OUT"), ORANGE, it.icon, it.link, it.count, it.value, nil, it)
        bagRow:ClearAllPoints(); bagRow:SetPoint("TOPLEFT", 8, cursor); cursor = cursor - 38
        swapBtn:ClearAllPoints(); swapBtn:SetPoint("TOPLEFT", 8, cursor); swapBtn:Show()
        local sfs = swapBtn:GetFontString(); if sfs then SetFS(sfs, 11) end
        cursor = cursor - 32
    else
        lootRow:Hide(); bagRow:Hide(); swapBtn:Hide()
    end

    local selling = MerchantFrame and MerchantFrame:IsShown()
    if #list > 0 then
        local j = list[1]
        Fill(dropRow, T("FIRST TO GO") .. " - " .. j.reason, GREY, j.icon, j.link, j.count, j.value, nil, j)
        dropRow:ClearAllPoints(); dropRow:SetPoint("TOPLEFT", 8, cursor); cursor = cursor - 38
        dropBtn:SetText(((selling and j.value > 0) and T("Sell junk") or T("Drop junk")) ..
            ((j.count > 1) and (": " .. j.count .. "x") or "") ..
            (j.value > 0 and (" - " .. Money(j.value)) or (" - " .. T("no price"))))
        dropBtn:Enable()
    else
        dropRow:Hide()
        dropBtn:SetText(T("Nothing to drop"))
        dropBtn:Disable()
    end
    dropBtn:ClearAllPoints(); dropBtn:SetPoint("TOPLEFT", 8, cursor)
    local fs = dropBtn:GetFontString()
    if fs then SetFS(fs, 11) end
    cursor = cursor - 32

    -- quest items whose quest is not in the log
    local orphans = {}
    for _, c in ipairs(list) do if c.tier == 1 then orphans[#orphans + 1] = c end end
    if #orphans > 0 then
        qHeader:ClearAllPoints(); qHeader:SetPoint("TOPLEFT", 10, cursor - 4)
        qHeader:SetText(T("Unneeded quest items (%d)"):format(#orphans)); qHeader:Show()
        cursor = cursor - 22
    else
        qHeader:Hide()
    end
    for i = 1, MAX_Q do
        local r, o = qRows[i], orphans[i]
        if o then
            Fill(r, T("QUEST NOT IN YOUR LOG"), { 0.9, 0.8, 0.3 }, o.icon, o.link, o.count, 0, " ", o)
            r.ignore:Hide() -- keep the corner clean; the ignore list is in the settings
            r.del:Show()
            r:ClearAllPoints(); r:SetPoint("TOPLEFT", 8, cursor); r:Show()
            cursor = cursor - 38
        else
            r:Hide()
        end
    end
    if #orphans > MAX_Q then
        -- the rest are reachable after these are destroyed
        qHeader:SetText(T("Unneeded quest items (%d)"):format(#orphans) .. " - " .. T("showing %d"):format(MAX_Q))
    end
    frame:SetHeight(-cursor + 10)
    if lastErr then empty:SetText("|cffff5555" .. lastErr:sub(1, 160) .. "|r"); empty:SetWidth(264); empty:SetWordWrap(true); empty:Show() end
end

---------------------------------------------------------------------
-- Settings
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
end
local IGN_ROWS = 8
local ignRows, ignMore
local function ItemName(id)
    return (GetItemInfo(id)) or ("item:" .. id)
end
local function ItemIcon(id)
    local ic = select(5, InstantInfo(id))
    return ic or 134400
end
local function RefreshIgnoreList()
    if not cfg or not ignRows then return end
    local ids = {}
    for id in pairs(db.ignore) do ids[#ids + 1] = id end
    table.sort(ids)
    for i = 1, IGN_ROWS do
        local r, id = ignRows[i], ids[i]
        if id then
            r.id = id
            r.icon:SetTexture(ItemIcon(id))
            r.name:SetText(ItemName(id))
            r:Show()
        else
            r:Hide()
        end
    end
    if #ids > IGN_ROWS then ignMore:SetText(T("...and %d more"):format(#ids - IGN_ROWS)) else ignMore:SetText(#ids == 0 and T("The list is empty") or "") end
end
local function ToggleConfig()
    if cfg then cfg:SetShown(not cfg:IsShown()); if cfg:IsShown() then RefreshIgnoreList() end; return end
    cfg = CreateFrame("Frame", "SpaceSaverConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(320, 450)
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
    title:SetText(T("SpaceSaver settings"))
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    MakeCheck(cfg, -40, "Suggest quests to turn in / abandon", "quests", function() dirty = true end)
    MakeCheck(cfg, -68, "Warn when bags are full", "warn")
    MakeCheck(cfg, -96, "Lock position", "locked")
    MakeCheck(cfg, -124, "Protect profession tools automatically", "autoTools", function() dirty = true end)

    local h = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetPoint("TOPLEFT", 16, -160)
    h:SetText(T("Never offer these items:"))

    local slot = CreateFrame("Button", nil, cfg, "BackdropTemplate")
    slot:SetSize(36, 36); slot:SetPoint("TOPLEFT", 16, -182)
    slot:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    slot:SetBackdropColor(0.1, 0.12, 0.18, 1); slot:SetBackdropBorderColor(0.4, 0.5, 0.7, 1)
    local plus = slot:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); plus:SetPoint("CENTER"); plus:SetText("+")
    local function Receive()
        local kind, id = GetCursorInfo()
        if kind == "item" and id then
            db.ignore[id] = true
            ClearCursor()
            RefreshIgnoreList(); dirty = true
        end
    end
    slot:SetScript("OnClick", Receive)
    slot:SetScript("OnReceiveDrag", Receive)
    local hint = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("LEFT", slot, "RIGHT", 8, 0); hint:SetWidth(250); hint:SetJustifyH("LEFT")
    hint:SetText(T("Drag an item from your bags onto the square to add it. Or press \"Never offer\" on a suggestion."))

    ignRows = {}
    for i = 1, IGN_ROWS do
        local r = CreateFrame("Frame", nil, cfg)
        r:SetSize(288, 26); r:SetPoint("TOPLEFT", 16, -228 - (i - 1) * 28)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT")
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.name:SetWidth(210); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.rm = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.rm:SetSize(24, 22); r.rm:SetPoint("RIGHT"); r.rm:SetText("X")
        r.rm:SetScript("OnClick", function() db.ignore[r.id] = nil; RefreshIgnoreList(); dirty = true end)
        r:Hide()
        ignRows[i] = r
    end
    ignMore = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ignMore:SetPoint("TOPLEFT", 16, -228 - IGN_ROWS * 28)
    ignMore:SetTextColor(0.6, 0.65, 0.7)

    local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
    b:SetSize(130, 24); b:SetPoint("BOTTOMLEFT", 16, 14); b:SetText(T("Reset position"))
    b:SetScript("OnClick", function() db.point = nil; PlaceFrame() end)
    RefreshIgnoreList()
end

---------------------------------------------------------------------
-- Init / events / slash
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    SpaceSaverDB = SpaceSaverDB or {}
    db = SpaceSaverDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    db.ignore = db.ignore or {}
    BuildFrame()
    if AddonHub then
        AddonHub.Register({
            id = "SpaceSaver", name = "SpaceSaver",
            icon = "Interface\\Icons\\INV_Misc_Bag_08",
            isEnabled = function() return frame:IsShown() end,
            setEnabled = function(on) db.shown = on; frame:SetShown(on); dirty = true end,
            config = ToggleConfig,
        })
    end
    C_Timer.NewTicker(0.5, function() if dirty and frame:IsShown() then Refresh() end end)
    print(TITLE .. " " .. T("loaded. /ss toggles the window, /ss config opens settings."))
end

local lastWarn = 0
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif event == "UI_ERROR_MESSAGE" then
        if db and db.warn and (a2 == ERR_INV_FULL or a1 == ERR_INV_FULL) and GetTime() - lastWarn > 3 then
            lastWarn = GetTime()
            if RaidNotice_AddMessage and RaidWarningFrame then
                RaidNotice_AddMessage(RaidWarningFrame, T("Your bags are full!"), ChatTypeInfo["RAID_WARNING"])
            end
            if frame and not frame:IsShown() then frame:Show() end
            dirty = true
        end
    else
        dirty = true
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "PLAYER_XP_UPDATE",
    "PLAYER_LEVEL_UP", "MERCHANT_SHOW", "LOOT_OPENED", "LOOT_CLOSED", "LOOT_SLOT_CLEARED", "MERCHANT_CLOSED", "UI_ERROR_MESSAGE", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

SLASH_SPACESAVER1 = "/ss"
SLASH_SPACESAVER2 = "/spacesaver"
SlashCmdList["SPACESAVER"] = function(msg)
    if not db then return end
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "config" then
        ToggleConfig()
    elseif cmd == "slots" and tonumber(arg) then
        db.slots = math.max(0, math.floor(tonumber(arg)))
        print(TITLE .. " " .. T("Free-slot threshold is now %d"):format(db.slots)); dirty = true
    elseif cmd == "xp" and tonumber(arg) then
        db.xpPct = math.max(0, tonumber(arg))
        print(TITLE .. " " .. T("Abandon threshold is now %.1f%% of a level"):format(db.xpPct)); dirty = true
    elseif cmd == "debug" then
        print(TITLE .. " last error: " .. tostring(lastErr))
    elseif cmd == "help" or cmd == "?" then
        print(TITLE .. " " .. T("/ss slots N - highlight the button when N or fewer slots are free; /ss xp P - abandon advice below P% of a level"))
    else
        db.shown = not frame:IsShown()
        frame:SetShown(db.shown); dirty = true
    end
end
