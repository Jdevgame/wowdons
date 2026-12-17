-- MobLoot: adds "what it drops and how often" to the mob tooltip.
-- The game has no drop-rate data, so the addon learns it from your own kills:
-- every kill counts, every looted item counts, the percentage = drops / kills.
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Drops"] = "Выпадает",
    ["Gathered from it"] = "Можно собрать (шкура и т.п.)",
    ["skinned"] = "снято",
    ["kills"] = "убийств",
    ["No drop data yet - kill it and loot it"] = "Данных о дропе пока нет - убейте и залутайте",
    ["...and %d more"] = "...и ещё %d",
    ["MobLoot settings"] = "Настройки MobLoot",
    ["Show drops in the mob tooltip"] = "Показывать дроп в подсказке монстра",
    ["Show the mob tooltip at a fixed place"] = "Подсказка монстра в выбранном месте (двигайте рамку-образец)",
    ["Mob tooltip goes here (drag me)"] = "Подсказка появится здесь (перетащите)",
    ["Sample item"] = "Пример предмета",
    ["Sample material"] = "Пример материала",
    ["Hide grey items"] = "Не показывать серые предметы",
    ["Lines in the tooltip: %d"] = "Строк в подсказке: %d",
    ["Forget all collected data"] = "Забыть все собранные данные",
    ["Data erased"] = "Данные стёрты",
    ["Mobs known: %d"] = "Известных монстров: %d",
    ["loaded. /ml toggles the tooltip, /ml top N sets the line count, /ml config opens settings."] =
        "загружен. /ml - вкл/выкл подсказку, /ml top N - число строк, /ml config - настройки.",
    ["on"] = "включено", ["off"] = "выключено",
} })

local TITLE = "|cffe0a040MobLoot|r"
local DEFAULTS = { show = true, top = 6, hideGrey = false, anchor = false }
local db

local seenKill = {}   -- GUIDs already counted as a kill (session only)
local lootedGUID = {} -- GUIDs whose loot we already recorded (session only; a re-opened window / skinning is not a new drop)

local function NpcID(guid)
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

local function Mob(id, name)
    local m = db.mobs[id]
    if not m then m = { k = 0, it = {} }; db.mobs[id] = m end
    if name and name ~= "" then m.name = name end
    return m
end

local gatherUntil = 0   -- a Skinning cast was sent: the next loot window holds gathered materials, not drops
local skinnedGUID = {}
local SKINNING = { [8613] = true, [8617] = true, [8618] = true, [10768] = true, [32678] = true, [50305] = true }
local xpTokens = {} -- name -> kills already counted from the experience message, waiting for their loot

local function CountKill(guid, name)
    local id = NpcID(guid)
    if not id or seenKill[guid] then return end
    seenKill[guid] = true
    local m = Mob(id, name)
    if name and (xpTokens[name] or 0) > 0 then
        xpTokens[name] = xpTokens[name] - 1 -- this kill was counted when the "dies, you gain experience" line arrived
    else
        m.k = m.k + 1
    end
end

-- "Cave Yeti dies, you gain 55 experience." counts a kill even when the corpse gives no loot
local function OnXPMessage(msg)
    local name = type(msg) == "string" and msg:match("^(.-) dies, you gain")
    if not name or name == "" then return end
    for id, m in pairs(db.mobs) do
        if m.name == name then
            m.k = m.k + 1
            xpTokens[name] = (xpTokens[name] or 0) + 1
            return
        end
    end
end

