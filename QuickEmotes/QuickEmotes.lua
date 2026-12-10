-- Quick Emotes: up to 9 on-screen macro buttons (3x3), configured from a minimap button.
local ADDON_NAME = ...

local MAX_SLOTS  = 9
local COLS       = 3
local BTN_W, BTN_H = 90, 24
local PAD, EDGE  = 4, 6
local TITLE_H    = 14
local MACRO_MAX  = 1023

local DEFAULTS = {
  shown = true,
  locked = false,
  minimap = { hide = false, angle = 215 },
  point = nil,
  accentOn = true,
  accents = {},   -- per-race custom phrase lists (raceFile -> { templates })
  slots = {
    { name = "Thanks", macro = "/wave\n/say Thank you!" },
  },
}

local db
local panel, panelTitle, mmButton, config
local buttons = {}
local pendingApply = false

local function Print(msg)
  print("|cff33ff99Quick Emotes|r: " .. msg)
end

local function CopyTable(t)
  local r = {}
  for k, v in pairs(t) do r[k] = (type(v) == "table") and CopyTable(v) or v end
  return r
end

local function IsActive(s)
  return s and s.name and s.name ~= "" and s.macro and s.macro ~= ""
end

---------------------------------------------------------------------------
-- Racial accents for /say lines
-- Templates: {m} = your message without ending punctuation, {p} = that punctuation.
---------------------------------------------------------------------------
local RACE_ACCENTS = {
  Troll    = { "{m}, mon{p}", "{m}, man{p}", "Hey mon, {m}{p}", "{m}{p} Stay away from da voodoo." },
  Orc      = { "{m}{p} Lok'tar!", "Zug zug. {m}{p}", "{m}{p} For the Horde!" },
  Tauren   = { "{m}, friend{p}", "{m}{p} Walk with the Earth Mother.", "{m}{p} May the winds guide you." },
  Scourge  = { "{m}, mortal{p}", "{m}{p} The Dark Lady watches.", "{m}{p} Hehehe..." },
  Human    = { "{m}, friend{p}", "{m}{p} Light be with you." },
  Dwarf    = { "Aye, {m}{p}", "{m}, lad{p}", "{m}{p} By Bronzebeard's beard!" },
  NightElf = { "{m}{p} Elune-adore.", "Ishnu-alah. {m}{p}" },
  Gnome    = { "{m}, pal{p}", "{m}{p} Tinker on!" },
  BloodElf = { "{m}{p} Bal'a dash.", "{m}, darling{p}" },
  Goblin   = { "{m}, pal{p}", "{m}{p} Time is money!" },
}

local SAY_CMDS = { ["/s"] = true, ["/say"] = true }

local function PlayerRace()
  local name, file = UnitRace("player")
  return file or "Unknown", name or "Unknown"
end

local function GetTemplates()
  local race = PlayerRace()
  local custom = db.accents and db.accents[race]
  if custom and #custom > 0 then return custom end
  return RACE_ACCENTS[race]
end

