-- Every language file against the English texts: a text stands in the place of its key
-- when it asks for the same numbers and names to be filled in.
-- From the addon's folder, with Lua 5.1:  lua tests/locales.lua

local FILES = {
    deDE = { "deDE" }, frFR = { "frFR" }, esES = { "esES", "esMX" }, ptBR = { "ptBR" }, itIT = { "itIT" },
    ruRU = { "ruRU" }, zhCN = { "zhCN" }, zhTW = { "zhTW" }, koKR = { "koKR" },
}

-- What a text has filled in: "%d", "%s", "%.0f" and "{who}", in order of kind
local function Blanks(text)
    local found = {}
    for blank in text:gsub("%%%%", ""):gmatch("%%[%d%.]*[dsf]") do found[#found + 1] = blank end
    for blank in text:gmatch("{%a+}") do found[#found + 1] = blank end
    table.sort(found)
    return table.concat(found, " ")
end

local failed, ran = 0, 0
for file, codes in pairs(FILES) do
    for _, code in ipairs(codes) do
        function GetLocale() return code end
        local ns = {}
        assert(loadfile("Locales/Locales.lua"))("BGWinRate", ns)
        local count
        local add = ns.AddLocale
        function ns.AddLocale(for_codes, texts)
            count = #texts
            return add(for_codes, texts)
        end
        assert(loadfile("Locales/" .. file .. ".lua"))("BGWinRate", ns)
        ran = ran + 1
        local function Fail(why)
            failed = failed + 1
            print(("FAIL  %s (%s): %s"):format(file, code, why))
        end
        if not count then
            Fail("the file adds no texts")
        elseif count > #ns.LOCALE_KEYS then
            Fail(("%d texts for %d keys"):format(count, #ns.LOCALE_KEYS))
        else
            local own = 0
            for i, key in ipairs(ns.LOCALE_KEYS) do
                local text = ns.L[key]
                if i <= count and text ~= key then own = own + 1 end
                if Blanks(text) ~= Blanks(key) then
                    Fail(("text %d fills in [%s], its key [%s]: %s"):format(i, Blanks(text), Blanks(key), key))
                end
            end
            if own == 0 then Fail("no text of the file is used: is the language named in it?") end
        end
    end
end

print(("%d languages, %d failures"):format(ran, failed))
if failed > 0 then os.exit(1) end