---------------------------------------------------------------------
-- Learning
---------------------------------------------------------------------
local function OnLoot()
    local n = GetNumLootItems and GetNumLootItems() or 0
    if n == 0 or not GetLootSourceInfo then return end
    local perGuid = {} -- guid -> list of { id, name, col, qty }
    for slot = 1, n do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local itemID = link and tonumber(link:match("item:(%d+)"))
        if itemID then
            local name = link:match("%[(.-)%]") or ("item:" .. itemID)
            local col = link:match("|cff(%x%x%x%x%x%x)") or "ffffff"
            local srcs = { GetLootSourceInfo(slot) }
            for i = 1, #srcs, 2 do
                local guid, qty = srcs[i], tonumber(srcs[i + 1]) or 1
                if NpcID(guid) then
                    perGuid[guid] = perGuid[guid] or {}
                    table.insert(perGuid[guid], { itemID, name, col, qty })
                end
            end
        end
    end
    local gather = GetTime() < gatherUntil
    if gather then gatherUntil = 0 end
    for guid, list in pairs(perGuid) do
        if gather then
            if not skinnedGUID[guid] then
                skinnedGUID[guid] = true
                local nm
                if UnitGUID("target") == guid then nm = UnitName("target")
                elseif UnitGUID("mouseover") == guid then nm = UnitName("mouseover") end
                local m = Mob(NpcID(guid), nm)
                m.sk = m.sk or {}
                m.sn = (m.sn or 0) + 1
                for _, e in ipairs(list) do
                    m.it[e[1]] = nil -- gathered material is never a drop
                    local it = m.sk[e[1]]
                    if not it then it = { c = 0, q = 0 }; m.sk[e[1]] = it end
                    it.c = it.c + 1
                    it.q = it.q + e[4]
                    it.n, it.col = e[2], e[3]
                end
            end
        elseif not lootedGUID[guid] then
            -- the combat log is closed to addons in this client, so only corpses that gave items count as kills
            lootedGUID[guid] = true
            local id = NpcID(guid)
            local nm
            if UnitGUID("target") == guid then nm = UnitName("target")
            elseif UnitGUID("mouseover") == guid then nm = UnitName("mouseover") end
            CountKill(guid, nm)
            local m = Mob(id)
            for _, e in ipairs(list) do
                if not (m.sk and m.sk[e[1]]) then
                    local it = m.it[e[1]]
                    if not it then it = { c = 0, q = 0 }; m.it[e[1]] = it end
                    it.c = it.c + 1
                    it.q = it.q + e[4]
                    it.n, it.col = e[2], e[3]
                end
            end
        end
    end
end

---------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------
local function Pct(c, k)
    if k <= 0 then return "?" end
    local p = c / k * 100
    if p > 100 then p = 100 end
    if p >= 10 then return ("%d%%"):format(p + 0.5) end
    return ("%.1f%%"):format(p)
end

