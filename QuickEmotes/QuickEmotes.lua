-- Quick Emotes: up to 9 on-screen macro buttons (3x3), configured from a minimap button.
local ADDON_NAME = ...

local MAX_SLOTS  = 9
local COLS       = 3
local BTN_W, BTN_H = 106, 28
local PAD, EDGE  = 5, 7
local TITLE_H    = 22
local FLAT = "Interface\\Buttons\\WHITE8X8"
-- one accent colour per button slot
local ACCENTS = {
  { 0.30, 0.65, 1.00 }, { 0.35, 0.85, 0.45 }, { 0.95, 0.75, 0.25 },
  { 0.90, 0.40, 0.60 }, { 0.65, 0.50, 0.95 }, { 0.30, 0.85, 0.80 },
  { 0.95, 0.55, 0.25 }, { 0.55, 0.80, 0.95 }, { 0.85, 0.35, 0.35 },
}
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

local T = AddonLang.New({ ru = {
    ["In combat - buttons will update when combat ends."] = "В бою - кнопки обновятся после боя.",
    ["Random Emotion: a new fitting emote each click"] = "Random Emotion: новый подходящий эмоут при каждом клике",
    ["Your race: "] = "Ваша раса: ",
    ["Saved. %d button(s) active."] = "Сохранено. Активных кнопок: %d.",
    ["Name"] = "Название",
    ["Macro  (e.g. /wave  then  /say Thank you!)"] = "Макрос  (например /wave  затем  /say Спасибо!)",
    ["Clear this slot"] = "Очистить слот",
    ["Random Emotion"] = "Random Emotion",
    ["Adds a fitting emote (e.g. a wave for \"hi\") that is picked anew on every click."] = "Добавляет подходящий эмоут (например, помахать на «привет»), выбираемый заново при каждом клике.",
    ["Racial accent on /say"] = "Расовый акцент в /say",
    ["One phrase per line. {m} = your text, {p} = its ! ? . ending. Picked at random."] = "Одна фраза в строке. {m} = ваш текст, {p} = его окончание ! ? . Выбирается случайно.",
    ["Defaults"] = "По умолчанию",
    ["Lock panel position"] = "Закрепить панель",
    ["Save"] = "Сохранить",
    ["Save & Close"] = "Сохранить и закрыть",
    ["Can't toggle the panel in combat."] = "Нельзя переключить панель в бою.",
    ["Left-click: configure buttons"] = "Левый клик: настройка кнопок",
    ["Right-click: show/hide panel"] = "Правый клик: показать/скрыть панель",
    ["Drag: move this icon"] = "Перетащите, чтобы сдвинуть значок",
    ["Not in combat."] = "Только вне боя.",
    ["Panel position reset."] = "Положение панели сброшено.",
    ["Minimap icon "] = "Значок у миникарты: ",
    ["/qe - open config | /qe show | hide | lock | unlock | reset | minimap"] = "/qe - настройки | /qe show | hide | lock | unlock | reset | minimap",
    ["hidden"] = "скрыт",
    ["shown"] = "показан",
    ["This slot already has an emote (%s).\nRandom Emotion picks a different fitting emote on every click and would REPLACE yours.\n\nOverride it?"] = "В этом слоте уже есть эмоут (%s).\nRandom Emotion выбирает другой подходящий эмоут при каждом клике и ЗАМЕНИТ ваш.\n\nПерезаписать?",
    ["Panel locked."] = "Панель закреплена.",
    ["Panel unlocked."] = "Панель откреплена.",
} })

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

---------------------------------------------------------------------------
-- Random Emotion: a fitting emote is picked from the meaning of the text on every click
---------------------------------------------------------------------------
local CHAT_CMDS = {
  "/s", "/say", "/y", "/yell", "/p", "/party", "/g", "/guild", "/raid", "/ra", "/i", "/instance",
  "/o", "/officer", "/w", "/whisper", "/r", "/reply", "/t", "/tell",
}

