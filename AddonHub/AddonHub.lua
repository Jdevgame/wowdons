-- AddonHub: ONE minimap button for all of your addons.
-- Other addons register with:
--   if AddonHub then AddonHub.Register({
--       id = "MyAddon", name = "My Addon", icon = "Interface\\AddOns\\MyAddon\\icon",
--       isEnabled = function() return true end,      -- current on/off state
--       setEnabled = function(on) end,               -- called when the checkbox is clicked
--       config = function() end,                     -- optional: shows a gear button
--   }) end
-- If AddonHub is not installed an addon can keep using its own minimap button.
local ADDON = ...
AddonHub = AddonHub or {}

local entries, order = {}, {}
local db, button, panel
local rows = {}
local ROW_H, PANEL_W = 30, 230
local ICON = "Interface\\AddOns\\AddonHub\\icon"

local Refresh

function AddonHub.Register(e)
    if type(e) ~= "table" or type(e.id) ~= "string" then return end
    if not entries[e.id] then order[#order + 1] = e.id end
    entries[e.id] = e
    if panel and panel:IsShown() then Refresh() end
end

local function NewRow(i)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(PANEL_W - 20, ROW_H)
    row:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -34 - (i - 1) * ROW_H)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 0, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWidth(100)

    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(26, 26)
    row.check:SetPoint("RIGHT", -26, 0)

    row.gear = CreateFrame("Button", nil, row)
    row.gear:SetSize(18, 18)
    row.gear:SetPoint("RIGHT", 0, 0)
    row.gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    row.gear:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton")
    row.gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Configuration")
        GameTooltip:Show()
    end)
    row.gear:SetScript("OnLeave", GameTooltip_Hide)
    return row
end

local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, res = pcall(fn, ...)
    if ok then return res end
end

Refresh = function()
    if not panel then return end
    for i, id in ipairs(order) do
        local e = entries[id]
        local row = rows[i] or NewRow(i)
        rows[i] = row
        row.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(e.name or id)
        local on = Safe(e.isEnabled) and true or false
        row.check:SetChecked(on)
        row.name:SetTextColor(on and 1 or 0.5, on and 0.82 or 0.5, on and 0 or 0.5)
        row.check:SetScript("OnClick", function(self)
            Safe(e.setEnabled, self:GetChecked() and true or false)
            Refresh()
        end)
        if e.config then
            row.gear:Show()
            row.gear:SetScript("OnClick", function() panel:Hide(); Safe(e.config) end)
        else
            row.gear:Hide()
        end
        row:Show()
    end
    for i = #order + 1, #rows do rows[i]:Hide() end
    panel:SetSize(PANEL_W, 44 + math.max(#order, 1) * ROW_H)
    panel.empty:SetShown(#order == 0)
end

local function CreatePanel()
    panel = CreateFrame("Frame", "AddonHubPanel", UIParent, "BackdropTemplate")
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    if panel.SetBackdrop then
        panel:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
    end
    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.title:SetPoint("TOP", 0, -10)
    panel.title:SetText("Addons")
    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.empty:SetPoint("TOP", 0, -40)
    panel.empty:SetText("No addons registered")
    panel:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AddonHubPanel") end
    panel:SetScript("OnShow", Refresh)
end

local function PlaceButton()
    local a = math.rad(db.angle or 225)
    local r = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function TogglePanel()
    if panel:IsShown() then
        panel:Hide()
    else
        panel:ClearAllPoints()
        panel:SetPoint("TOPRIGHT", button, "BOTTOMLEFT", 8, 4)
        panel:Show()
    end
end

local function CreateButton()
    button = CreateFrame("Button", "AddonHubMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture(ICON)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", TogglePanel)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Addons")
        GameTooltip:AddLine("Click: turn addons on/off, open their settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this icon", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local s = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            db.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
            PlaceButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    PlaceButton()
    button:SetShown(not db.hidden)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    AddonHubDB = AddonHubDB or {}
    db = AddonHubDB
    CreatePanel()
    CreateButton()
end)

SLASH_ADDONHUB1 = "/ahub"
SlashCmdList["ADDONHUB"] = function(msg)
    if not db then return end
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "hide" then db.hidden = true; button:Hide()
    elseif msg == "show" then db.hidden = false; button:Show()
    else TogglePanel() end
end