-- lines for one mob: { left, right } (right is nil for plain lines, left == " " is a spacer)
local function Section(out, title, tbl, total, count)
    local list = {}
    for itemID, it in pairs(tbl) do
        if not (db.hideGrey and it.col == "9d9d9d") then list[#list + 1] = { id = itemID, it = it } end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b)
        if a.it.c ~= b.it.c then return a.it.c > b.it.c end
        return (a.it.n or "") < (b.it.n or "")
    end)
    local k = math.max(total, 1)
    out[#out + 1] = { " " }
    out[#out + 1] = { "|cffe0a040" .. title .. "|r  |cff8a8a99(" .. count .. ": " .. total .. ")|r" }
    for i = 1, math.min(#list, db.top) do
        local e = list[i]
        local extra = e.it.q > e.it.c and (" |cff8a8a99x" .. ("%.1f"):format(e.it.q / e.it.c) .. "|r") or ""
        out[#out + 1] = { "|cff" .. (e.it.col or "ffffff") .. (e.it.n or ("item:" .. e.id)) .. "|r" .. extra,
            "|cffffffff" .. Pct(e.it.c, k) .. "|r" }
    end
    if #list > db.top then out[#out + 1] = { "|cff8a8a99" .. T("...and %d more"):format(#list - db.top) .. "|r" } end
end

local function MobLines(m)
    local out = {}
    if next(m.it) then
        Section(out, T("Drops"), m.it, m.k, T("kills"))
    elseif m.k > 0 and not (m.sk and next(m.sk)) then
        out[#out + 1] = { " " }
        out[#out + 1] = { "|cffe0a040" .. T("Drops") .. "|r  |cff8a8a99(" .. T("kills") .. ": " .. m.k .. ")|r" }
        out[#out + 1] = { "|cff8a8a99" .. T("No drop data yet - kill it and loot it") .. "|r" }
    end
    if m.sk and next(m.sk) then
        Section(out, T("Gathered from it"), m.sk, m.sn or 1, T("skinned"))
    end
    return out
end

---------------------------------------------------------------------
-- Movable window (optional)
---------------------------------------------------------------------
local win, winRows = nil, {}
local winGUID
local function WinFont(fs, size)
    local path = (AddonLang.Get() == "ru") and "Fonts\\ARIALN.TTF" or select(1, GameFontNormal:GetFont())
    fs:SetFont(path, size, "")
end

local function PlaceWin()
    win:ClearAllPoints()
    local p = db.apoint
    if p then win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2]) else win:SetPoint("RIGHT", UIParent, "RIGHT", -60, 0) end
end

local function BuildWin()
    win = CreateFrame("Frame", "MobLootWindow", UIParent, "BackdropTemplate")
    win:SetSize(250, 40)
    win:SetFrameStrata("MEDIUM")
    win:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    win:SetBackdropColor(0.05, 0.06, 0.09, 0.85)
    win:SetBackdropBorderColor(0.2, 0.25, 0.35, 1)
    win:SetMovable(true); win:SetClampedToScreen(true); win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        db.apoint = { self:GetLeft(), self:GetTop() } -- the mob tooltip's top-left corner goes here
    end)
    win.title = win:CreateFontString(nil, "OVERLAY")
    win.title:SetPoint("TOPLEFT", 8, -6)
    WinFont(win.title, 12)
    PlaceWin()
    win:Hide()
end

local cfg -- settings window (created below)

local function SampleLines()
    return {
        { " " },
        { "|cffe0a040" .. T("Drops") .. "|r  |cff8a8a99(" .. T("kills") .. ": 20)|r" },
        { "|cff1eff00" .. T("Sample item") .. "|r", "|cffffffff45%|r" },
        { "|cffffffff" .. T("Sample item") .. " 2|r", "|cffffffff12%|r" },
        { " " },
        { "|cffe0a040" .. T("Gathered from it") .. "|r  |cff8a8a99(" .. T("skinned") .. ": 8)|r" },
        { "|cffffffff" .. T("Sample material") .. "|r", "|cffffffff88%|r" },
    }
end

local function RenderLines(lines, name)
    if not win then BuildWin() end
    win.title:SetText("|cffe0a040" .. (name or "MobLoot") .. "|r")
    local y = -24
    for i, ln in ipairs(lines) do
        local row = winRows[i]
        if not row then
            row = { l = win:CreateFontString(nil, "OVERLAY"), r = win:CreateFontString(nil, "OVERLAY") }
            WinFont(row.l, 11); WinFont(row.r, 11)
            row.l:SetJustifyH("LEFT"); row.r:SetJustifyH("RIGHT")
            row.l:SetWordWrap(false)
            winRows[i] = row
        end
        row.l:ClearAllPoints(); row.r:ClearAllPoints()
        row.l:SetPoint("TOPLEFT", 8, y)
        row.l:SetWidth(ln[2] and 180 or 234)
        row.r:SetPoint("TOPRIGHT", -8, y)
        row.l:SetText(ln[1] == " " and "" or ln[1])
        row.r:SetText(ln[2] or "")
        row.l:Show(); row.r:Show()
        y = y - (ln[1] == " " and 6 or 15)
    end
    for i = #lines + 1, #winRows do winRows[i].l:Hide(); winRows[i].r:Hide() end
    win:SetHeight(-y + 8)
    win:Show()
end

-- the marker is only shown while the settings are open: drag it where the mob tooltip should appear
local function UpdateWin()
    if not db then return end
    if cfg and cfg:IsShown() then
        RenderLines(SampleLines(), T("Mob tooltip goes here (drag me)"))
    elseif win then
        win:Hide()
    end
end

-- the game's own tooltip is moved to the chosen place (no second frame)
local function HookAnchor()
    if not hooksecurefunc then return end
    hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tt)
        if db and db.anchor and db.apoint and tt == GameTooltip then
            tt:ClearAllPoints()
            tt:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.apoint[1], db.apoint[2])
        end
    end)
end

local function AddDrops(tt, guid)
    if not db or not db.show or not tt or tt ~= GameTooltip then return end
    local id = NpcID(guid)
    if not id then return end
    local m = db.mobs[id]
    if not m then return end
    local lines = MobLines(m)
    if #lines == 0 then return end
    for _, ln in ipairs(lines) do
        if ln[2] then tt:AddDoubleLine(ln[1], ln[2]) else tt:AddLine(ln[1]) end
    end
    tt:Show()
end

-- The tooltip is filled one frame later from our own timer: doing it inside the game's tooltip
-- callback taints the secure code that runs right after it ("blocked from an action only available to the Blizzard UI").
local pending, added = false, false
local function Later(guid)
    if added or pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        if added or not GameTooltip:IsShown() then return end
        if UnitGUID("mouseover") ~= guid then return end -- the cursor moved on
        added = true
        pcall(AddDrops, GameTooltip, guid)
    end)
