-- Reputation with the faction of a battleground: what a game gives, and how many more
-- games it takes to Exalted.
--
-- What a game gives is listed nowhere, so it is measured: the reputation when a
-- battleground is entered and when it is left. That is kept on the match in the log,
-- db.log[i].rep with db.log[i].faction, beside whether the match was won. A lost game
-- gives some too, so the games to Exalted are counted as they were won and lost. A game
-- left early is not logged, and so not measured. Reputation from quests and Marks of
-- Honor comes outside a game and is not counted.
--
-- /bgwr rep   what stands with the faction of each battleground

local _, ns = ...
local L = ns.L

local EXALTED = 42000           -- counted from the start of Neutral, as the game counts
local TOP = 8                   -- the number the game gives Exalted
-- Where a standing begins, by its number: 4 Neutral, 5 Friendly, 6 Honored, 7 Revered
local BEGINS = { [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = EXALTED }
-- The battlegrounds in the order they are told of: the faction of the Horde, and of the Alliance
local FACTIONS = {
    { "Warsong Gulch", 889, 890 },          -- Warsong Outriders, Silverwing Sentinels
    { "Arathi Basin", 510, 509 },           -- The Defilers, The League of Arathor
    { "Darkspear Islands", 2798, 2799 },    -- Darkspear Raiders, Theramore Expeditionary Force
    { "Alterac Valley", 729, 730 },         -- Frostwolf Clan, Stormpike Guard
}

-- The colours of the game's own reputation bar by the number of a standing, for a game that
-- does not tell them: red to Hostile, orange at Unfriendly, yellow at Neutral, green from
-- Friendly on
local RED, GREEN = { 0.8, 0.3, 0.22 }, { 0, 0.6, 0.1 }
local BAR = { RED, RED, { 0.75, 0.27, 0 }, { 0.9, 0.7, 0 }, GREEN, GREEN, GREEN, GREEN }

local opt

-- The faction our side earns with in the battleground of this instance, and the battleground
local function FactionOf(map)
    local side = ns.Call(UnitFactionGroup, "player")
    local column = side == "Horde" and 2 or side == "Alliance" and 3 or nil
    if not column then return nil end
    for _, each in ipairs(FACTIONS) do
        if ns.MapID(each[1]) == map then return each[column], each[1] end
    end
    return nil
end

local function Field(data, key)
    local ok, value = pcall(function() return data[key] end)
    return ok and ns.Plain(value) or nil
end

-- Of a faction: the reputation, the standing by its number, the name, and where the bar
-- of that standing begins and ends. Nothing when the game does not tell.
local function Read(id)
    local data = C_Reputation and ns.Call(C_Reputation.GetFactionDataByID, id)
    if type(data) == "table" then
        return Field(data, "currentStanding"), Field(data, "reaction"), Field(data, "name"),
            Field(data, "currentReactionThreshold"), Field(data, "nextReactionThreshold")
    end
    -- As the game told it before it had C_Reputation
    if type(GetFactionInfoByID) == "function" then
        local ok, name, _, standing, low, high, value = pcall(GetFactionInfoByID, id)
        if ok then return ns.Plain(value), ns.Plain(standing), ns.Plain(name), ns.Plain(low), ns.Plain(high) end
    end
    return nil
end

--------------------------------------------------------------------------------------
-- What a game gave
--------------------------------------------------------------------------------------

-- A match begins: the reputation it begins with is kept on it, where it outlasts a /reload,
-- and whose it is: what is stored is of all the characters of the account. Not at Exalted:
-- there a game gives nothing more.
function ns.RepBegin(match)
    local id = FactionOf(match.map)
    if not id then return end
    local value, standing = Read(id)
    if type(value) ~= "number" or standing == TOP or value >= EXALTED then return end
    match.faction, match.rep, match.by = id, value, ns.UnitKey("player")
end

--------------------------------------------------------------------------------------
-- How many games to Exalted
--------------------------------------------------------------------------------------

-- With the faction of the battleground of this instance:
-- { faction, map, name, value, standing, label, have, of, exalted, need,
--   wins, losses, won, lost, games, each, left }
-- have of: as the bar of the game reads. won, lost, each: what a win, a loss, a game gave
-- on average, of the `games` measured. left: the games to Exalted at that. Only what is
-- known; nothing at all where no faction is earned with.
function ns.Reputation(map)
    local id, key = FactionOf(map)
    if not id then return nil end
    local info = { faction = id, map = key }
    local won, lost = { 0, 0 }, { 0, 0 }
    for _, entry in ipairs(ns.Log()) do
        if entry.faction == id and type(entry.rep) == "number" then
            local kind = entry.won and won or lost
            kind[1], kind[2] = kind[1] + 1, kind[2] + entry.rep
        end
    end
    info.wins, info.losses = won[1], lost[1]
    if won[1] > 0 then info.won = won[2] / won[1] end
    if lost[1] > 0 then info.lost = lost[2] / lost[1] end
    if won[1] + lost[1] > 0 then
        info.games = won[1] + lost[1]
        info.each = (won[2] + lost[2]) / info.games
    end
    local value, standing, name, low, high = Read(id)
    if type(name) == "string" then info.name = name end
    if type(value) ~= "number" then return info end
    info.value = value
    if type(standing) ~= "number" then
        standing = 4
        for number, begins in pairs(BEGINS) do
            if value >= begins and number > standing then standing = number end
        end
    end
    info.standing = standing
    info.label = _G["FACTION_STANDING_LABEL" .. standing]
    info.exalted = standing >= TOP or value >= EXALTED
    info.need = math.max(0, EXALTED - value)
    if type(low) ~= "number" then low = BEGINS[standing] end
    if type(high) ~= "number" then high = BEGINS[standing + 1] end
    if low and high and high > low then info.have, info.of = value - low, high - low end
    if not info.exalted and info.each and info.each > 0 then info.left = math.ceil(info.need / info.each) end
    return info
end

-- The same of every battleground, in their order, each with the name of its battleground
function ns.Reputations()
    local list = {}
    for _, each in ipairs(FACTIONS) do
        local info = ns.Reputation(ns.MapID(each[1]))
        if info then
            info.place = ns.MapName(each[1])
            list[#list + 1] = info
        end
    end
    return list
end

-- The colour the game's own bar has at the standing: what the game tells of it
-- (FACTION_BAR_COLORS), else as it is known. Nothing where no standing is known.
function ns.RepColor(info)
    local told = type(FACTION_BAR_COLORS) == "table" and FACTION_BAR_COLORS[info.standing]
    if type(told) == "table" and type(told.r) == "number" and type(told.g) == "number" and type(told.b) == "number" then
        return told.r, told.g, told.b
    end
    local known = BAR[info.standing]
    if known then return known[1], known[2], known[3] end
    return nil
end

--------------------------------------------------------------------------------------
-- In words
--------------------------------------------------------------------------------------

-- 40901 -> "40,901"
local function Comma(number)
    local text, found = tostring(math.floor(number + 0.5)), nil
    repeat text, found = text:gsub("^(%d+)(%d%d%d)", "%1,%2") until found == 0
    return text
end

-- "Neutral 1,099 of 3,000."
function ns.RepStanding(info)
    if info.exalted or not info.have then return (info.label or "?") .. "." end
    return (L["%s %s of %s."]):format(info.label or "?", Comma(info.have), Comma(info.of))
end

-- "40,901 more to Exalted."
function ns.RepMissing(info)
    return (L["%s more to Exalted."]):format(Comma(info.need))
end

-- "40,901 more to Exalted: about 414 games." Nothing at Exalted.
function ns.RepNeeded(info)
    if info.exalted then return nil end
    if info.left then return (L["%s more to Exalted: about %s games."]):format(Comma(info.need), Comma(info.left)) end
    if not info.games then return (L["%s more to Exalted. No game was measured yet."]):format(Comma(info.need)) end
    return ns.RepMissing(info)
end

-- "A win gives 99, a loss 61." Nothing before a game was measured.
function ns.RepGives(info)
    if info.won and info.lost then return (L["A win gives %s, a loss %s."]):format(Comma(info.won), Comma(info.lost)) end
    if info.won then return (L["A win gives %s."]):format(Comma(info.won)) end
    if info.lost then return (L["A loss gives %s."]):format(Comma(info.lost)) end
    return nil
end

local function Summary(info)
    local parts = { ns.RepStanding(info) }
    if not info.exalted then
        parts[#parts + 1] = ns.RepNeeded(info)
        parts[#parts + 1] = ns.RepGives(info)
    end
    return table.concat(parts, " ")
end

-- The battleground is left: what the match gave goes to its entry in the log, and is told.
-- A match left early was not logged: the last entry is then of a match before it, and
-- nothing is measured. Nor when another character of the account is the one who is here.
function ns.RepEnd(match)
    if not (match.faction and match.rep) or match.by ~= ns.UnitKey("player") then return end
    local log = ns.Log()
    local entry = log[#log]
    if not entry or entry.at < match.at then return end
    local value = Read(match.faction)
    if type(value) ~= "number" then return end
    entry.rep, entry.faction = value - match.rep, match.faction
    if not opt.repLine then return end
    local info = ns.Reputation(match.map)
    if not (info and info.value) then return end
    ns.Say("%s", (L["%s: +%s this game."]):format(info.name or info.map, Comma(entry.rep)) .. " " .. Summary(info))
end

-- /bgwr rep
function ns.RepTell()
    for _, info in ipairs(ns.Reputations()) do
        if info.value then
            ns.Say("%s - %s: %s", info.place, info.name or "?", Summary(info))
        else
            ns.Say("%s", (L["%s: the game does not tell the reputation."]):format(info.place))
        end
    end
end

function ns.InitReputation(options)
    opt = options
end
