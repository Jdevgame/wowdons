local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Hold Ctrl: where it drops"] = "Ctrl: где выпадает",
    ["Can be worn by"] = "Могут носить",
    ["All classes"] = "Все классы",
    ["Skinning beasts"] = "Скиннинг зверей",
    ["approx. level %d-%d"] = "примерно ур. %d-%d",
    ["Dropped by"] = "Выпадает с",
    ["(object)"] = "(объект)",
    ["Used in recipes"] = "Используется в рецептах",
    ["hand in"] = "сдать",
    ["in log"] = "в журнале",
    ["not in log"] = "нет в журнале",
    ["Needed for quests"] = "Нужен для квестов",
    ["DO NOT SELL"] = "НЕ ПРОДАВАТЬ",
    ["an active quest needs it"] = "он нужен для активного квеста",
    ["Quest ready"] = "Квест готов",
    ["quest item, keep it (quest not in the database)"] = "квестовый предмет, оставь (квеста нет в базе)",
    ["hand it in, keep the item until then"] = "сдай его, предмет пока оставь",
    ["No active quest needs it - a vendor will not buy it, destroy it if you need the space (only useful if you take the quest later)"] = "Активного квеста на него нет - торговец не купит, можно уничтожить, если нужно место (пригодится, только если возьмёшь квест позже)",
    ["No active quest needs it - safe to sell (only useful if you take the quest later)"] = "Активного квеста на него нет - можно продать (пригодится, только если возьмёшь квест позже)",
    ["enabled"] = "включён",
    ["disabled"] = "выключен",
    ["Enabled (click to turn off)"] = "Включён (клик — выключить)",
    ["Disabled (click to turn on)"] = "Выключен (клик — включить)",
    ["Drag to move"] = "Перетащите, чтобы сдвинуть",
    ["loaded. /iui turns it on/off."] = "загружен. /iui — вкл/выкл.",
} })
local TITLE = "|cff33ccffItemUseInfo|r"

local function Enabled()
    return not IUI_DB or IUI_DB.enabled ~= false
end

---------------------------------------------------------------------
-- Which classes can use gear
-- classID 2 = weapon, 4 = armor (locale independent from GetItemInfoInstant)
---------------------------------------------------------------------
local function set(str)
    local t = {}
    for n in str:gmatch("%d+") do t[tonumber(n)] = true end
    return t
end

-- armor subclasses: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield,
--                   7 libram, 8 idol, 9 totem
-- weapon subclasses: 0 axe1h, 1 axe2h, 2 bow, 3 gun, 4 mace1h, 5 mace2h,
--   6 polearm, 7 sword1h, 8 sword2h, 10 staff, 13 fist, 15 dagger,
--   16 thrown, 18 crossbow, 19 wand
-- Table is for Classic-style rules. Edit if your version differs.
local PROF = {
    WARRIOR = { armor = set("1 2 3 4 6"), weapon = set("0 1 2 3 4 5 6 7 8 10 13 15 16 18") },
    PALADIN = { armor = set("1 2 3 4 6 7"), weapon = set("0 1 4 5 6 7 8") },
    HUNTER  = { armor = set("1 2 3"), weapon = set("0 1 2 3 6 7 8 10 13 15 16 18") },
    ROGUE   = { armor = set("1 2"), weapon = set("2 3 4 7 13 15 16 18") },
    PRIEST  = { armor = set("1"), weapon = set("4 10 15 19") },
    SHAMAN  = { armor = set("1 2 3 6 9"), weapon = set("0 1 4 5 10 13 15") },
    MAGE    = { armor = set("1"), weapon = set("7 10 15 19") },
    WARLOCK = { armor = set("1"), weapon = set("7 10 15 19") },
    DRUID   = { armor = set("1 2 8"), weapon = set("4 5 10 13 15") },
}
local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
                      "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function ClassName(token)
    local names = LOCALIZED_CLASS_NAMES_MALE or {}
    local name = names[token] or token
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    local icon = ""
    local atlas = "classicon-" .. token:lower()
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        icon = "|A:" .. atlas .. ":14:14|a "
    end
    if c then
        return icon .. ("|cff%02x%02x%02x%s|r"):format(math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), name)
    end
    return icon .. name
end