end

local function HookTooltip()
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipCleared", function() added = false end)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
            if tt ~= GameTooltip then return end
            local guid = UnitGUID("mouseover")
            if guid then Later(guid) end
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function()
            local guid = UnitGUID("mouseover")
            if guid then Later(guid) end
        end)
    end
end

---------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------
local function ToggleConfig()
    if cfg then cfg:SetShown(not cfg:IsShown()); UpdateWin(); return end
    cfg = CreateFrame("Frame", "MobLootConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(320, 290)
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
    title:SetPoint("TOP", 0, -12); title:SetText(T("MobLoot settings"))
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)
    cfg:SetScript("OnHide", function() pcall(UpdateWin) end)

    local function Check(y, label, key, onChange)
        local cb = CreateFrame("CheckButton", nil, cfg, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 14, y)
        cb.text = cb.text or cb.Text
        if cb.text then cb.text:SetText(T(label)) end
        cb:SetChecked(db[key] and true or false)
        cb:SetScript("OnClick", function(self) db[key] = self:GetChecked() and true or false; if onChange then onChange() end end)
    end
    Check(-40, "Show drops in the mob tooltip", "show")
    Check(-68, "Hide grey items", "hideGrey")
    Check(-150, "Show the mob tooltip at a fixed place", "anchor")

    local topText = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    topText:SetPoint("TOPLEFT", 20, -106)
    local function UpdateTop() topText:SetText(T("Lines in the tooltip: %d"):format(db.top)) end
    UpdateTop()
    local function Step(label, x, d)
        local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
        b:SetSize(28, 22); b:SetPoint("TOPLEFT", x, -102); b:SetText(label)
        b:SetScript("OnClick", function() db.top = math.max(1, math.min(15, db.top + d)); UpdateTop() end)
    end
    Step("-", 220, -1); Step("+", 252, 1)

    local count = cfg:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    count:SetPoint("TOPLEFT", 20, -134)
    local n = 0
    for _ in pairs(db.mobs) do n = n + 1 end
    count:SetText(T("Mobs known: %d"):format(n))

    local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
    b:SetSize(200, 24); b:SetPoint("BOTTOM", 0, 14); b:SetText(T("Forget all collected data"))
    b:SetScript("OnClick", function()
        wipe(db.mobs); wipe(seenKill); wipe(lootedGUID)
        count:SetText(T("Mobs known: %d"):format(0))
        print(TITLE .. ": " .. T("Data erased"))
    end)
    UpdateWin() -- show the sample window right away (the first opening used to skip this)
end

---------------------------------------------------------------------
-- Init / events
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    MobLootDB = MobLootDB or {}
    db = MobLootDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    db.mobs = db.mobs or {}
    for _, m in pairs(db.mobs) do -- clean-up: something gathered from a corpse is not also a drop
        if m.sk and m.it then for id in pairs(m.sk) do m.it[id] = nil end end
    end
    HookTooltip()
    HookAnchor()
    if AddonHub then
        AddonHub.Register({
            id = "MobLoot", name = "MobLoot",
            icon = "Interface\\Icons\\INV_Misc_Bag_10",
            isEnabled = function() return db.show end,
            setEnabled = function(on) db.show = on end,
            config = ToggleConfig,
        })
    end
    print(TITLE .. " " .. T("loaded. /ml toggles the tooltip, /ml top N sets the line count, /ml config opens settings."))
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif not db then
        return
    elseif event == "LOOT_OPENED" then
        pcall(OnLoot)
    elseif event == "UNIT_SPELLCAST_SENT" then
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(a4)
        if SKINNING[a4] or name == "Skinning" then gatherUntil = GetTime() + 15 end
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        pcall(OnXPMessage, a1)
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "LOOT_OPENED", "CHAT_MSG_COMBAT_XP_GAIN" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SENT", "player")

SLASH_MOBLOOT1 = "/ml"
SlashCmdList["MOBLOOT"] = function(msg)
    if not db then return end
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if cmd == "config" then
        ToggleConfig()
    elseif cmd == "top" and tonumber(arg) then
        db.top = math.max(1, math.min(15, math.floor(tonumber(arg))))
        print(TITLE .. ": " .. T("Lines in the tooltip: %d"):format(db.top))
    else
        db.show = not db.show
        print(TITLE .. ": " .. (db.show and T("on") or T("off")))
    end
end
