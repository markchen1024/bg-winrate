-- Battleground win rate beside the name on every player nameplate.
--
-- Data: the game's own statistics of another player, through
-- SetAchievementComparisonUnit -> INSPECT_ACHIEVEMENT_READY -> GetComparisonStatistic.
-- One player can be asked about at a time, so nameplates wait in a queue and results
-- are cached by name (in a battleground an enemy's name reads but the GUID is secret).
--
--   74% 57      win rate (the colour is its tier) and games: in a battleground of this
--               battleground, elsewhere of all of them
--   68%* 105    of all of them, in a battleground this player has no games of
--   ...         waiting     ?  the game did not answer     -  answered, no games
--
-- Names the game draws without a nameplate cannot carry text, so friendly player
-- nameplates are switched on once; /bgwr plates puts the settings back.
--
-- /bgwr          status      /bgwr toggle   on/off      /bgwr clear   forget everything
-- /bgwr options  the settings window (also: the minimap button, see Options.lua)
-- /bgwr plates   friendly nameplates on, or back to how they were

local _, ns = ...
local L = ns.L

local QUERY_GAP = 1.0          -- seconds between two queries
local TIMEOUT = 3              -- seconds to wait for an answer
local SETTLE = 0.2             -- seconds between the event and the read
local RETRY = { 10, 30, 120 }  -- seconds before asking again after no answer
local FRESH = 6 * 3600         -- a cached result older than this is asked for again
local FRESH_EMPTY = 3600       -- the same for an answer without any games
local LOW_GAMES = 10           -- with fewer games a win rate says little
local KEEP = 30 * 86400        -- and one older than this is dropped

local DEFAULTS = {
    games = true,              -- the number of games after the rate
    thisMap = true,            -- in a battleground: this battleground's games, not all of them
    noGames = true,            -- "-" for players without games
    waiting = true,            -- "..." and "?"
    inBG = true, outside = true,   -- where
    friends = true, enemies = true,
    size = 10, x = 0, y = 0,
    -- Win rates from which the colours start, best first. About a fifth of the players
    -- met (248 with ten games or more, November 2026) falls into each.
    tier1 = 66, tier2 = 59, tier3 = 53, tier4 = 45,
    badge = true,              -- a dark pill behind the win rate, in the addon's font
    lowGrey = true,            -- win rates of fewer than LOW_GAMES games in grey
    teams = true,              -- both teams compared, in a battleground
    metChat = true, metTooltip = true,
    minimap = true, angle = 215,
}

local db
local opt                      -- db.options
local visible = {}             -- [unit token] = { key, guid, enemy, plate, text }
local failed = {}              -- [key] = { n = failures, at = GetTime() of the next try }
local pending                  -- { unit, key, guid, info, ... }
local nextQueryAt = 0
local askedGUIDs = {}          -- readable GUIDs asked about this session
local lateSecretUntil = 0      -- an answer about an enemy may still arrive until then
local blockedAlways, blockedInCombat = false, false
local statIDs                  -- { total = {played, won}, maps = { [name] = {played, won} } }

local frame = CreateFrame("Frame")

--------------------------------------------------------------------------------------
-- Reading the client: any value may be secret, and a secret must not be compared
--------------------------------------------------------------------------------------

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return Plain(a), Plain(b)
end

local function Say(fmt, ...)
    print("|cff66ccffBG WinRate|r " .. fmt:format(...))
end

local function UnitKey(unit)
    local first, surname = Call(UnitName, unit)
    -- A player the client has not loaded yet is called "Unknown", as are all the others
    if type(first) ~= "string" or first == "" or first == UNKNOWNOBJECT then return nil end
    if type(surname) == "string" and surname ~= "" then first = first .. " " .. surname end
    return first:lower()
end

local function Number(v)
    if type(v) == "string" then v = v:gsub("[^%d]", "") end
    return tonumber(v)
end

--------------------------------------------------------------------------------------
-- Which statistics
--------------------------------------------------------------------------------------

-- By number, for clients in other languages. Each map: played, won, instance map.
local KNOWN_TOTAL = { 839, 840 }
local KNOWN_MAPS = {
    ["Alterac Valley"] = { 53, 49, 30 },
    ["Arathi Basin"] = { 55, 51, 529 },
    ["Warsong Gulch"] = { 52, 105, 489 },
    ["Darkspear Islands"] = { 64179, 64176, 2997 },
}

local function StatExists(id)
    local _, name = Call(GetAchievementInfo, id)
    return type(name) == "string"
end

local function FindStats()
    if statIDs then return true end
    local found = { maps = {} }
    local played, won
    for _, category in pairs(GetStatisticsCategoryList()) do
        for i = 1, GetCategoryNumAchievements(category) do
            local _, skip, id = GetStatistic(category, i)
            local name = not skip and id and Plain((select(2, GetAchievementInfo(id))))
            if type(name) == "string" then
                if name == "Battlegrounds played" then played = id end
                if name == "Battlegrounds won" then won = id end
                local map, kind = name:match("^(.+) (battles)$")
                if not map then map, kind = name:match("^(.+) (victories)$") end
                if map then
                    found.maps[map] = found.maps[map] or {}
                    found.maps[map][kind == "battles" and "played" or "won"] = id
                end
            end
        end
    end
    if not (played and won) then
        -- Not an English client
        if not (StatExists(KNOWN_TOTAL[1]) and StatExists(KNOWN_TOTAL[2])) then return false end
        played, won, found.maps = KNOWN_TOTAL[1], KNOWN_TOTAL[2], {}
        for map, ids in pairs(KNOWN_MAPS) do
            if StatExists(ids[1]) and StatExists(ids[2]) then found.maps[map] = { played = ids[1], won = ids[2] } end
        end
    end
    found.total = { played = played, won = won }
    for map, ids in pairs(found.maps) do
        if not (ids.played and ids.won) then found.maps[map] = nil end
    end
    statIDs = found
    return true
end

-- The statistics name of the battleground we are in, or nil
local function CurrentMap()
    local inside, kind = IsInInstance()
    if not inside or kind ~= "pvp" or not FindStats() then return nil end
    local id = Plain((select(8, GetInstanceInfo())))
    for map, ids in pairs(KNOWN_MAPS) do
        if ids[3] == id and statIDs.maps[map] then return map end
    end
    local name = Plain((GetInstanceInfo()))
    if type(name) ~= "string" then return nil end
    for map in pairs(statIDs.maps) do
        if name:find(map, 1, true) then return map end
    end
    return nil
end

local function ReadPair(ids)
    local played = Number((Call(GetComparisonStatistic, ids.played)))
    if not played then return nil end
    return { played, Number((Call(GetComparisonStatistic, ids.won))) or 0 }
end

--------------------------------------------------------------------------------------
-- Display
--------------------------------------------------------------------------------------

local COLORS = { "ff5fe36a", "ffb4dc46", "fff5d24a", "fff59a3c", "fff0554a" }  -- green to red

local function ColorOf(rate)
    for i = 1, 4 do
        if rate >= opt["tier" .. i] then return COLORS[i] end
    end
    return COLORS[5]
end

-- The colour of a win rate: grey when it rests on too few games
local function PairColor(pair)
    if opt.lowGrey and pair[1] < LOW_GAMES then return "ff9a9a9a" end
    return ColorOf(math.floor(pair[2] / pair[1] * 100 + 0.5))
end

local function Colored(pair, mark)
    local played, won = pair[1], pair[2]
    local rate = math.floor(won / played * 100 + 0.5)
    local text = ("|c%s%d%%%s|r"):format(PairColor(pair), rate, mark)
    return opt.games and ("%s |cffc4beb6%d|r"):format(text, played) or text
end

local function TextFor(key)
    local row = db.players[key]
    if row then
        local map = opt.thisMap and CurrentMap() or nil
        local pair = map and row.maps[map]
        -- Too few games of this battleground: all of them say more
        local enough = opt.lowGrey and LOW_GAMES or 1
        local total = row.total and row.total[1] > 0 and row.total
        if pair and (pair[1] >= enough or pair[1] > 0 and not (total and total[1] >= enough)) then return Colored(pair, "") end
        if total then return Colored(total, map and "*" or "") end
        return opt.noGames and "|cff808080-|r" or ""
    end
    if not opt.waiting then return "" end
    return failed[key] and "|cff808080?|r" or "|cff808080...|r"
end

local MEDIA = "Interface\\AddOns\\BGWinRate\\Media\\"
local backs = {}               -- [font string] = the pill behind it

-- The pill follows the text, whatever its length
local function Back(parent, text)
    local back = parent:CreateTexture(nil, "ARTWORK")
    back:SetTexture(MEDIA .. "Badge")
    back:SetTextureSliceMargins(9, 9, 9, 9)
    back:SetTextureSliceMode(0)
    back:SetVertexColor(0.05, 0.045, 0.045, 0.82)
    back:SetPoint("TOPLEFT", text, "TOPLEFT", -6, 3)
    back:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 6, -3)
    backs[text] = back
    return back