local emoteSet
local function EmoteSet()
  if emoteSet then return emoteSet end
  emoteSet = {}
  -- every slash command the game knows for emotes (EMOTE12_CMD1 = "/wave", ...)
  for i = 1, 1000 do
    for j = 1, 6 do
      local c = _G["EMOTE" .. i .. "_CMD" .. j]
      if type(c) == "string" then emoteSet[c:lower()] = true end
    end
  end
  for _, c in ipairs(CHAT_CMDS) do emoteSet[c] = nil end
  return emoteSet
end

local function IsEmoteCmd(cmd)
  cmd = cmd:lower()
  return cmd == "/e" or cmd == "/emote" or cmd == "/me" or EmoteSet()[cmd] == true
end

-- first emote command found in a macro text, or nil
local function FindEmote(text)
  for raw in ((text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local cmd = raw:match("^%s*(/%S+)")
    if cmd and IsEmoteCmd(cmd) then return cmd end
  end
end

local function StripEmotes(text)
  local kept = {}
  for raw in ((text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local cmd = raw:match("^%s*(/%S+)")
    if not (cmd and IsEmoteCmd(cmd)) then kept[#kept + 1] = raw end
  end
  while #kept > 0 and kept[#kept] == "" do kept[#kept] = nil end
  return table.concat(kept, "\n")
end

-- keyword rules, first match wins; candidates are filtered against the game's real emote list
local EMOTE_RULES = {
  { { "thank", "thanks", "thx", "ty", "cheers", "grateful" }, { "thank", "bow", "smile", "salute" } },
  { { "welcome", "np", "no problem", "anytime" }, { "welcome", "bow", "smile", "nod" } },
  { { "sorry", "apologize", "apologies", "my bad", "oops", "pardon" }, { "sorry", "shrug", "cringe", "bow" } },
  { { "bye", "goodbye", "farewell", "see you", "see ya", "cya", "later", "gtg", "good night", "gn" }, { "bye", "wave", "salute", "bow" } },
  { { "hi", "hello", "hey", "heya", "greetings", "howdy", "yo", "sup", "good morning", "good evening", "hail", "well met" }, { "wave", "hello", "greet", "salute", "bow" } },
  { { "congrats", "congratulations", "gj", "good job", "well done", "nice", "great", "awesome", "grats", "bravo" }, { "cheer", "clap", "applaud", "bow", "salute" } },
  { { "lol", "haha", "hehe", "funny", "joke", "lmao", "rofl" }, { "laugh", "lol", "chuckle", "giggle", "cackle" } },
  { { "heal", "healer", "healme" }, { "healme", "beg", "point" } },
  { { "mana", "oom", "drink" }, { "oom", "thirsty", "drink" } },
  { { "please", "plz", "pls", "help", "mercy" }, { "beg", "plead", "cower" } },
  { { "run", "flee", "retreat", "danger", "careful", "watch out", "behind you" }, { "flee", "cower", "point", "fear" } },
  { { "attack", "charge", "fight", "pull", "ready", "go", "lets go", "let's go", "战" }, { "charge", "roar", "flex", "cheer" } },
  { { "follow", "come", "over here", "this way" }, { "beckon", "follow", "point", "wave" } },
  { { "wait", "stop", "hold", "hold on", "one moment", "brb" }, { "stop", "wait", "point", "bow" } },
  { { "love", "kiss", "darling", "sweetheart", "cutie", "<3" }, { "flirt", "kiss", "blush", "love" } },
  { { "sleep", "tired", "night", "bed", "yawn" }, { "sleep", "yawn" } },
  { { "hungry", "food", "eat", "dinner", "lunch" }, { "hungry", "eat", "chew" } },
  { { "sad", "cry", "miss you", "alone" }, { "cry", "sigh", "sob" } },
  { { "angry", "mad", "damn", "stupid", "idiot", "annoying" }, { "angry", "glare", "growl", "rude" } },
  { { "yes", "yeah", "yep", "ok", "okay", "sure", "agreed", "alright", "right" }, { "nod", "yes", "thumbsup", "smile" } },
  { { "no", "nope", "never", "disagree", "refuse" }, { "no", "shake", "frown" } },
  { { "what", "why", "how", "who", "where", "huh", "confused", "?" }, { "puzzled", "shrug", "confused", "ponder" } },
  { { "dance", "party", "celebrate", "victory", "win", "won" }, { "dance", "cheer", "victory", "clap" } },
}
local DEFAULT_EMOTES = { "smile", "nod", "wave", "grin", "bow" }

local EMOTE_WORDS_RU = {
  { "спасиб", "благодар", "спс|", "сенкс" },
  { "не за что", "обращайся", "рад помочь" },
  { "извин", "прости", "сорри", "упс", "мой косяк" },
  { "пока|", "до свидан", "прощай", "до встречи", "увидимся", "удачи", "спокойной ночи", "спок|", "гудбай" },
  { "привет", "здравств", "здорово", "здарова", "хай|", "приветств", "добрый день", "доброе утро", "добрый вечер", "салют", "хеллоу", "ку|" },
  { "поздравл", "молодец", "молодцы", "отлично", "круто", "класс|", "супер", "браво", "гг|" },
  { "ахах", "хаха", "хех", "лол|", "смешн", "ржу", "шутк", "кек|" },
  { "хил|", "лечи", "лечен", "исцел", "лекар" },
  { "мана|", "маны|", "ману|", "пить|", "питьё" },
  { "пожалуйст", "плиз", "пжл|", "помоги", "помощь" },
  { "бегите", "беги|", "бежим", "отступ", "опасн", "осторожн", "сзади", "назад|" },
  { "атак", "в бой", "погнали", "вперёд", "вперед|", "бей|", "готов" },
  { "за мной", "следуй", "идите", "идём", "идем|", "сюда|" },
  { "подожд", "стоп|", "ждите", "жди|", "минутк", "секунд", "сек|", "брб|" },
  { "люблю", "любов", "целую", "поцел", "сладк", "солнышк" },
  { "спать", "сплю", "сон|", "устал" },
  { "голод", "есть хочу", "еда|", "обед", "ужин", "кушать" },
  { "груст", "плак", "скучаю", "одинок", "печаль" },
  { "злой", "злю", "бесит", "дурак", "идиот", "тупой", "раздража" },
  { "да|", "ага|", "угу|", "ок|", "окей", "хорошо", "ладно", "согласен", "конечно" },
  { "нет|", "неа|", "никогда", "не согласен", "отказ" },
  { "что|", "почему", "как|", "кто|", "где|", "зачем", "когда|", "куда|", "непонятно" },
  { "танц", "пляс", "вечеринк", "праздн", "победа", "победил", "выиграл", "ура|" },
}
for i, ws in ipairs(EMOTE_WORDS_RU) do
  if EMOTE_RULES[i] then for _, w in ipairs(ws) do table.insert(EMOTE_RULES[i][1], w) end end
end

-- Cyrillic-aware lowercase (string.lower only handles ASCII); UTF-8 two-byte letters
local function LowerRu(str)
  str = str:lower()
  str = str:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)  -- А-П
  str = str:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)  -- Р-Я
  str = str:gsub("\208\129", "\209\145")                                                   -- Ё
  return str
end

local function HasWord(text, word)
  if word == "?" or word == "<3" then return text:find(word, 1, true) ~= nil end
  if word:find("[\128-\255]") or word:find("|", 1, true) then
    -- Russian stems: match from a word start; a trailing "|" demands the word ends there too
    local exact = word:sub(-1) == "|"
    if exact then word = word:sub(1, -2) end
    local init = 1
    while true do
      local a, b = text:find(word, init, true)
      if not a then return false end
      local before = a > 1 and text:sub(a - 1, a - 1) or " "
      local after = text:sub(b + 1, b + 1)
      local startOk = not before:find("[%w\128-\255]")
      local endOk = (not exact) or after == "" or not after:find("[%w\128-\255]")
      if startOk and endOk then return true end
      init = a + 1
    end
  end
  return text:find("%f[%w]" .. word:gsub("[%-%.%+%[%]%(%)%$%^%%%?%*]", "%%%0") .. "%f[%W]") ~= nil
end

local lastEmote = {}
local function PickEmote(msg, slot)
  local valid = EmoteSet()
  local text = " " .. LowerRu(msg or "") .. " "
  local candidates
  for _, rule in ipairs(EMOTE_RULES) do
    for _, w in ipairs(rule[1]) do
      if HasWord(text, w) then candidates = rule[2]; break end
    end
    if candidates then break end
  end
  local pool = {}
  for _, e in ipairs(candidates or DEFAULT_EMOTES) do
    if valid["/" .. e] then pool[#pool + 1] = e end
  end
  if #pool == 0 and candidates then
    for _, e in ipairs(DEFAULT_EMOTES) do if valid["/" .. e] then pool[#pool + 1] = e end end
  end
  if #pool == 0 then return nil end
  local pick = pool[math.random(#pool)]
  if #pool > 1 and pick == lastEmote[slot] then -- avoid repeating the same emote twice in a row
    pick = pool[(table.concat(pool, ","):find(pick, 1, true) or 1) % #pool + 1]
  end
  lastEmote[slot] = pick
  return pick
end

local function ApplyRandomEmote(macro, slot)
  local kept, msgs = {}, {}
  for raw in ((macro or "") .. "\n"):gmatch("(.-)\r?\n") do
    local cmd, msg = raw:match("^%s*(/%S+)%s*(.-)%s*$")
    if cmd and IsEmoteCmd(cmd) then
      -- the user's own emote is replaced
    else
      kept[#kept + 1] = raw
      if cmd and msg and msg ~= "" then msgs[#msgs + 1] = msg end
    end
  end
  while #kept > 0 and kept[#kept] == "" do kept[#kept] = nil end
  local e = PickEmote(table.concat(msgs, " ") .. " " .. (slot.name or ""), slot)
  if e then table.insert(kept, 1, "/" .. e) end
  return table.concat(kept, "\n")
end

-- Rewrites "/s ..." and "/say ..." lines of a macro; everything else is left as is.
local function BuildMacro(macro, slot)
  if slot and slot.random then macro = ApplyRandomEmote(macro, slot) end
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
    Print(T("In combat - buttons will update when combat ends."))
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
  panel.logo:SetShown(not db.locked)

  for i = 1, MAX_SLOTS do
    local b, s = buttons[i], active[i]
    if s then
      local col = (i - 1) % COLS
      local row = math.floor((i - 1) / COLS)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", panel, "TOPLEFT",
        EDGE + col * (BTN_W + PAD), -(EDGE + titleH + row * (BTN_H + PAD)))
      b.label:SetText(s.name)
      local ac = ACCENTS[(i - 1) % #ACCENTS + 1]
      b.stripe:SetColorTexture(ac[1], ac[2], ac[3], 1)
      b.glow:SetColorTexture(ac[1], ac[2], ac[3], 0.10)
      b.dot:SetShown(s.random and true or false)
      b:SetAttribute("type", "macro")
      b:SetAttribute("macrotext", BuildMacro(s.macro, s))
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
  panel:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
  panel:SetBackdropColor(0.04, 0.05, 0.08, 0.90)
  panel:SetBackdropBorderColor(0.30, 0.38, 0.55, 1)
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
  panelTitle:SetPoint("TOPLEFT", panel, "TOPLEFT", EDGE + 20, -EDGE + 1)
  panelTitle:SetText("Quick Emotes")
  panel.logo = panel:CreateTexture(nil, "ARTWORK")
  panel.logo:SetSize(16, 16)
  panel.logo:SetPoint("TOPLEFT", panel, "TOPLEFT", EDGE, -EDGE + 3)
  panel.logo:SetTexture("Interface\\AddOns\\QuickEmotes\\icon")

  for i = 1, MAX_SLOTS do
    local b = CreateFrame("Button", "QuickEmotesButton" .. i, panel, "SecureActionButtonTemplate")
    b:SetSize(BTN_W, BTN_H)
    -- Secure action buttons fire on up or down depending on the ActionButtonUseKeyDown CVar.
    b:RegisterForClicks("AnyUp", "AnyDown")

    -- flat "glass" look: dark base, coloured stripe, soft glow, hover/press feedback
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.11, 0.12, 0.17, 1)
    b.glow = b:CreateTexture(nil, "BORDER")
    b.glow:SetPoint("TOPLEFT", 3, 0)
    b.glow:SetPoint("BOTTOMRIGHT")
    b.stripe = b:CreateTexture(nil, "BORDER")
    b.stripe:SetPoint("TOPLEFT")
    b.stripe:SetPoint("BOTTOMLEFT")
    b.stripe:SetWidth(3)
    b.hover = b:CreateTexture(nil, "HIGHLIGHT")
    b.hover:SetAllPoints()
    b.hover:SetColorTexture(1, 1, 1, 0.10)
    b.dot = b:CreateTexture(nil, "OVERLAY")   -- green dot = Random Emotion is on
    b.dot:SetSize(5, 5)
    b.dot:SetPoint("TOPRIGHT", -3, -3)
    b.dot:SetColorTexture(0.3, 0.95, 0.5, 1)
    b.dot:Hide()
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetPoint("LEFT", 9, 0)
    b.label:SetPoint("RIGHT", -8, 0)
    b.label:SetJustifyH("LEFT")
    b.label:SetWordWrap(false)
    b:HookScript("OnMouseDown", function(self) self.bg:SetColorTexture(0.05, 0.06, 0.09, 1) end)
    b:HookScript("OnMouseUp", function(self) self.bg:SetColorTexture(0.11, 0.12, 0.17, 1) end)
    -- Re-roll the racial phrase on every click (attributes can't change in combat,
    -- so in combat the last rolled phrase is reused).
    b:SetScript("PreClick", function(self)
      if self.slot and (db.accentOn or self.slot.random) and not InCombatLockdown() then
        self:SetAttribute("macrotext", BuildMacro(self.slot.macro, self.slot))
      end
    end)
    b:SetScript("OnEnter", function(self)
      if not self.slot then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.slot.name, 1, 1, 1)
      GameTooltip:AddLine(self.slot.macro, 0.8, 0.8, 0.8, true)
      if self.slot.random then GameTooltip:AddLine(T("Random Emotion: a new fitting emote each click"), 0.3, 0.9, 0.5, true) end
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
    config.rows[i].random:SetChecked(s.random and true or false)
  end
  config.lock:SetChecked(db.locked)

  local race, raceName = PlayerRace()
  config.accentOn:SetChecked(db.accentOn)
  config.accentRace:SetText(T("Your race: ") .. raceName)
  config.accentBox:SetText(table.concat(GetTemplates() or {}, "\n"))
  config.accentDefaults:SetScript("OnClick", function()
    config.accentBox:SetText(table.concat(RACE_ACCENTS[race] or {}, "\n"))
  end)
end

---------------------------------------------------------------------------
-- Random Emotion override question
---------------------------------------------------------------------------
StaticPopupDialogs["QUICKEMOTES_OVERRIDE_EMOTE"] = {
  text = "This slot already has an emote (%s).\nRandom Emotion picks a different fitting emote on every click and would REPLACE yours.\n\nOverride it?",
  button1 = YES,
  button2 = NO,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
  OnAccept = function(self, data)
    data = data or self.data
    if not data then return end
    data.row.macro:SetText(StripEmotes(data.row.macro:GetText()))
    data.row.random:SetChecked(true)
    if data.after then data.after() end
  end,
  OnCancel = function(self, data)
    data = data or self.data
    if not data then return end
    data.row.random:SetChecked(false) -- stays disabled
    if data.after then data.after() end
  end,
}

local function AskOverride(row, after)
  local found = FindEmote(row.macro:GetText())
  if not found then
    if after then after() end
    return
  end
  StaticPopupDialogs["QUICKEMOTES_OVERRIDE_EMOTE"].text = T("This slot already has an emote (%s).\nRandom Emotion picks a different fitting emote on every click and would REPLACE yours.\n\nOverride it?")
  StaticPopup_Show("QUICKEMOTES_OVERRIDE_EMOTE", found, nil, { row = row, after = after })
end

-- Before saving: every slot with Random Emotion on must not also contain a manual emote.
local function ResolveConflicts(i, done)
  if i > MAX_SLOTS then return done() end
  local row = config.rows[i]
  if row.random:GetChecked() and FindEmote(row.macro:GetText()) then
    AskOverride(row, function() ResolveConflicts(i + 1, done) end)
  else
    ResolveConflicts(i + 1, done)
  end
end

local DoSaveConfigFields
local function SaveConfigFields()
  ResolveConflicts(1, DoSaveConfigFields)
end

DoSaveConfigFields = function()
  for i = 1, MAX_SLOTS do
    local name = strtrim(config.rows[i].name:GetText() or "")
    local macro = strtrim(config.rows[i].macro:GetText() or "")
    db.slots[i] = { name = name, macro = macro, random = config.rows[i].random:GetChecked() and true or nil }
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
  Print((T("Saved. %d button(s) active.")):format(n))
end

local function CreateConfig()
  config = CreateFrame("Frame", "QuickEmotesConfig", UIParent, "BackdropTemplate")
  config:SetSize(560, 70 + MAX_SLOTS * ROW_H + 140)
  config:SetPoint("CENTER")
  config:SetFrameStrata("DIALOG")
  config:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
  config:SetBackdropColor(0.05, 0.06, 0.09, 0.97)
  config:SetBackdropBorderColor(0.30, 0.38, 0.55, 1)
  config:SetMovable(true)
  config:EnableMouse(true)
  config:RegisterForDrag("LeftButton")
  config:SetScript("OnDragStart", config.StartMoving)
  config:SetScript("OnDragStop", config.StopMovingOrSizing)
  config:SetClampedToScreen(true)
  config:Hide()
  tinsert(UISpecialFrames, "QuickEmotesConfig") -- Esc closes it

  local title = config:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  title:SetPoint("TOP", 0, -14)
  title:SetText("Quick Emotes")
  local cfgLogo = config:CreateTexture(nil, "ARTWORK")
  cfgLogo:SetSize(26, 26)
  cfgLogo:SetPoint("RIGHT", title, "LEFT", -8, 0)
  cfgLogo:SetTexture("Interface\\AddOns\\QuickEmotes\\icon")
  local cfgLine = config:CreateTexture(nil, "ARTWORK")
  cfgLine:SetPoint("TOPLEFT", 12, -42)
  cfgLine:SetPoint("TOPRIGHT", -12, -42)
  cfgLine:SetHeight(1)
  cfgLine:SetColorTexture(0.30, 0.38, 0.55, 0.8)

  local close = CreateFrame("Button", nil, config, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  local hName = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hName:SetPoint("TOPLEFT", 48, -46)
  hName:SetText(T("Name"))
  local hMacro = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hMacro:SetPoint("TOPLEFT", 196, -46)
  hMacro:SetText(T("Macro  (e.g. /wave  then  /say Thank you!)"))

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
      GameTooltip:SetText(T("Clear this slot"))
      GameTooltip:Show()
    end)
    clear:SetScript("OnLeave", GameTooltip_Hide)

    local random = CreateFrame("CheckButton", nil, config, "UICheckButtonTemplate")
    random:SetSize(22, 22)
    random:SetPoint("TOPLEFT", 76, y - 22)
    local randomText = config:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    randomText:SetPoint("LEFT", random, "RIGHT", 0, 0)
    randomText:SetText(T("Random Emotion"))
    local row = { name = name, macro = macro, random = random }
    random:SetScript("OnClick", function(self)
      if self:GetChecked() then
        -- an emote the user wrote must be confirmed before it is overridden
        self:SetChecked(false)
        local found = FindEmote(macro:GetText())
        if found then
          AskOverride(row)
        else
          self:SetChecked(true)
        end
      end
    end)
    random:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(T("Random Emotion"))
      GameTooltip:AddLine(T("Adds a fitting emote (e.g. a wave for \"hi\") that is picked anew on every click."), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    random:SetScript("OnLeave", GameTooltip_Hide)

    config.rows[i] = row
  end

  -- Racial accent section
  local accOn = CreateFrame("CheckButton", nil, config, "UICheckButtonTemplate")
  accOn:SetSize(24, 24)
  accOn:SetPoint("TOPLEFT", 20, ACCENT_Y)
  local accText = config:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  accText:SetPoint("LEFT", accOn, "RIGHT", 2, 0)
  accText:SetText(T("Racial accent on /say"))
  config.accentOn = accOn

  local accRace = config:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  accRace:SetPoint("TOPLEFT", 24, ACCENT_Y - 28)
  config.accentRace = accRace

  local accHint = config:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  accHint:SetPoint("TOPLEFT", 24, ACCENT_Y - 42)
  accHint:SetWidth(165)
  accHint:SetJustifyH("LEFT")
  accHint:SetText(T("One phrase per line. {m} = your text, {p} = its ! ? . ending. Picked at random."))

  local accBox, accEB = CreateMacroBox(config, 330, 70)
  accBox:SetPoint("TOPLEFT", 196, ACCENT_Y + 2)
  config.accentBox = accEB

  local accDef = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  accDef:SetSize(70, 20)
  accDef:SetPoint("TOPRIGHT", accBox, "BOTTOMRIGHT", 0, -2)
  accDef:SetText(T("Defaults"))
  config.accentDefaults = accDef

  local lock = CreateFrame("CheckButton", nil, config, "UICheckButtonTemplate")
  lock:SetSize(24, 24)
  lock:SetPoint("BOTTOMLEFT", 20, 18)
  local lockText = config:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  lockText:SetPoint("LEFT", lock, "RIGHT", 2, 0)
  lockText:SetText(T("Lock panel position"))
  config.lock = lock

  local saveBtn = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  saveBtn:SetSize(100, 24)
  saveBtn:SetPoint("BOTTOMRIGHT", -126, 18)
  saveBtn:SetText(T("Save"))
  saveBtn:SetScript("OnClick", SaveConfigFields)

  local closeBtn = CreateFrame("Button", nil, config, "UIPanelButtonTemplate")
  closeBtn:SetSize(100, 24)
  closeBtn:SetPoint("BOTTOMRIGHT", -20, 18)
  closeBtn:SetText(T("Save & Close"))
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
      if InCombatLockdown() then Print(T("Can't toggle the panel in combat.")) return end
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
    GameTooltip:AddLine(T("Left-click: configure buttons"), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(T("Right-click: show/hide panel"), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(T("Drag: move this icon"), 0.8, 0.8, 0.8)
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
    if InCombatLockdown() then Print(T("Not in combat.")) return end
    db.shown = (cmd == "show")
    ApplyButtons()
  elseif cmd == "lock" or cmd == "unlock" then
    if InCombatLockdown() then Print(T("Not in combat.")) return end
    db.locked = (cmd == "lock")
    ApplyButtons()
    Print((cmd == "lock") and T("Panel locked.") or T("Panel unlocked."))
  elseif cmd == "reset" then
    if InCombatLockdown() then Print(T("Not in combat.")) return end
    db.point = nil
    RestorePosition()
    Print(T("Panel position reset."))
  elseif cmd == "minimap" then
    db.minimap.hide = not db.minimap.hide
    mmButton:SetShown(not db.minimap.hide)
    Print(T("Minimap icon ") .. (db.minimap.hide and T("hidden") or T("shown")) .. ".")
  else
    Print(T("/qe - open config | /qe show | hide | lock | unlock | reset | minimap"))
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
          if InCombatLockdown() then Print(T("Not in combat.")) return end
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