local function ClassesFor(classID, subID, equipLoc)
    if classID ~= 2 and classID ~= 4 then return nil end
    -- rings, necks, trinkets, cloaks, shirts, tabards, fishing poles: everyone
    if classID == 4 and (subID == 0 or equipLoc == "INVTYPE_CLOAK") then return "all" end
    if classID == 2 and (subID == 14 or subID == 20) then return "all" end
    local kind = (classID == 4) and "armor" or "weapon"
    local out = {}
    for _, token in ipairs(CLASS_ORDER) do
        if PROF[token][kind][subID] then out[#out + 1] = ClassName(token) end
    end
    return out
end

---------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------
local scanPending = false
local function ScanRetail()
    local T = C_TradeSkillUI
    local ids = T.GetAllRecipeIDs()
    if not ids or #ids == 0 then return end
    local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    local prof = (info and info.professionName) or "?"
    IUI_DB.recipes = IUI_DB.recipes or {}
    for _, rid in ipairs(ids) do
        local schem = T.GetRecipeSchematic(rid, false)
        local rinfo = T.GetRecipeInfo(rid)
        local rname = rinfo and rinfo.name
        if schem and rname and schem.reagentSlotSchematics then
            for _, slot in ipairs(schem.reagentSlotSchematics) do
                for _, rg in ipairs(slot.reagents or {}) do
                    local id = rg.itemID
                    if id then
                        local t = IUI_DB.recipes[id] or {}
                        IUI_DB.recipes[id] = t
                        t[rname] = prof
                    end
                end
            end
        end
    end
end

local function ScanTradeSkills()
    if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeSchematic then
        if scanPending then return end
        scanPending = true
        C_Timer.After(0.7, function()
            scanPending = false
            local ok, err = pcall(ScanRetail)
            if not ok and IUI_DB and IUI_DB.debug then print(TITLE .. " |cffff5555скан профессии:|r " .. tostring(err)) end
        end)
        return
    end
    if not (GetNumTradeSkills and GetTradeSkillReagentItemLink and GetTradeSkillNumReagents) then return end
    IUI_DB.recipes = IUI_DB.recipes or {}
    local prof = GetTradeSkillLine and GetTradeSkillLine() or nil
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            for r = 1, GetTradeSkillNumReagents(i) do
                local link = GetTradeSkillReagentItemLink(i, r)
                local id = link and tonumber(link:match("item:(%d+)"))
                if id then
                    local t = IUI_DB.recipes[id] or {}
                    IUI_DB.recipes[id] = t
                    t[name] = prof or "?"
                end
            end
        end
    end
end

local function RecipesFor(itemID)
    local list, seen = {}, {}
    local static = IUI_StaticRecipes and IUI_StaticRecipes[itemID]
    if static then
        for _, s in ipairs(static) do
            if not seen[s] then seen[s] = true; list[#list + 1] = s end
        end
    end
    local learned = IUI_DB and IUI_DB.recipes and IUI_DB.recipes[itemID]
    if learned then
        for name, prof in pairs(learned) do
            local s = (prof ~= "?") and (name .. " (" .. prof .. ")") or name
            if not seen[s] then seen[s] = true; list[#list + 1] = s end
        end
    end
    table.sort(list)
    return list
end

---------------------------------------------------------------------
-- Quests (live from the quest log + static data)
---------------------------------------------------------------------
-- titles of the quests currently in the player's log -> { complete = bool }
local function QuestLogTitles()
    local t = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries() or 0) do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.title then
                local done = info.questID and C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID) or false
                t[info.title] = { id = info.questID, complete = done and true or false }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, (GetNumQuestLogEntries()) do
            local title, _, _, isHeader, _, isComplete = GetQuestLogTitle(i)
            if title and not isHeader then t[title] = { complete = (isComplete == 1) } end
        end
    end
    return t
end

-- Returns entries { title, level, active, complete, have, need } and a verdict:
-- "keep" (an active quest still needs it), "turnin" (objective done, hand it in), "sell" (no active quest)
-- Quest items: item class 12, bind type 4, or a "Quest Item" line in the tooltip
-- (some quest items, e.g. Kravel's Crate, are filed as consumables)
local function IsQuestClassItem(itemID, tt)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local ok, _, _, _, _, _, c = pcall(instant, itemID)
    if ok and c == 12 then return true end
    local ok2, info = pcall(function() return select(14, GetItemInfo(itemID)) end)
    if ok2 and info == 4 then return true end
    local qline = ITEM_BIND_QUEST or "Quest Item"
    local name = tt and tt.GetName and tt:GetName()
    if name then
        for i = 2, math.min(tt:NumLines(), 8) do
            local fs = _G[name .. "TextLeft" .. i]
            if fs and fs:GetText() == qline then return true end
        end
    end
    return false
end

local function QuestsFor(itemID, itemName, tt)
    local log = QuestLogTitles()
    local entries, byTitle = {}, {}
    local static = IUI_StaticQuests and IUI_StaticQuests[itemID]
    if static then
        for _, s in ipairs(static) do
            local title, lvl = s:match("^(.-) %((%d+)%)$")
            title = title or s
            local e = { title = title, level = lvl and tonumber(lvl) }
            entries[#entries + 1] = e
            byTitle[title] = e
        end
    end

    -- live objectives: progress for the item in quests in the log
    if C_QuestLog and C_QuestLog.GetQuestObjectives and itemName then
        for title, q in pairs(log) do
            if q.id then
                for _, o in ipairs(C_QuestLog.GetQuestObjectives(q.id) or {}) do
                    if o.type == "item" and o.text and o.text:find(itemName, 1, true) then
                        local e = byTitle[title]
                        if not e then
                            e = { title = title }
                            entries[#entries + 1] = e
                            byTitle[title] = e
                        end
                        e.have, e.need = o.numFulfilled or 0, o.numRequired or 0
                        e.objectiveHit = true
                        break
                    end
                end
            end
        end
    end
    if GetNumQuestLogEntries and GetQuestLogTitle and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
        for i = 1, (GetNumQuestLogEntries()) do
            local title, _, _, isHeader = GetQuestLogTitle(i)
            if title and not isHeader then
                for j = 1, (GetNumQuestLeaderBoards(i) or 0) do
                    local text, objType = GetQuestLogLeaderBoard(j, i)
                    if objType == "item" and text and text:match("^(.-):%s*%d+/%d+") == itemName then
                        local e = byTitle[title]
                        if not e then
                            e = { title = title }
                            entries[#entries + 1] = e
                            byTitle[title] = e
                        end
                        local h, n = text:match("(%d+)/(%d+)")
                        e.have, e.need = tonumber(h), tonumber(n)
                        e.objectiveHit = true
                        break
                    end
                end
            end
        end
    end

    -- nothing found: look for the item name in the quest log (titles, any objective text, quest text)
    if #entries == 0 and itemName and itemName ~= "" and itemID and IsQuestClassItem(itemID, tt) then
        local lname = itemName:lower()
        local function has(s) return s and s:lower():find(lname, 1, true) end
        local function add(title)
            if not byTitle[title] then
                local e = { title = title }
                entries[#entries + 1] = e
                byTitle[title] = e
            end
        end
        for title, q in pairs(log) do
            local hit = has(title) or (title:lower() ~= "" and lname:find(title:lower(), 1, true))
            if not hit and q.id and C_QuestLog then
                if C_QuestLog.GetQuestObjectives then
                    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q.id)
                    if ok and objs then
                        for _, o in ipairs(objs) do if has(o.text) then hit = true; break end end
                    end
                end
                if not hit and C_QuestLog.GetQuestLogQuestText then
                    local ok, desc, obj = pcall(C_QuestLog.GetQuestLogQuestText, q.id)
                    if ok and (has(desc) or has(obj)) then hit = true end
                end
            end
            if hit then add(title) end
        end
    end

    local verdict = "sell"
    for _, e in ipairs(entries) do
        local q = log[e.title]
        e.active = q ~= nil
        if q then
            e.complete = q.complete or (e.need and e.need > 0 and e.have and e.have >= e.need) or false
            if e.complete then
                if verdict ~= "keep" then verdict = "turnin" end
            else
                verdict = "keep"
            end
        end
    end
    return entries, verdict
end

---------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------
local function TooltipHasClassesLine(tt)
    local pat = ITEM_CLASSES_ALLOWED and (ITEM_CLASSES_ALLOWED:gsub("%%s", ""))
    local name = tt.GetName and tt:GetName()
    if not (pat and name) then return false end
    for i = 2, tt:NumLines() do
        local fs = _G[name .. "TextLeft" .. i]
        local text = fs and fs:GetText()
        if text and text:find(pat, 1, true) then return true end
    end
    return false
end

local ICON_DIR = "Interface\\Icons\\"
local PROF_ICONS = {
    Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving",
    Engineering = "Trade_Engineering", Leatherworking = "Trade_LeatherWorking", Tailoring = "Trade_Tailoring",
    Cooking = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSalvation", Mining = "Trade_Mining",
    Fishing = "Trade_Fishing", Herbalism = "Trade_Herbalism", Skinning = "INV_Misc_Pelt_Wolf_01",
    Jewelcrafting = "INV_Misc_Gem_01",
}
local function Icon(path, size)
    return ("|T%s:%d:%d:0:0|t"):format(path, size or 14, size or 14)
end
local function ProfIcon(prof)
    local f = PROF_ICONS[prof]
    return f and (Icon(ICON_DIR .. f) .. " ") or ""
end

-- Section styles: coloured header with an icon, a thin divider above, bulleted lines
local SECTION = {
    classes = { icon = ICON_DIR .. "INV_Shield_06", color = "ff7fc4ff", dot = "ff7fc4ff" },
    recipes = { icon = ICON_DIR .. "INV_Scroll_03", color = "ffffd24d", dot = "ffffd24d" },
    quests  = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", color = "ff5cff8a", dot = "ff5cff8a" },
    drops   = { icon = ICON_DIR .. "INV_Misc_Bone_HumanSkull_01", color = "ffff8a5c", dot = "ffff8a5c" },
}

local function AddSection(tt, kind, header, lines, count)
    local s = SECTION[kind]
    tt:AddLine(" ")
    -- thin divider
    tt:AddLine("|TInterface\\Buttons\\WHITE8X8:1:230:0:0:8:8:0:8:0:8:70:90:130|t")
    local text = ("%s |c%s%s|r"):format(Icon(s.icon, 16), s.color, header)
    if count and count > 0 then text = text .. (" |cff8a8a99(%d)|r"):format(count) end
    tt:AddLine(text)
    for _, l in ipairs(lines) do
        tt:AddLine(("|c%s-|r %s"):format(s.dot, l), 1, 1, 1, true)
    end
end

local function Trace(...)
    if IUI_DB and IUI_DB.debug then print(TITLE .. ":", ...) end
end

local function Process(tt, data)
    if not Enabled() or not tt then return end
    local name, link
    if tt.GetItem then name, link = tt:GetItem() end
    local itemID = link and tonumber(tostring(link):match("item:(%d+)"))
    if not itemID and type(data) == "table" then
        itemID = tonumber(data.id)
        link = data.hyperlink or link
    end
    Trace("предмет", tostring(itemID), tostring(name))
    if not itemID then return end
    if not name then name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or GetItemInfo(itemID) end
    link = link or tostring(itemID)

    local ctrl = IsControlKeyDown and IsControlKeyDown() and true or false
    if tt.iuiItem == link and tt.iuiLines == tt:NumLines() and tt.iuiCtrl == ctrl then Trace("уже добавлено") return end

    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local _, _, _, equipLoc, _, classID, subID = instant(itemID)
    Trace("classID", tostring(classID), "subID", tostring(subID), "loc", tostring(equipLoc))
    local added = false

    local classes = ClassesFor(classID, subID, equipLoc)
    if classes and not TooltipHasClassesLine(tt) then
        if classes == "all" then
            AddSection(tt, "classes", T("Can be worn by"), { "|cffe6e6e6" .. T("All classes") .. "|r" })
        elseif #classes > 0 then
            -- two classes per line keeps the tooltip narrow
            local lines = {}
            for i = 1, #classes, 2 do
                lines[#lines + 1] = classes[i] .. (classes[i + 1] and ("   " .. classes[i + 1]) or "")
            end
            AddSection(tt, "classes", T("Can be worn by"), lines, #classes)
        end
        added = true
    end

    local drops = IUI_StaticDrops and IUI_StaticDrops[itemID]
    local skin = IUI_SkinTiers and IUI_SkinTiers[itemID]
    local hasDrops = (drops and #drops > 0) or skin
    if hasDrops and not ctrl then
        tt:AddLine(" ")
        tt:AddLine("|cff8a8a99" .. T("Hold Ctrl: where it drops") .. "|r")
        added = true
    elseif hasDrops then
        local lines = {}
        drops = drops or {}
        if skin then
            lines[#lines + 1] = ("|cffe6c85c" .. T("Skinning beasts") .. "|r |cff8a8a99(" .. T("approx. level %d-%d") .. ")|r"):format(skin[1], skin[2])
            for _, m in ipairs(skin[3]) do
                lines[#lines + 1] = ("   |cffffffff%s|r |cff8a8a99(%s)|r  |cffc8a46e%s|r"):format(m[1], m[2], m[3])
            end
        end
        for _, d in ipairs(drops) do
            local lvl = (d[2] and d[2] ~= "") and (" |cff8a8a99(" .. d[2] .. ")|r") or (d[5] == "O" and " |cff8a8a99" .. T("(object)") .. "|r" or "")
            lines[#lines + 1] = ("|cffffffff%s|r%s  %s |cffb0b0c0~%s%%|r"):format(d[1], lvl, d[3] ~= "" and ("|cffc8a46e" .. d[3] .. "|r") or "", tostring(d[4]))
        end
        AddSection(tt, "drops", T("Dropped by"), lines)
        added = true
    end

    local recipes = RecipesFor(itemID)
    if #recipes > 0 then
        local shown = {}
        if #recipes <= 8 then
            for i = 1, #recipes do
                local base, prof = recipes[i]:match("^(.*) %((.-)%)$")
                shown[i] = base and (ProfIcon(prof) .. base .. " |cff8a8a99" .. prof .. "|r") or recipes[i]
            end
        else
            -- many recipes: group by profession, show a few examples each
            local byProf, order = {}, {}
            for _, r in ipairs(recipes) do
                local base, prof = r:match("^(.*) %((.-)%)$")
                prof = prof or "?"
                if not byProf[prof] then byProf[prof] = {}; order[#order + 1] = prof end
                table.insert(byProf[prof], base or r)
            end
            for _, prof in ipairs(order) do
                local list = byProf[prof]
                local ex = {}
                for i = 1, math.min(#list, 3) do ex[i] = list[i] end
                shown[#shown + 1] = ("%s|cffffd100%s|r |cff8a8a99(%d)|r  %s%s"):format(ProfIcon(prof), prof, #list, table.concat(ex, ", "), #list > 3 and "..." or "")
            end
        end
        AddSection(tt, "recipes", T("Used in recipes"), shown, #recipes)
        added = true
    end

    local quests, verdict = QuestsFor(itemID, name, tt)
    if #quests > 0 then
        local styled = {}
        -- quests in the log first
        table.sort(quests, function(x, y)
            if x.active ~= y.active then return x.active end
            return x.title < y.title
        end)
        for i, e in ipairs(quests) do
            local mark, col
            if e.active and e.complete then mark, col = "|cff5cff8a[" .. T("hand in") .. "]|r ", "|cff5cff8a"
            elseif e.active then mark, col = "|cff5cff8a[" .. T("in log") .. "]|r ", "|cffffffff"
            else mark, col = "|cff8a8a99[" .. T("not in log") .. "]|r ", "|cff9a9aa8" end
            local extra = ""
            if e.have and e.need and e.need > 0 then extra = (" |cff999999(%d/%d)|r"):format(e.have, e.need)
            elseif e.level then extra = (" |cff8a8a99(%d)|r"):format(e.level) end
            styled[i] = mark .. col .. e.title .. "|r" .. extra
        end
        AddSection(tt, "quests", T("Needed for quests"), styled, #quests)
        local v
        if verdict == "keep" then v = "|cffffd24d" .. T("DO NOT SELL") .. "|r |cffb0b0c0- " .. T("an active quest needs it") .. "|r"
        elseif verdict == "turnin" then v = "|cff5cff8a" .. T("Quest ready") .. "|r |cffb0b0c0- " .. T("hand it in, keep the item until then") .. "|r"
        elseif (select(11, GetItemInfo(itemID)) or 0) == 0 then
            v = "|cff9a9aa8" .. T("No active quest needs it - a vendor will not buy it, destroy it if you need the space (only useful if you take the quest later)") .. "|r"
        else v = "|cff9a9aa8" .. T("No active quest needs it - safe to sell (only useful if you take the quest later)") .. "|r" end
        tt:AddLine(v, 1, 1, 1, true)
        added = true
    elseif itemID then
        -- quest item that the quest database does not link to any quest
        if IsQuestClassItem(itemID, tt) then
            tt:AddLine("|cffffd24d" .. T("DO NOT SELL") .. "|r |cffb0b0c0- " .. T("quest item, keep it (quest not in the database)") .. "|r", 1, 1, 1, true)
            added = true
        end
    end

    if added then
        tt:Show() -- resize
    end
    tt.iuiItem, tt.iuiLines, tt.iuiCtrl = link, tt:NumLines(), ctrl
end

local function ClearMarks(tt)
    tt.iuiItem, tt.iuiLines = nil, nil
end

-- Never let an error break the tooltip; show it in chat when /iui debug is on.
local function SafeProcess(tt, data)
    local ok, err = pcall(Process, tt, data)
    if not ok and IUI_DB and IUI_DB.debug then
        print(TITLE .. " |cffff5555ошибка:|r " .. tostring(err))
    end
end

local function HookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
            Trace("хук сработал", tt and tt.GetName and tt:GetName() or "?")
            SafeProcess(tt, data)
        end)
        if GameTooltip then GameTooltip:HookScript("OnTooltipCleared", ClearMarks) end
    else
        for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
            if tt then
                tt:HookScript("OnTooltipSetItem", SafeProcess)
                tt:HookScript("OnTooltipCleared", ClearMarks)
            end
        end
    end
end

---------------------------------------------------------------------
-- Minimap button: click toggles, green = on, red = off, drag to move
---------------------------------------------------------------------
local button

local function UpdateButton()
    if not button then return end
    local on = Enabled()
    button.icon:SetDesaturated(not on)
    button.icon:SetAlpha(on and 1 or 0.6)
    if on then
        button.dot:SetColorTexture(0.1, 0.9, 0.2, 1)
    else
        button.dot:SetColorTexture(0.9, 0.15, 0.15, 1)
    end
end

local function PlaceButton()
    local angle = math.rad(IUI_DB.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function ToggleAddon()
    IUI_DB.enabled = not Enabled()
    UpdateButton()
    print(TITLE .. ": " .. (Enabled() and ("|cff33ff33" .. T("enabled") .. "|r") or ("|cffff4444" .. T("disabled") .. "|r")))
end

local function CreateMinimapButton()
    button = CreateFrame("Button", "ItemUseInfoMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\ItemUseInfo\\icon")
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    -- status dot (round via mask)
    local dot = button:CreateTexture(nil, "OVERLAY", nil, 7)
    dot:SetSize(10, 10)
    dot:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 3)
    local mask = button:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(dot)
    dot:AddMaskTexture(mask)
    button.dot = dot

    button:SetScript("OnClick", ToggleAddon)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("ItemUseInfo")
        GameTooltip:AddLine(Enabled() and T("Enabled (click to turn off)") or T("Disabled (click to turn on)"), 1, 1, 1)
        GameTooltip:AddLine(T("Drag to move"), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            IUI_DB.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            PlaceButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    PlaceButton()
    UpdateButton()
end


-- Re-run the tooltip when Ctrl is pressed or released (the "Dropped by" section needs Ctrl)
local ctrlWatcher = CreateFrame("Frame")
pcall(ctrlWatcher.RegisterEvent, ctrlWatcher, "MODIFIER_STATE_CHANGED")
ctrlWatcher:SetScript("OnEvent", function(_, _, key)
    if key ~= "LCTRL" and key ~= "RCTRL" then return end
    local tt = GameTooltip
    if not (tt and tt:IsShown() and tt.iuiItem) then return end
    local ok = tt.RefreshData and pcall(tt.RefreshData, tt)
    if not ok then
        local o = tt:GetOwner()
        local h = o and o.GetScript and o:GetScript("OnEnter")
        if h then pcall(h, o) end
    end
end)

---------------------------------------------------------------------
-- Events and slash command
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    IUI_DB = IUI_DB or {}
    IUI_DB.recipes = IUI_DB.recipes or {}
    local ok1, e1 = pcall(HookTooltips)
    if not ok1 then print(TITLE .. " |cffff5555ошибка подсказок:|r " .. tostring(e1)) end
    if AddonHub then
        -- one shared minimap button: switch on/off from there
        AddonHub.Register({
            id = "ItemUseInfo", name = "ItemUseInfo",
            icon = "Interface\\AddOns\\ItemUseInfo\\icon",
            isEnabled = Enabled,
            setEnabled = function(on) IUI_DB.enabled = on end,
        })
    else
        local ok2, e2 = pcall(CreateMinimapButton)
        if not ok2 then print(TITLE .. " |cffff5555ошибка кнопки:|r " .. tostring(e2)) end
    end
    print(TITLE .. " " .. T("loaded. /iui turns it on/off."))
end

local f = CreateFrame("Frame")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif IUI_DB then
        pcall(ScanTradeSkills)
    end
end)
-- Register each event separately: an unknown event must not stop the addon.
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE" }) do
    pcall(f.RegisterEvent, f, ev)
end

SLASH_ITEMUSEINFO1 = "/iui"
SlashCmdList["ITEMUSEINFO"] = function(msg)
    if msg and msg:lower():match("^%s*debug") then
        IUI_DB.debug = not IUI_DB.debug
        print(TITLE .. ": отладка " .. (IUI_DB.debug and "включена" or "выключена"))
        return
    end
    ToggleAddon()
end