end

-- The look of a win rate. rated: the text is a rate, not "..." and the like
local function Style(text, rated)
    if opt.badge then
        -- A font file added while the game runs is not found until the next start
        if not text:SetFont(MEDIA .. "BGWR-SemiBold.ttf", opt.size + 2, "") then
            text:SetFont(STANDARD_TEXT_FONT, opt.size, "")
        end
        text:SetShadowColor(0, 0, 0, 1)
        text:SetShadowOffset(1, -1)
    else
        text:SetFont(STANDARD_TEXT_FONT, opt.size, "OUTLINE")
        text:SetShadowOffset(0, 0)
    end
    backs[text]:SetShown(opt.badge and rated and true or false)
end

local function HideText(text)
    text:Hide()
    backs[text]:Hide()
end

local function Anchor(text, plate)
    local unitFrame = plate.UnitFrame
    local x = opt.x + (opt.badge and 5 or 0)       -- room for the pill's edge
    text:ClearAllPoints()
    if not (unitFrame and unitFrame.name) then
        text:SetPoint("BOTTOM", plate, "TOP", x, 2 + opt.y)
        return
    end
    local styles = NamePlateConstants and NamePlateConstants.NAME_ANCHOR_STYLES
    local style = NamePlateSetupOptions and NamePlateSetupOptions.unitNameAnchorStyle
    local inside = styles and style == styles.InsideHealthBar and not unitFrame.showOnlyName
    -- A centred name is narrower than its region: beside the letters, when they can be measured
    local width = Call(unitFrame.name.GetStringWidth, unitFrame.name)
    if inside and unitFrame.HealthBarsContainer then
        -- The name fills the bar: beside the bar, past the level icon
        text:SetPoint("LEFT", unitFrame.HealthBarsContainer, "RIGHT", 32 + x, opt.y)
    elseif type(width) == "number" and width > 0 then
        text:SetPoint("LEFT", unitFrame.name, "CENTER", width / 2 + 4 + x, opt.y)
    else
        text:SetPoint("LEFT", unitFrame.name, "RIGHT", 3 + x, opt.y)
    end
