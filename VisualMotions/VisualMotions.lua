-- Visual Motions: when someone emotes at you (waves, bows, kisses...), a bar on the screen lights up
-- and then slowly fades out.
local ADDON = ...
local T = AddonLang.New({ ru = {
    ["Visual Motions"] = "Visual Motions",
    ["Drag me to place the indicators"] = "Перетащите, чтобы выбрать место",
    ["Visual Motions settings"] = "Настройки Visual Motions",
    ["Only emotes aimed at me"] = "Только эмоции, направленные на меня",
    ["Play a sound"] = "Проигрывать звук",
    ["Fade time: %d s"] = "Время затухания: %d с",
    ["Test"] = "Проверить",
    ["Reset position"] = "Сбросить позицию",
    ["Test emote"] = "Тест",
    ["waves at you"] = "машет вам",
    ["loaded. /vm opens settings, /vm test shows a sample."] = "загружен. /vm - настройки, /vm test - показать пример.",
} })

local TITLE = "|cffffb347Visual Motions|r"
local DEFAULTS = { directed = true, sound = true, fade = 8 }
local db

local MAX_ROWS = 5
local HOLD = 1.5       -- seconds at full strength before the slow fade starts
local anchor, rows, active = nil, {}, {}
local cfg

local function FontPath()
    if AddonLang.Get() == "ru" then return "Fonts\\ARIALN.TTF" end
    return select(1, GameFontNormal:GetFont())
end

---------------------------------------------------------------------
-- Indicators
---------------------------------------------------------------------
local function Layout()
    for i, r in ipairs(active) do
        r:ClearAllPoints()
        r:SetPoint("TOP", anchor, "BOTTOM", 0, -4 - (i - 1) * 32)
    end
end

local function NewRow()
    local r = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    r:SetSize(300, 28)
    r:SetFrameStrata("HIGH")
    r:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    r.glow = r:CreateTexture(nil, "BACKGROUND")
    r.glow:SetPoint("TOPLEFT", -8, 8); r.glow:SetPoint("BOTTOMRIGHT", 8, -8)
    r.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    r.text = r:CreateFontString(nil, "OVERLAY")
    r.text:SetFont(FontPath(), 13, "OUTLINE")
    r.text:SetPoint("LEFT", 10, 0); r.text:SetPoint("RIGHT", -10, 0)
    r.text:SetJustifyH("CENTER"); r.text:SetWordWrap(false)
    r:Hide()
    return r
end

local function Release(r)
    r:Hide()
    for i, a in ipairs(active) do if a == r then table.remove(active, i); break end end
    Layout()
end

local function Show(msg)
    local r
    for _, c in ipairs(rows) do if not c:IsShown() then r = c; break end end
    if not r then
        if #rows < MAX_ROWS then
            r = NewRow(); rows[#rows + 1] = r
        else
            r = active[#active] -- reuse the oldest
            Release(r)
        end
    end
    r.text:SetText(msg)
    r.born = GetTime()
    r:SetAlpha(1)
    r:Show()
    table.insert(active, 1, r) -- newest on top
    Layout()
    if db.sound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
end

local function Update(r, now)
    local age = now - r.born
    local fade = math.max(2, db.fade)
    if age >= HOLD + fade then Release(r); return end
    -- the flash: bright gold at the start, settling into a calm colour
    local k = math.max(0, 1 - age / 1.2)
    r:SetBackdropColor(0.08 + 0.5 * k, 0.07 + 0.35 * k, 0.04 + 0.05 * k, 0.88)
    r:SetBackdropBorderColor(1, 0.7 + 0.2 * k, 0.2 + 0.3 * k, 1)
    r.glow:SetVertexColor(1, 0.75, 0.25, 0.5 * k)
    if age < HOLD then
        r:SetAlpha(1)
    else
        r:SetAlpha(1 - (age - HOLD) / fade)
    end
end

---------------------------------------------------------------------
-- Anchor (placement)
---------------------------------------------------------------------
local function PlaceAnchor()
    anchor:ClearAllPoints()
    local p = db.point
    if p then anchor:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else anchor:SetPoint("TOP", UIParent, "TOP", 0, -180) end
end

local function BuildAnchor()
    anchor = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    anchor:SetSize(300, 28)
    anchor:SetFrameStrata("HIGH")
    anchor:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    anchor:SetBackdropColor(0.1, 0.12, 0.2, 0.9)
    anchor:SetBackdropBorderColor(0.4, 0.7, 1, 1)
    anchor:SetMovable(true); anchor:EnableMouse(true); anchor:SetClampedToScreen(true)
    anchor:RegisterForDrag("LeftButton")
    anchor:SetScript("OnDragStart", anchor.StartMoving)
    anchor:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.point = { p, rp, x, y }
    end)
    local fs = anchor:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FontPath(), 12, "OUTLINE")
    fs:SetPoint("CENTER"); fs:SetText(T("Drag me to place the indicators"))
    PlaceAnchor()
    anchor:Hide()
