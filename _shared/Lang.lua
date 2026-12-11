-- Shared language helper (copied into every addon folder by Build-Setup.ps1).
-- The language is one setting for all addons, stored in AddonHubDB.lang ("en" or "ru");
-- if it was never chosen, the game client's locale decides.
-- Usage in an addon:   local T = AddonLang.New({ ru = { ["English text"] = "Русский текст" } })
--                      print(T("English text"))      print(T("Level %d"):format(5))
AddonLang = AddonLang or {}

function AddonLang.Get()
    local l = AddonHubDB and AddonHubDB.lang
    if l == "ru" or l == "en" then return l end
    return (GetLocale and GetLocale() == "ruRU") and "ru" or "en"
end

function AddonLang.Set(lang)
    if lang ~= "ru" and lang ~= "en" then return end
    AddonHubDB = AddonHubDB or {}
    AddonHubDB.lang = lang
end

function AddonLang.New(dict)
    local ru = dict and dict.ru or {}
    return function(s)
        if type(s) ~= "string" then return s end
        if AddonLang.Get() == "ru" then return ru[s] or s end
        return s
    end
end