end

-- Is this player shown here? One whose side is secret counts as both sides.
local function Wanted(info)
    local _, kind = IsInInstance()
    if kind == "pvp" and not opt.inBG or kind ~= "pvp" and not opt.outside then return false end
    if info.enemy == nil then return true end
    if info.enemy then return opt.enemies end
    return opt.friends
end

local function Refresh(unit)
    local info = visible[unit]
    if not info then return end
    local text = info.text
    if not db.enabled or not info.key or not Wanted(info) then return HideText(text) end
    local shown = TextFor(info.key)
    Style(text, shown:find("%", 1, true) ~= nil)
    Anchor(text, info.plate)
    text:SetText(shown)
    text:Show()
end

local function RefreshAll()
    for unit in pairs(visible) do Refresh(unit) end
end

local texts = {}               -- [plate] = our font string, plates are reused

local function TextOn(plate)
    if not texts[plate] then
        local holder = CreateFrame("Frame", nil, plate)
        holder:SetAllPoints(plate)
        holder:SetFrameLevel(plate:GetFrameLevel() + 10)
        texts[plate] = holder:CreateFontString(nil, "OVERLAY")
        Back(holder, texts[plate])
        Style(texts[plate], false)
    end
    return texts[plate]
end

local function Forget(unit)
    local info = visible[unit]
    if info then HideText(info.text) end
    visible[unit] = nil
end