local function Accentize(text)
  local tpls = GetTemplates()
  if not tpls or #tpls == 0 then return text end
  local m, p = text:match("^(.-)([%.!%?]*)$")
  local t = tpls[math.random(#tpls)]
  -- "Hey mon, Hello" -> "Hey mon, hello" (but keep "I")
  if t:sub(1, 3) ~= "{m}" and not m:find("^I[%s']") then
    m = m:sub(1, 1):lower() .. m:sub(2)
  end
  return (t:gsub("{m}", function() return m end):gsub("{p}", function() return p end))
end

-- Rewrites "/s ..." and "/say ..." lines of a macro; everything else is left as is.
local function BuildMacro(macro)
  if not db.accentOn then return macro end
  local out = {}
  for raw in (macro .. "\n"):gmatch("(.-)\r?\n") do
    local line = raw
    local cmd, msg = line:match("^%s*(/%a+)%s+(.-)%s*$")
    if cmd and SAY_CMDS[cmd:lower()] and msg ~= "" and not msg:find("^%[") then
      line = cmd .. " " .. Accentize(msg)
    end
    out[#out + 1] = line
  end
  return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- On-screen panel
---------------------------------------------------------------------------
local function SavePosition()
  local p, _, rp, x, y = panel:GetPoint()
  db.point = { p, rp, x, y }
end

local function RestorePosition()
  panel:ClearAllPoints()
  if db.point then
    panel:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
  else
    panel:SetPoint("CENTER", UIParent, "CENTER", 0, -220)
  end
end

local function ApplyButtons()
  if InCombatLockdown() then
    pendingApply = true
    Print("In combat - buttons will update when combat ends.")
    return
  end
  pendingApply = false

  local active = {}
  for i = 1, MAX_SLOTS do
    local s = db.slots[i]
    if IsActive(s) then active[#active + 1] = s end
  end

  local titleH = db.locked and 0 or TITLE_H
  panelTitle:SetShown(not db.locked)

  for i = 1, MAX_SLOTS do
    local b, s = buttons[i], active[i]
    if s then
      local col = (i - 1) % COLS
      local row = math.floor((i - 1) / COLS)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", panel, "TOPLEFT",
        EDGE + col * (BTN_W + PAD), -(EDGE + titleH + row * (BTN_H + PAD)))
      b:SetText(s.name)
      b:SetAttribute("type", "macro")
      b:SetAttribute("macrotext", BuildMacro(s.macro))
      b.slot = s
      b:Show()
    else
      b:Hide()
      b:SetAttribute("macrotext", nil)
      b.slot = nil
    end
  end

  local n = #active
  if n == 0 then
    panel:Hide()
    return
  end
  local cols = math.min(COLS, n)
  local rows = math.ceil(n / COLS)
  panel:SetSize(cols * BTN_W + (cols - 1) * PAD + 2 * EDGE,
                rows * BTN_H + (rows - 1) * PAD + 2 * EDGE + titleH)
  panel:SetShown(db.shown)
end

local function CreatePanel()
  panel = CreateFrame("Frame", "QuickEmotesPanel", UIParent, "BackdropTemplate")
  panel:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  panel:SetBackdropColor(0, 0, 0, 0.55)
  panel:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.8)
  panel:SetClampedToScreen(true)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function(self)
    if not db.locked and not InCombatLockdown() then self:StartMoving() end
  end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)

  panelTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  panelTitle:SetPoint("TOP", panel, "TOP", 0, -EDGE + 1)
  panelTitle:SetText("Quick Emotes (drag me)")

  for i = 1, MAX_SLOTS do
    local b = CreateFrame("Button", "QuickEmotesButton" .. i, panel,
      "SecureActionButtonTemplate, UIPanelButtonTemplate")
    b:SetSize(BTN_W, BTN_H)
    -- Secure action buttons fire on up or down depending on the ActionButtonUseKeyDown CVar.
    b:RegisterForClicks("AnyUp", "AnyDown")
    local fs = b:GetFontString()
    if fs then
      fs:SetWidth(BTN_W - 10)
      fs:SetWordWrap(false)
    end
    -- Re-roll the racial phrase on every click (attributes can't change in combat,
    -- so in combat the last rolled phrase is reused).
    b:SetScript("PreClick", function(self)
      if self.slot and db.accentOn and not InCombatLockdown() then
        self:SetAttribute("macrotext", BuildMacro(self.slot.macro))
      end
    end)
    b:SetScript("OnEnter", function(self)
      if not self.slot then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.slot.name, 1, 1, 1)
      GameTooltip:AddLine(self.slot.macro, 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:Hide()
    buttons[i] = b
  end

  RestorePosition()
end

---------------------------------------------------------------------------
-- Config window
---------------------------------------------------------------------------
local ROW_H = 48
local ACCENT_Y = -66 - MAX_SLOTS * ROW_H - 8

local function CreateMacroBox(parent, width, height)
  -- Prefer Blizzard's scrolling input template; fall back to a plain box if unavailable.
  local ok, sf = pcall(CreateFrame, "ScrollFrame", nil, parent, "InputScrollFrameTemplate")
  if ok and sf and sf.EditBox then
    sf:SetSize(width, height)
    local eb = sf.EditBox
    eb:SetWidth(width - 18)
    eb:SetMaxLetters(MACRO_MAX)
    eb:SetFontObject("ChatFontNormal")
    if sf.CharCount then sf.CharCount:Hide() end
    return sf, eb
  end

  local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  holder:SetSize(width, height)
  holder:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  holder:SetBackdropColor(0, 0, 0, 0.6)
  local eb = CreateFrame("EditBox", nil, holder)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject("ChatFontNormal")
  eb:SetMaxLetters(MACRO_MAX)
  eb:SetPoint("TOPLEFT", 5, -4)
  eb:SetPoint("BOTTOMRIGHT", -5, 4)
  eb:SetScript("OnEscapePressed", eb.ClearFocus)
  holder:EnableMouse(true)
  holder:SetScript("OnMouseDown", function() eb:SetFocus() end)
  return holder, eb
end

local function LoadConfigFields()
  for i = 1, MAX_SLOTS do
    local s = db.slots[i] or {}
    config.rows[i].name:SetText(s.name or "")
    config.rows[i].macro:SetText(s.macro or "")
  end
  config.lock:SetChecked(db.locked)

  local race, raceName = PlayerRace()
  config.accentOn:SetChecked(db.accentOn)
  config.accentRace:SetText("Your race: " .. raceName)
  config.accentBox:SetText(table.concat(GetTemplates() or {}, "\n"))
  config.accentDefaults:SetScript("OnClick", function()
    config.accentBox:SetText(table.concat(RACE_ACCENTS[race] or {}, "\n"))
  end)
end

local function SaveConfigFields()
  for i = 1, MAX_SLOTS do
    local name = strtrim(config.rows[i].name:GetText() or "")
    local macro = strtrim(config.rows[i].macro:GetText() or "")
    db.slots[i] = { name = name, macro = macro }
  end
  db.locked = config.lock:GetChecked() and true or false

  db.accentOn = config.accentOn:GetChecked() and true or false
  local lines = {}
  for raw in ((config.accentBox:GetText() or "") .. "\n"):gmatch("(.-)\r?\n") do
    local line = strtrim(raw)
    if line ~= "" then lines[#lines + 1] = line end
  end
  db.accents[PlayerRace()] = (#lines > 0) and lines or nil

  ApplyButtons()
  local n = 0
  for i = 1, MAX_SLOTS do if IsActive(db.slots[i]) then n = n + 1 end end
  Print(("Saved. %d button(s) active."):format(n))
end

local function CreateConfig()
  config = CreateFrame("Frame", "QuickEmotesConfig", UIParent, "BackdropTemplate")
  config:SetSize(560, 70 + MAX_SLOTS * ROW_H + 140)
  config:SetPoint("CENTER")
  config:SetFrameStrata("DIALOG")
  config:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  config:SetMovable(true)
  config:EnableMouse(true)
  config:RegisterForDrag("LeftButton")
  config:SetScript("OnDragStart", config.StartMoving)
  config:SetScript("OnDragStop", config.StopMovingOrSizing)
  config:SetClampedToScreen(true)
  config:Hide()
  tinsert(UISpecialFrames, "QuickEmotesConfig") -- Esc closes it

  local title = config:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  title:SetPoint("TOP", 0, -18)
  title:SetText("Quick Emotes")

  local close = CreateFrame("Button", nil, config, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  local hName = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hName:SetPoint("TOPLEFT", 48, -46)
  hName:SetText("Name")
  local hMacro = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hMacro:SetPoint("TOPLEFT", 196, -46)
  hMacro:SetText("Macro  (e.g. /wave  then  /say Thank you!)")

  config.rows = {}
  for i = 1, MAX_SLOTS do
    local y = -66 - (i - 1) * ROW_H

    local num = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    num:SetPoint("TOPLEFT", 24, y - 4)
    num:SetText(i .. ".")

    local name = CreateFrame("EditBox", nil, config, "InputBoxTemplate")
    name:SetSize(130, 20)
    name:SetPoint("TOPLEFT", 50, y)
    name:SetAutoFocus(false)
    name:SetMaxLetters(24)
    name:SetScript("OnEscapePressed", name.ClearFocus)
    name:SetScript("OnEnterPressed", name.ClearFocus)

    local box, macro = CreateMacroBox(config, 330, ROW_H - 8)
    box:SetPoint("TOPLEFT", 196, y + 2)

    name:SetScript("OnTabPressed", function() macro:SetFocus() end)

    local clear = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
    clear:SetSize(22, 20)
    clear:SetPoint("TOPLEFT", 50, y - 24)
    clear:SetText("x")
    clear:SetScript("OnClick", function()
      name:SetText("")
      macro:SetText("")
    end)
    clear:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Clear this slot")
      GameTooltip:Show()
    end)
    clear:SetScript("OnLeave", GameTooltip_Hide)

    config.rows[i] = { name = name, macro = macro }
  end

  -- Racial accent section
  local accOn = CreateFrame("CheckButton", nil, config, "UICheckButtonTemplate")
  accOn:SetSize(24, 24)
  accOn:SetPoint("TOPLEFT", 20, ACCENT_Y)
  local accText = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  accText:SetPoint("LEFT", accOn, "RIGHT", 2, 0)
  accText:SetText("Racial accent on /say")
  config.accentOn = accOn

  local accRace = config:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  accRace:SetPoint("TOPLEFT", 24, ACCENT_Y - 28)
  config.accentRace = accRace

  local accHint = config:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  accHint:SetPoint("TOPLEFT", 24, ACCENT_Y - 42)
  accHint:SetWidth(165)
  accHint:SetJustifyH("LEFT")
  accHint:SetText("One phrase per line. {m} = your text, {p} = its ! ? . ending. Picked at random.")

  local accBox, accEB = CreateMacroBox(config, 330, 70)
  accBox:SetPoint("TOPLEFT", 196, ACCENT_Y + 2)
  config.accentBox = accEB

  local accDef = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  accDef:SetSize(70, 20)
  accDef:SetPoint("TOPRIGHT", accBox, "BOTTOMRIGHT", 0, -2)
  accDef:SetText("Defaults")
  config.accentDefaults = accDef

  local lock = CreateFrame("CheckButton", nil, config, "UICheckButtonTemplate")
  lock:SetSize(24, 24)
  lock:SetPoint("BOTTOMLEFT", 20, 18)
  local lockText = config:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  lockText:SetPoint("LEFT", lock, "RIGHT", 2, 0)
  lockText:SetText("Lock panel position")
  config.lock = lock

  local saveBtn = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  saveBtn:SetSize(100, 24)
  saveBtn:SetPoint("BOTTOMRIGHT", -126, 18)
  saveBtn:SetText("Save")
  saveBtn:SetScript("OnClick", SaveConfigFields)

  local closeBtn = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  closeBtn:SetSize(100, 24)
  closeBtn:SetPoint("BOTTOMRIGHT", -20, 18)
  closeBtn:SetText("Save & Close")
  closeBtn:SetScript("OnClick", function()
    SaveConfigFields()
    config:Hide()
  end)

  config:SetScript("OnShow", LoadConfigFields)
end

local function ToggleConfig()
  if config:IsShown() then config:Hide() else config:Show() end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local function UpdateMinimapPosition()
  local a = math.rad(db.minimap.angle)
  local r = (Minimap:GetWidth() / 2) + 10
  mmButton:ClearAllPoints()
  mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function CreateMinimapButton()
  mmButton = CreateFrame("Button", "QuickEmotesMinimapButton", Minimap)
  mmButton:SetSize(31, 31)
  mmButton:SetFrameStrata("MEDIUM")
  mmButton:SetFrameLevel(8)
  mmButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = mmButton:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetPoint("TOPLEFT", 7, -5)

  local icon = mmButton:CreateTexture(nil, "ARTWORK")
  icon:SetSize(21, 21)
  icon:SetTexture("Interface\\AddOns\\QuickEmotes\\icon")
  icon:SetPoint("TOPLEFT", 5, -4)

  local border = mmButton:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")

  mmButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mmButton:RegisterForDrag("LeftButton")
  mmButton:SetScript("OnClick", function(_, btn)
    if btn == "RightButton" then
      if InCombatLockdown() then Print("Can't toggle the panel in combat.") return end
      db.shown = not db.shown
      ApplyButtons()
    else
      ToggleConfig()
    end
  end)
  mmButton:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      db.minimap.angle = math.deg(math.atan2(py / s - my, px / s - mx))
      UpdateMinimapPosition()
    end)
  end)
  mmButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  mmButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Quick Emotes", 1, 1, 1)
    GameTooltip:AddLine("Left-click: configure buttons", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: show/hide panel", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Drag: move this icon", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  mmButton:SetScript("OnLeave", GameTooltip_Hide)

  UpdateMinimapPosition()
  mmButton:SetShown(not db.minimap.hide)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_QUICKEMOTES1 = "/qe"
SLASH_QUICKEMOTES2 = "/quickemotes"
SlashCmdList.QUICKEMOTES = function(msg)
  local cmd = strtrim(msg or ""):lower()
  if cmd == "" or cmd == "config" then
    ToggleConfig()
  elseif cmd == "show" or cmd == "hide" then
    if InCombatLockdown() then Print("Not in combat.") return end
    db.shown = (cmd == "show")
    ApplyButtons()
  elseif cmd == "lock" or cmd == "unlock" then
    if InCombatLockdown() then Print("Not in combat.") return end
    db.locked = (cmd == "lock")
    ApplyButtons()
    Print("Panel " .. cmd .. "ed.")
  elseif cmd == "reset" then
    if InCombatLockdown() then Print("Not in combat.") return end
    db.point = nil
    RestorePosition()
    Print("Panel position reset.")
  elseif cmd == "minimap" then
    db.minimap.hide = not db.minimap.hide
    mmButton:SetShown(not db.minimap.hide)
    Print("Minimap icon " .. (db.minimap.hide and "hidden" or "shown") .. ".")
  else
    Print("/qe - open config | /qe show | hide | lock | unlock | reset | minimap")
  end
end

---------------------------------------------------------------------------
-- Init
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    self:UnregisterEvent("ADDON_LOADED")
    QuickEmotesDB = QuickEmotesDB or CopyTable(DEFAULTS)
    db = QuickEmotesDB
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then db[k] = (type(v) == "table") and CopyTable(v) or v end
    end
    db.minimap.angle = db.minimap.angle or DEFAULTS.minimap.angle

    CreatePanel()
    CreateConfig()
    if AddonHub then
      -- one shared minimap button: show/hide the panel and open the config from there
      AddonHub.Register({
        id = "QuickEmotes", name = "Quick Emotes",
        icon = "Interface\\AddOns\\QuickEmotes\\icon",
        isEnabled = function() return db.shown end,
        setEnabled = function(on)
          if InCombatLockdown() then Print("Not in combat.") return end
          db.shown = on
          ApplyButtons()
        end,
        config = ToggleConfig,
      })
    else
      CreateMinimapButton()
    end
    ApplyButtons()
  elseif event == "PLAYER_REGEN_ENABLED" and pendingApply then
    ApplyButtons()
  end
end)