end

---------------------------------------------------------------------
-- Emotes
---------------------------------------------------------------------
local function OnEmote(text, sender)
    if type(text) ~= "string" or text == "" then return end
    local me = UnitName("player")
    if sender and (sender == me or sender:match("^([^-]+)") == me) then return end
    if db.directed then
        local low = text:lower()
        local mine = low:find("%f[%a]you%f[%A]") or (me and text:find(me, 1, true))
        if not mine then return end
    end
    Show((text:gsub("%.$", "")))
end

---------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------
local function ToggleConfig()
    if cfg then
        cfg:SetShown(not cfg:IsShown())
        return
    end
    cfg = CreateFrame("Frame", "VisualMotionsConfig", UIParent, "BackdropTemplate")
    cfg:SetSize(320, 250)
    cfg:SetPoint("CENTER", 0, -80)
    cfg:SetFrameStrata("DIALOG")
    cfg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    cfg:SetBackdropColor(0.05, 0.06, 0.09, 0.95)
    cfg:SetBackdropBorderColor(0.2, 0.25, 0.35, 1)
    cfg:SetMovable(true); cfg:EnableMouse(true)
    cfg:RegisterForDrag("LeftButton")
    cfg:SetScript("OnDragStart", cfg.StartMoving)
    cfg:SetScript("OnDragStop", cfg.StopMovingOrSizing)
    cfg:SetScript("OnShow", function() anchor:Show() end)   -- the placement bar is visible while settings are open
    cfg:SetScript("OnHide", function() anchor:Hide() end)
    local title = cfg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -12); title:SetText(T("Visual Motions settings"))
    local close = CreateFrame("Button", nil, cfg, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)

    local function Check(y, label, key)
        local cb = CreateFrame("CheckButton", nil, cfg, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 14, y)
        cb.text = cb.text or cb.Text
        if cb.text then cb.text:SetText(T(label)) end
        cb:SetChecked(db[key] and true or false)
        cb:SetScript("OnClick", function(self) db[key] = self:GetChecked() and true or false end)
    end
    Check(-40, "Only emotes aimed at me", "directed")
    Check(-68, "Play a sound", "sound")

    local fadeText = cfg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fadeText:SetPoint("TOPLEFT", 20, -110)
    local function UpdateFade() fadeText:SetText(T("Fade time: %d s"):format(db.fade)) end
    UpdateFade()
    local function Step(label, x, d)
        local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
        b:SetSize(28, 22); b:SetPoint("TOPLEFT", x, -106); b:SetText(label)
        b:SetScript("OnClick", function() db.fade = math.max(2, math.min(30, db.fade + d)); UpdateFade() end)
    end
    Step("-", 220, -2); Step("+", 252, 2)

    local function Btn(label, x, y, fn)
        local b = CreateFrame("Button", nil, cfg, "UIPanelButtonTemplate")
        b:SetSize(130, 24); b:SetPoint("BOTTOMLEFT", x, y); b:SetText(T(label)); b:SetScript("OnClick", fn)
    end
    Btn("Test", 14, 14, function() Show("Aeris " .. T("waves at you")) end)
    Btn("Reset position", 156, 14, function() db.point = nil; PlaceAnchor() end)
    anchor:Show()
end

---------------------------------------------------------------------
-- Init / events
---------------------------------------------------------------------
local initDone = false
local function Init()
    if initDone then return end
    initDone = true
    VisualMotionsDB = VisualMotionsDB or {}
    db = VisualMotionsDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    BuildAnchor()
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function()
        if #active == 0 then return end
        local now = GetTime()
        for i = #active, 1, -1 do if active[i] then Update(active[i], now) end end
    end)
    if AddonHub then
        AddonHub.Register({
            id = "VisualMotions", name = "Visual Motions",
            icon = "Interface\\Icons\\INV_Misc_Note_01",
            isEnabled = function() return db.on ~= false end,
            setEnabled = function(on) db.on = on and true or false end,
            config = ToggleConfig,
        })
    end
    print(TITLE .. " " .. T("loaded. /vm opens settings, /vm test shows a sample."))
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then Init() end
    elseif event == "PLAYER_LOGIN" then
        Init()
    elseif db and db.on ~= false and event == "CHAT_MSG_TEXT_EMOTE" then
        pcall(OnEmote, a1, a2)
    end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "CHAT_MSG_TEXT_EMOTE" }) do
    pcall(ev.RegisterEvent, ev, e)
end

SLASH_VISUALMOTIONS1 = "/vm"
SlashCmdList["VISUALMOTIONS"] = function(msg)
    if not db then return end
    if (msg or ""):lower():match("^%s*test") then
        Show("Aeris " .. T("waves at you"))
    else
        ToggleConfig()
    end
end