local function Track(unit)
    Forget(unit)
    if Call(UnitIsPlayer, unit) ~= true or Call(UnitIsUnit, unit, "player") == true then return end
    local plate = Call(C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) ~= "table" or (plate.IsForbidden and plate:IsForbidden()) then return end
    visible[unit] = {
        key = UnitKey(unit), guid = Call(UnitGUID, unit), enemy = Call(UnitCanAttack, "player", unit),
        plate = plate, text = TextOn(plate),
    }
    Refresh(unit)
    -- The game may lay its own plate out after our handler ran
    C_Timer.After(0, function() Refresh(unit) end)
end

-- Plates whose event was missed, or whose player had no name yet
local function Scan()
    for i = 1, 40 do
        local unit = "nameplate" .. i
        local info = visible[unit]
        if not UnitExists(unit) then
            if info then Forget(unit) end
        elseif not (info and info.key) then
            Track(unit)
        end
    end
end

--------------------------------------------------------------------------------------
-- Asking
--------------------------------------------------------------------------------------

local function Diagnose(query, result)
    local side = query.enemy == nil and "unknown" or query.enemy and "enemy" or "friend"
    local id = ("%s %s %s"):format(query.pvp and "bg" or "world", side, query.combat and "combat" or "calm")
    local d = db.diag[id] or {}
    db.diag[id] = d
    d[result] = (d[result] or 0) + 1
end

local function Release()
    pending = nil
    nextQueryAt = GetTime() + QUERY_GAP
    Call(ClearAchievementComparisonUnit)
end

local function Fail(query, why)
    Diagnose(query, why)
    local lateAnswer = why == "silent" and not query.guid
    local f = failed[query.key] or { n = 0 }
    f.n = f.n + 1
    f.at = GetTime() + RETRY[math.min(f.n, #RETRY)]
    failed[query.key] = f
    Release()
    -- Nothing tells two secret answers apart, so a late one gets time to pass by
    if lateAnswer then
        lateSecretUntil = GetTime() + 10
        nextQueryAt = GetTime() + 4
    end
    RefreshAll()
end

local function Store(query)
    -- The plate may have gone, or its token moved to another player, while we waited
    if visible[query.unit] ~= query.info then
        Diagnose(query, "gone")
        return Release()
    end
    local row = { at = time(), total = ReadPair(statIDs.total), maps = {} }
    for map, ids in pairs(statIDs.maps) do row.maps[map] = ReadPair(ids) end
    local old = db.players[query.key]
    -- Nobody loses games: an empty answer about a known player is a failed one
    if not row.total and old and old.total then return Fail(query, "empty") end
    Diagnose(query, row.total and "data" or "empty")
    db.players[query.key] = row
    failed[query.key] = nil
    Release()
    RefreshAll()
end

local function IsStale(row)
    return time() - row.at > (row.total and FRESH or FRESH_EMPTY)
end

-- The visible player most worth asking about: never asked first, then the stalest
local function Pick()
    local best, bestAt
    for unit, info in pairs(visible) do
        local key = info.key
        local f = key and failed[key]
        if key and Wanted(info) and not (f and f.at > GetTime()) then
            local row = db.players[key]
            local at = row and row.at or (f and 0 or -1)
            if (not row or IsStale(row)) and (not bestAt or at < bestAt) then
                best, bestAt = unit, at
            end
        end
    end
    return best
end

local function ComparisonInUse()
    return AchievementFrameComparison and AchievementFrameComparison:IsShown()
end

local function Ask()
    if pending or not db.enabled or blockedAlways or GetTime() < nextQueryAt then return end
    local combat = InCombatLockdown() and true or false
    if (combat and blockedInCombat) or ComparisonInUse() then return end
    local unit = Pick()
    if not unit or not FindStats() then return end

    local info = visible[unit]
    local _, kind = IsInInstance()
    local query = {
        unit = unit, key = info.key, guid = info.guid, info = info,
        pvp = kind == "pvp", combat = combat, enemy = Call(UnitCanAttack, "player", unit),
    }
    pending = query
    if query.guid then askedGUIDs[query.guid] = true end
    Call(ClearAchievementComparisonUnit)
    local ok = pcall(SetAchievementComparisonUnit, unit)
    if pending ~= query then return end
    if not ok then return Fail(query, "error") end
    C_Timer.After(TIMEOUT, function()
        if pending == query and not query.ready then Fail(query, "silent") end
    end)
end

local function OnReady(guid)
    local query = pending
    if not query or query.ready then return end
    guid = Plain(guid)
    -- A late answer about somebody else must not be taken for this player's
    if guid and query.guid then
        if guid ~= query.guid then return end
    elseif guid then
        if askedGUIDs[guid] then return end
    elseif query.guid and GetTime() < lateSecretUntil then
        return
    end
    query.ready = true
    C_Timer.After(SETTLE, function()
        if pending == query then Store(query) end
    end)
end

local function OnBlocked(addon, what)
    if Plain(addon) ~= "BGWinRate" then return end
    local combat = InCombatLockdown()
    if combat then blockedInCombat = true else blockedAlways = true end
    db.blocked = { what = tostring(Plain(what)), combat = combat and true or false }
    Say("the game blocked %s%s", tostring(Plain(what)), combat and " in combat" or ", queries are off")
    if pending then Fail(pending, "blocked") end
end

--------------------------------------------------------------------------------------
-- The game's nameplate settings
--------------------------------------------------------------------------------------

local PLATE_CVARS = { "nameplateShowAll", "nameplateShowFriendlyPlayers" }
local ONLY_NAME = "nameplateShowOnlyNameForFriendlyPlayerUnits"

-- true when the plates were switched on; waits for the end of combat
local function PlatesOn()
    if InCombatLockdown() then return false end
    local before = {}
    for _, cvar in ipairs(PLATE_CVARS) do
        before[cvar] = Call(C_CVar.GetCVar, cvar)
        if before[cvar] ~= nil then pcall(C_CVar.SetCVar, cvar, "1") end
    end
    db.platesBefore, db.platesDone = before, true
    Say(L["friendly player nameplates are on. /bgwr plates puts your settings back."])
    return true
end

-- Version 0.1 hid the health bars of friendly players: back to the player's own setting
local function HealthBarsBack()
    local value = db.platesBefore and db.platesBefore[ONLY_NAME]
    if value == nil or InCombatLockdown() then return end
    pcall(C_CVar.SetCVar, ONLY_NAME, value)
    db.platesBefore[ONLY_NAME] = nil
    Say("friendly health bars are back")
end

local function PlatesBack()
    for cvar, value in pairs(db.platesBefore) do pcall(C_CVar.SetCVar, cvar, value) end
    db.platesBefore = nil
    Say("nameplate settings are back to how they were")
end

--------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------

local function Init()
    BGWinRateDB = BGWinRateDB or {}
    db = BGWinRateDB
    if db.enabled == nil then db.enabled = true end
    db.players = db.players or {}
    db.diag = db.diag or {}
    db.options = db.options or {}
    opt = db.options
    for key, value in pairs(DEFAULTS) do
        if opt[key] == nil then opt[key] = value end
    end
    for key, row in pairs(db.players) do
        if time() - row.at > KEEP then db.players[key] = nil end
    end
    C_Timer.NewTicker(0.25, Ask)
    C_Timer.NewTicker(1, Scan)
    if ns.InitMatch then ns.InitMatch(db, opt) end
    if ns.InitOptions then ns.InitOptions(opt) end
end

for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED", "INSPECT_ACHIEVEMENT_READY", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    frame:RegisterEvent(event)
end

frame:SetScript("OnEvent", function(_, event, arg, arg2)
    if event == "ADDON_LOADED" then
        if arg == "BGWinRate" then Init() end
    elseif not db then
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        Track(arg)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        Forget(arg)
    elseif event == "INSPECT_ACHIEVEMENT_READY" then
        OnReady(arg)
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(failed)
        if ns.EnterWorld then ns.EnterWorld(arg == true or arg2 == true) end
        if InCombatLockdown() then frame:RegisterEvent("PLAYER_REGEN_ENABLED") end
        if not db.platesDone then PlatesOn() end
        HealthBarsBack()
        RefreshAll()
    elseif event == "PLAYER_REGEN_ENABLED" then
        frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if not db.platesDone then PlatesOn() end
        HealthBarsBack()
    else
        OnBlocked(arg, arg2)
    end
end)

function ns.SetEnabled(on)
    db.enabled = on and true or false
    RefreshAll()
end

function ns.IsEnabled() return db.enabled end

function ns.Clear()
    wipe(db.players)
    wipe(db.diag)
    wipe(failed)
    db.blocked = nil
    RefreshAll()
end

-- Players known, of them with games, nameplates shown now
function ns.Counts()
    local known, games, shown = 0, 0, 0
    for _, row in pairs(db.players) do
        known = known + 1
        if row.total and row.total[1] > 0 then games = games + 1 end
    end
    for _ in pairs(visible) do shown = shown + 1 end
    return known, games, shown
end

-- The player's own games, as another player's are stored: { played, won }
function ns.Own()
    if not FindStats() then return nil end
    local played = Number((Call(GetStatistic, statIDs.total.played)))
    return played and { played, Number((Call(GetStatistic, statIDs.total.won))) or 0 }
end

-- A battleground's name in the client's language
function ns.MapName(map)
    local ids = KNOWN_MAPS[map]
    local name = ids and Call(GetRealZoneText, ids[3])
    return type(name) == "string" and name ~= "" and name or map
end

-- The player's own games: of all battlegrounds, then of each, most played first
function ns.OwnGames()
    local total = ns.Own()
    if not total or total[1] < 1 then return {} end
    local list = {}
    for map, ids in pairs(statIDs.maps) do
        local played = Number((Call(GetStatistic, ids.played)))
        if played and played > 0 then
            list[#list + 1] = { name = ns.MapName(map), pair = { played, Number((Call(GetStatistic, ids.won))) or 0 } }
        end
    end
    table.sort(list, function(a, b) return a.pair[1] > b.pair[1] end)
    table.insert(list, 1, { name = L["All"], pair = total })
    return list
end

function ns.Players() return db.players end

-- Players on screen still to be asked about
function ns.Waiting()
    local n = 0
    for _, info in pairs(visible) do
        if info.key and Wanted(info) and not db.players[info.key] and not failed[info.key] then n = n + 1 end
    end
    return n
end

function ns.Blocked() return blockedAlways end

ns.PairColor, ns.LOW_GAMES, ns.Back, ns.Style = PairColor, LOW_GAMES, Back, Style
ns.RefreshAll, ns.Colored, ns.ColorOf, ns.COLORS, ns.DEFAULTS = RefreshAll, Colored, ColorOf, COLORS, DEFAULTS
ns.Say, ns.Call, ns.Plain, ns.UnitKey = Say, Call, Plain, UnitKey

SLASH_BGWINRATE1 = "/bgwr"
SlashCmdList.BGWINRATE = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "toggle" then
        ns.SetEnabled(not db.enabled)
        if ns.SyncOptions then ns.SyncOptions() end
        return Say(db.enabled and "on" or "off")
    elseif msg == "options" then
        if ns.ToggleOptions then ns.ToggleOptions() end
        return
    elseif msg == "plates" then
        if InCombatLockdown() then return Say(L["not in combat"]) end
        if db.platesBefore then PlatesBack() else PlatesOn() end
        return
    elseif msg == "clear" then
        ns.Clear()
        return Say("cleared")
    end
    local known, _, shown = ns.Counts()
    Say("%s, %d player nameplates, %d players known, statistics %s, battleground %s",
        db.enabled and "on" or "off", shown, known, FindStats() and "found" or "NOT FOUND", CurrentMap() or "none")
    for id, d in pairs(db.diag) do
        local parts = {}
        for result, n in pairs(d) do parts[#parts + 1] = result .. " " .. n end
        Say("  %s: %s", id, table.concat(parts, ", "))
    end
    local cvars = {}
    for _, cvar in ipairs({ PLATE_CVARS[1], PLATE_CVARS[2], ONLY_NAME }) do
        cvars[#cvars + 1] = cvar .. "=" .. tostring(Call(C_CVar.GetCVar, cvar))
    end
    Say("  %s", table.concat(cvars, ", "))
    if db.blocked then Say("  blocked: %s, in combat %s", db.blocked.what, tostring(db.blocked.combat)) end
end
