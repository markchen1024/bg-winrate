-- Reputation with the faction of a battleground: what a game gave, measured from entering
-- to leaving, and how many more games it takes to Exalted. The addon's own files, against
-- a game that answers as it is told to.
-- From the addon's folder, with Lua 5.1:  lua tests/reputation.lua

--------------------------------------------------------------------------------------
-- A game: a clock, frames that remember their text, a scoreboard and reputations
--------------------------------------------------------------------------------------

local now, timers, tickers, frames, made
local world                     -- map: { name, id } of the battleground we are in; side: 0 Horde, 1 Alliance;
                                -- me: the character played
local rep                       -- [faction] = { value, reaction, name, low, high }: what the game tells
local old                       -- the game tells reputation the way it did before it had C_Reputation
local lines                     -- what the addon wrote to the chat
local ns

local say = print
function print(text) if lines then lines[#lines + 1] = tostring(text) end end

-- Stands for a frame, a texture or a text: takes any call, and keeps its text
local Widget
do
    local methods = {}
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.SetText(self, text) self.text = text end
    function methods.GetText(self) return self.text end
    function methods.SetShown(self, on) self.shown = on and true or false end
    function methods.Show(self) self.shown = true end
    function methods.Hide(self) self.shown = false end
    function methods.IsShown(self) return self.shown end
    function methods.IsVisible(self) return self.shown end
    function methods.SetWidth(self, width) self.width = width end
    function methods.SetSize(self, width, height) self.width, self.height = width, height end
    function methods.GetWidth(self) return rawget(self, "width") or 100 end
    function methods.SetFont() return true end
    function methods.SetGradient(self, way, foot, head) self.gradient = { way, foot, head } end
    function methods.SetTexture() return true end
    function methods.GetCenter() return 500, 100 end
    for _, name in ipairs({ "CreateTexture", "CreateFontString", "CreateMaskTexture" }) do
        methods[name] = function() return Widget() end
    end
    for _, name in ipairs({ "GetHeight", "GetStringWidth", "GetEffectiveScale", "GetLeft", "GetFrameLevel" }) do
        methods[name] = function() return 100 end
    end
    local function Nothing() end
    local meta = { __index = function(_, key) return methods[key] or Nothing end }
    function Widget()
        local widget = setmetatable({ scripts = {}, events = {}, shown = true }, meta)
        if made then made[#made + 1] = widget end
        return widget
    end
end

function CreateFrame()
    local frame = Widget()
    frames[#frames + 1] = frame
    return frame
end

local function Fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

-- Time goes by: what was due in it is done, and what is done again and again
local function Pass(seconds)
    local to = now + seconds
    while true do
        local at, due
        for i, timer in ipairs(timers) do
            if timer.at <= to and (not at or timer.at < at) then at, due = timer.at, i end
        end
        for _, ticker in ipairs(tickers) do
            if ticker.at <= to and (not at or ticker.at < at) then at, due = ticker.at, ticker end
        end
        if not at then break end
        now = at
        if type(due) == "number" then
            table.remove(timers, due).fn()
        else
            due.at = due.at + due.every
            due.fn()
        end
    end
    now = to
end

UIParent, GameTooltip = Widget(), Widget()
STANDARD_TEXT_FONT = "font"
function wipe(t) for key in pairs(t) do t[key] = nil end return t end
function strtrim(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
function GetTime() return now end
function time() return math.floor(now) end
function CreateColor(...) return { ... } end
function InCombatLockdown() return false end
C_Timer = {
    After = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn } end,
    NewTicker = function(seconds, fn) tickers[#tickers + 1] = { at = now + seconds, every = seconds, fn = fn } end,
}

local MAPS = {
    wsg = { "Warsong Gulch", 489 }, ab = { "Arathi Basin", 529 }, di = { "Darkspear Islands", 2997 }, av = { "Alterac Valley", 30 },
}
function IsInInstance() return world.map ~= nil, world.map and "pvp" or "none" end
function GetInstanceInfo()
    if not world.map then return "Kalimdor", "none", 0, "", 0, 0, false, 1 end
    return world.map[1], "pvp", 0, "", 15, 0, false, world.map[2]
end

-- We are Mark; four others are on the scoreboard, two of each side: 0 Horde, 1 Alliance
local function Board()
    return {
        { name = world.me, faction = world.side, classToken = "WARRIOR" },
        { name = "Anna", faction = 0, classToken = "WARRIOR" }, { name = "Bert", faction = 0, classToken = "WARRIOR" },
        { name = "Cora", faction = 1, classToken = "WARRIOR" }, { name = "Dirk", faction = 1, classToken = "WARRIOR" },
    }
end
function GetNumBattlefieldScores() return world.map and #Board() or 0 end
C_PvP = { GetScoreInfo = function(i) return world.map and Board()[i] or nil end }
function UnitName(unit) if unit == "player" then return world.me end end
function UnitExists(unit) return unit == "player" end
function UnitIsPlayer(unit) return unit == "player" end
function UnitFactionGroup(unit) if unit == "player" then return world.side == 0 and "Horde" or "Alliance" end end
C_NamePlate = { GetNamePlateForUnit = function() end }

local PLAYED, WON = 839, 840
function GetStatisticsCategoryList() return {} end
function GetAchievementInfo(id) if id == PLAYED or id == WON then return id, "a statistic" end end
function GetStatistic(id) return id == PLAYED and "40" or id == WON and "20" or "--" end
function GetComparisonStatistic() return "--" end
function SetAchievementComparisonUnit() end
function ClearAchievementComparisonUnit() end

-- Reputation, as the game tells it now: a table of a faction by its number
FACTION_STANDING_LABEL4, FACTION_STANDING_LABEL5, FACTION_STANDING_LABEL6 = "Neutral", "Friendly", "Honored"
FACTION_STANDING_LABEL7, FACTION_STANDING_LABEL8 = "Revered", "Exalted"
local function Told(id)
    local faction = rep[id]
    if not faction then return nil end
    return { factionID = id, name = faction.name, reaction = faction.reaction, currentStanding = faction.value,
        currentReactionThreshold = faction.low, nextReactionThreshold = faction.high }
end
local function Game()
    if old then
        C_Reputation = nil
        -- name, description, standing, where its bar begins and ends, and the value
        function GetFactionInfoByID(id)
            local faction = rep[id]
            if faction then return faction.name, "", faction.reaction, faction.low, faction.high, faction.value end
        end
    else
        C_Reputation = { GetFactionDataByID = Told }
        GetFactionInfoByID = nil
    end
end

--------------------------------------------------------------------------------------
-- The addon, and what is done to it
--------------------------------------------------------------------------------------

local FILES = { "Locales/Locales.lua", "BGWinRate.lua", "Theme.lua", "Match.lua", "Reputation.lua" }

-- The addon's files run, as at a login or after a /reload: what it stored is still there
local function Load(reload, more)
    timers, tickers, frames, made = {}, {}, {}, {}
    SlashCmdList = {}
    ns = {}
    Game()
    for _, file in ipairs(FILES) do assert(loadfile(file))("BGWinRate", ns) end
    for _, file in ipairs(more or {}) do assert(loadfile(file))("BGWinRate", ns) end
    Fire("ADDON_LOADED", "BGWinRate")
    Fire("PLAYER_ENTERING_WORLD", not reload, reload or false)
end

-- A login out in the world, as a player of the Horde. Neutral with every faction of a
-- battleground, 1,000 into it.
local function Start(side, more)
    now, lines, old = 1000, {}, false
    world = { side = side or 0, me = "Mark" }
    rep = {}
    for id, name in pairs({ [889] = "Warsong Outriders", [890] = "Silverwing Sentinels", [510] = "The Defilers",
        [509] = "The League of Arathor", [2798] = "Darkspear Raiders", [2799] = "Theramore Expeditionary Force",
        [729] = "Frostwolf Clan", [730] = "Stormpike Guard" }) do
        rep[id] = { name = name, value = 1000, reaction = 4, low = 0, high = 3000 }
    end
    BGWinRateDB = { platesDone = true }
    Load(false, more)
end

local function Enter(map)
    world.map = MAPS[map]
    Fire("PLAYER_ENTERING_WORLD", false, false)
    Pass(3)                                 -- the scoreboard is read: our side is known
end

local function Gain(id, amount) rep[id].value = rep[id].value + amount end

-- The match ends: `won` by our side or by the other
local function End(won)
    Fire("PVP_MATCH_COMPLETE", won and world.side or 1 - world.side)
    Pass(1)
end

local function Leave()
    world.map = nil
    Fire("PLAYER_ENTERING_WORLD", false, false)
end

-- A whole game: entered, played to its end and left
local function Play(map, id, amount, won)
    Enter(map)
    Gain(id, amount)
    End(won)
    Leave()
end

local function Slash(msg) lines = {} SlashCmdList.BGWINRATE(msg) return table.concat(lines, "\n") end

local failed, ran = 0, 0
local function test(name, fn)
    ran = ran + 1
    local ok, err = pcall(fn)
    if not ok then
        failed = failed + 1
        say("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end

local function eq(got, want)
    if got ~= want then error(("got %s, wanted %s"):format(tostring(got), tostring(want)), 2) end
end

local function has(text, part)
    if not (type(text) == "string" and text:find(part, 1, true)) then
        error(("got %s, wanted it to say: %s"):format(tostring(text), part), 2)
    end
end

local function lacks(text, part)
    if type(text) == "string" and text:find(part, 1, true) then
        error(("got %s, wanted it not to say: %s"):format(tostring(text), part), 2)
    end
end

local DI, WSG, AB, AV = 2997, 489, 529, 30

--------------------------------------------------------------------------------------
-- What a game gave
--------------------------------------------------------------------------------------

test("a game won and played to its end: what it gave stands on the match in the log", function()
    Start()
    Play("di", 2798, 99, true)
    local log = ns.Log()
    eq(#log, 1)
    eq(log[1].won, true)
    eq(log[1].rep, 99)
    eq(log[1].faction, 2798)
end)

test("what comes after the end of the match and before leaving is counted too", function()
    Start()
    Enter("di")
    Gain(2798, 66)
    End(true)
    Gain(2798, 33)
    Leave()
    eq(ns.Log()[1].rep, 99)
end)

test("reputation got out in the world, before the game, is not the game's", function()
    Start()
    Gain(2798, 500)
    Play("di", 2798, 55, false)
    eq(ns.Log()[1].rep, 55)
end)

test("a game left before its end is not counted", function()
    Start()
    Enter("di")
    Gain(2798, 30)
    Leave()
    eq(#ns.Log(), 0)
    eq(ns.Reputation(DI).games, nil)
end)

test("a lost game that gave nothing is measured, as nothing", function()
    Start()
    Play("wsg", 889, 0, false)
    eq(ns.Log()[1].rep, 0)
    eq(ns.Log()[1].faction, 889)
end)

test("the game does not tell the reputation: nothing is measured", function()
    Start()
    rep[2798] = nil
    Play("di", 2798 + 1, 99, true)
    eq(#ns.Log(), 1)
    eq(ns.Log()[1].rep, nil)
end)

test("a player of the Alliance earns with the Alliance's faction", function()
    Start(1)
    Play("ab", 509, 80, true)
    eq(ns.Log()[1].rep, 80)
    eq(ns.Log()[1].faction, 509)
end)

test("each battleground has its own faction", function()
    Start()
    Play("wsg", 889, 105, true)
    Play("ab", 510, 100, true)
    Play("di", 2798, 99, true)
    Play("av", 729, 300, true)
    local log = ns.Log()
    eq(log[1].faction, 889)
    eq(log[2].faction, 510)
    eq(log[3].faction, 2798)
    eq(log[4].faction, 729)
    eq(log[4].rep, 300)
end)

test("after a /reload in the match the reputation of its beginning is still known", function()
    Start()
    Enter("di")
    Gain(2798, 40)
    Load(true)
    Pass(3)
    Gain(2798, 59)
    End(true)
    Leave()
    eq(ns.Log()[1].rep, 99)
end)

test("a game straight after another is measured from its own beginning", function()
    Start()
    Enter("di")
    Gain(2798, 99)
    End(true)
    Enter("ab")                             -- from one battleground into the next
    Gain(510, 70)
    End(false)
    Leave()
    eq(ns.Log()[1].rep, 99)
    eq(ns.Log()[2].rep, 70)
    eq(ns.Log()[2].faction, 510)
end)

test("a game left early does not give what it gave to the game before it", function()
    Start()
    local told = rep[2798]
    rep[2798] = nil                         -- of the first game the reputation is not told
    Play("di", 2799, 0, true)
    rep[2798] = told
    Enter("di")
    Gain(2798, 30)
    Leave()
    eq(#ns.Log(), 1)
    eq(ns.Log()[1].rep, nil)
end)

test("another character logs in after the game: its reputation is not the game's", function()
    Start()
    Enter("di")
    Gain(2798, 99)
    End(true)
    world.map, world.me = nil, "Alt"        -- logged out in the battleground, and in again as another
    rep[2798].value = 5000
    Load(false)
    eq(#ns.Log(), 1)
    eq(ns.Log()[1].rep, nil)
end)

test("at Exalted a game is not measured: there is nothing left to earn", function()
    Start()
    rep[2798].value, rep[2798].reaction, rep[2798].low, rep[2798].high = 42000, 8, 42000, 43000
    Play("di", 2798, 0, true)
    eq(ns.Log()[1].rep, nil)
end)

test("a game that tells reputation the old way is read too", function()
    Start()
    old = true
    Load(true)
    Play("di", 2798, 99, true)
    eq(ns.Log()[1].rep, 99)
    local info = ns.Reputation(DI)
    eq(info.value, 1099)
    eq(info.name, "Darkspear Raiders")
    eq(info.label, "Neutral")
    eq(info.have, 1099)
    eq(info.of, 3000)
end)

--------------------------------------------------------------------------------------
-- How many games to Exalted
--------------------------------------------------------------------------------------

test("the games to Exalted: by what the games gave, won and lost alike", function()
    Start()
    Play("di", 2798, 99, true)
    Play("di", 2798, 99, true)
    Play("di", 2798, 99, true)
    Play("di", 2798, 66, false)
    Play("di", 2798, 55, false)
    local info = ns.Reputation(DI)
    eq(info.faction, 2798)
    eq(info.value, 1418)
    eq(info.need, 40582)
    eq(info.wins, 3)
    eq(info.losses, 2)
    eq(info.won, 99)
    eq(info.lost, 60.5)
    eq(info.games, 5)
    eq(info.each, 83.6)                     -- of the five games, not of the two averages
    eq(info.left, 486)                      -- 40,582 at 83.6 a game: 485 games do not reach it
end)

test("only wins measured: the games are counted by what a win gives", function()
    Start()
    Play("di", 2798, 99, true)
    local info = ns.Reputation(DI)
    eq(info.won, 99)
    eq(info.lost, nil)
    eq(info.left, 414)                      -- 40,901 at 99 a game
end)

test("the games of another battleground are not counted in", function()
    Start()
    Play("ab", 510, 100, true)
    Play("di", 2798, 60, false)
    local info = ns.Reputation(DI)
    eq(info.games, 1)
    eq(info.each, 60)
    eq(ns.Reputation(AB).each, 100)
end)

test("the games of a character of the other side are not counted in", function()
    Start(1)
    Play("di", 2799, 120, true)
    world.side = 0
    Load(false)
    Play("di", 2798, 60, false)
    local info = ns.Reputation(DI)
    eq(info.faction, 2798)
    eq(info.games, 1)
    eq(info.each, 60)
end)

test("no game measured: what is missing is known, the games are not", function()
    Start()
    local info = ns.Reputation(DI)
    eq(info.value, 1000)
    eq(info.need, 41000)
    eq(info.games, nil)
    eq(info.left, nil)
end)

test("only games that gave nothing: no number of games", function()
    Start()
    Play("wsg", 889, 0, false)
    local info = ns.Reputation(WSG)
    eq(info.games, 1)
    eq(info.each, 0)
    eq(info.left, nil)
end)

test("at Exalted nothing is missing", function()
    Start()
    Play("di", 2798, 99, true)
    rep[2798].value, rep[2798].reaction, rep[2798].low, rep[2798].high = 42010, 8, 42000, 43000
    local info = ns.Reputation(DI)
    eq(info.exalted, true)
    eq(info.need, 0)
    eq(info.left, nil)
end)

test("the standing reads as the bar of the game does", function()
    Start()
    rep[2798].value, rep[2798].reaction, rep[2798].low, rep[2798].high = 4468, 5, 3000, 9500
    local info = ns.Reputation(DI)
    eq(info.label, "Friendly")
    eq(info.have, 1468)
    eq(info.of, 6500)                       -- the ends the game tells, not those of a list
    eq(info.need, 37532)
end)

test("the game tells no ends of the bar: they are those of the standing", function()
    Start()
    rep[2798].value, rep[2798].reaction, rep[2798].low, rep[2798].high = 10000, 6, nil, nil
    local info = ns.Reputation(DI)
    eq(info.label, "Honored")
    eq(info.have, 1000)
    eq(info.of, 12000)
end)

test("the game tells no standing: it is the one the reputation lies in", function()
    Start()
    rep[2798].value, rep[2798].reaction, rep[2798].low, rep[2798].high = 21500, nil, nil, nil
    local info = ns.Reputation(DI)
    eq(info.label, "Revered")
    eq(info.have, 500)
    eq(info.of, 21000)
    eq(info.exalted, false)
end)

test("a faction the game does not tell of: no value, and no error", function()
    Start()
    rep[729] = nil
    local info = ns.Reputation(AV)
    eq(info.faction, 729)
    eq(info.value, nil)
    eq(info.left, nil)
end)

test("not a battleground with a faction: nothing", function()
    Start()
    eq(ns.Reputation(1), nil)
end)

--------------------------------------------------------------------------------------
-- Told in the chat
--------------------------------------------------------------------------------------

test("after a game the chat tells what it gave and how many games are left", function()
    Start()
    lines = {}
    Play("di", 2798, 99, true)
    local text = table.concat(lines, "\n")
    has(text, "Darkspear Raiders: +99 this game.")
    has(text, "Neutral 1,099 of 3,000.")
    has(text, "40,901 more to Exalted: about 414 games.")
    has(text, "A win gives 99.")
end)

test("with wins and losses measured the chat tells both", function()
    Start()
    Play("di", 2798, 99, true)
    lines = {}
    Play("di", 2798, 61, false)
    local text = table.concat(lines, "\n")
    has(text, "Darkspear Raiders: +61 this game.")
    has(text, "A win gives 99, a loss 61.")
    has(text, "40,840 more to Exalted: about 511 games.")       -- at 80 a game
end)

test("only losses measured: the chat tells what a loss gives", function()
    Start()
    lines = {}
    Play("di", 2798, 55, false)
    has(table.concat(lines, "\n"), "A loss gives 55.")
end)

test("a game that gave nothing: the chat says so, and names no number of games", function()
    Start()
    lines = {}
    Play("wsg", 889, 0, false)
    local text = table.concat(lines, "\n")
    has(text, "Warsong Outriders: +0 this game.")
    has(text, "41,000 more to Exalted.")
    lacks(text, "about")
end)

test("with the line switched off the chat tells nothing, and the game is measured all the same", function()
    Start()
    BGWinRateDB.options.repLine = false
    lines = {}
    Play("di", 2798, 99, true)
    lacks(table.concat(lines, "\n"), "this game")
    eq(ns.Log()[1].rep, 99)
end)

test("a game left early: the chat tells nothing of reputation", function()
    Start()
    lines = {}
    Enter("di")
    Gain(2798, 30)
    Leave()
    lacks(table.concat(lines, "\n"), "this game")
end)

test("the game that reaches Exalted: the chat says Exalted, and no games", function()
    Start()
    rep[2798].value, rep[2798].low, rep[2798].high, rep[2798].reaction = 41950, 21000, 42000, 7
    lines = {}
    Enter("di")
    Gain(2798, 60)
    rep[2798].reaction, rep[2798].low, rep[2798].high = 8, 42000, 43000
    End(true)
    Leave()
    local text = table.concat(lines, "\n")
    has(text, "Darkspear Raiders: +60 this game.")
    has(text, "Exalted")
    lacks(text, "more to Exalted")
end)

test("/bgwr rep tells of all four battlegrounds", function()
    Start()
    Play("di", 2798, 99, true)
    local text = Slash("rep")
    has(text, "Warsong Gulch")
    has(text, "Warsong Outriders: Neutral 1,000 of 3,000.")
    has(text, "The Defilers: Neutral 1,000 of 3,000.")
    has(text, "Darkspear Raiders: Neutral 1,099 of 3,000.")
    has(text, "40,901 more to Exalted: about 414 games.")
    has(text, "Frostwolf Clan: Neutral 1,000 of 3,000.")
    has(text, "41,000 more to Exalted. No game was measured yet.")
end)

test("/bgwr rep of a faction the game does not tell of says so", function()
    Start()
    rep[729] = nil
    has(Slash("rep"), "Alterac Valley: the game does not tell the reputation.")
end)

test("/bgwr rep as a player of the Alliance tells of the Alliance's factions", function()
    Start(1)
    local text = Slash("rep")
    has(text, "Silverwing Sentinels")
    has(text, "The League of Arathor")
    has(text, "Theramore Expeditionary Force")
    has(text, "Stormpike Guard")
    lacks(text, "Frostwolf")
end)

test("without Reputation.lua, new while the game runs: matches go on, and /bgwr rep says what to do", function()
    Start()
    FILES = { "Locales/Locales.lua", "BGWinRate.lua", "Theme.lua", "Match.lua" }
    local ok, err = pcall(function()
        Load(true, { "Pages.lua" })
        Play("di", 2798, 99, true)
        eq(#ns.Log(), 1)
        eq(ns.Log()[1].rep, nil)
        has(Slash("rep"), "quit the game and start it again")
        for _, page in ipairs(ns.Pages) do
            if page.name == "Reputation" then error("a page for reputation, and nothing to fill it") end
        end
    end)
    FILES = { "Locales/Locales.lua", "BGWinRate.lua", "Theme.lua", "Match.lua", "Reputation.lua" }
    if not ok then error(err, 0) end
end)

--------------------------------------------------------------------------------------
-- The page of the window
--------------------------------------------------------------------------------------

-- The page built, and every text on it that is shown
local function PageTexts()
    local page
    for _, each in ipairs(ns.Pages) do
        if each.name == "Reputation" then page = each end
    end
    assert(page, "no page called Reputation")
    made = {}
    local synced = {}
    local kit = { width = 720, opt = BGWinRateDB.options, Changed = function() end }
    kit.Add = function(control) synced[#synced + 1] = control return control end
    kit.Live = kit.Add
    page.Build(Widget(), kit)
    for _, control in ipairs(synced) do control.Sync() end
    local texts = {}
    for _, widget in ipairs(made) do
        if type(widget.text) == "string" and widget.shown then texts[#texts + 1] = widget.text end
    end
    return table.concat(texts, "\n"), synced
end

test("the window has a page for reputation, after that of the matches", function()
    Start(0, { "Pages.lua" })
    local names = {}
    for i, page in ipairs(ns.Pages) do names[i] = page.name end
    eq(names[3], "Matches")
    eq(names[4], "Reputation")
end)

test("the page shows each battleground with its faction, the standing and the games left", function()
    Start(0, { "Pages.lua" })
    Play("di", 2798, 99, true)
    Play("di", 2798, 61, false)
    local text = PageTexts()
    has(text, "Darkspear Islands")
    has(text, "Darkspear Raiders")
    has(text, "Neutral 1,160 of 3,000")
    has(text, "511")
    has(text, "games to Exalted")
    has(text, "A win gives 99, a loss 61.")
    has(text, "2 games measured")
    has(text, "Warsong Outriders")
    has(text, "The Defilers")
    has(text, "Frostwolf Clan")
end)

test("the page says of a battleground without a measured game that it is not measured yet", function()
    Start(0, { "Pages.lua" })
    local text = PageTexts()
    has(text, "not measured yet")
    has(text, "41,000 more to Exalted")
    lacks(text, "games measured")
end)

test("the page of a player at Exalted says Exalted, and no games", function()
    Start(0, { "Pages.lua" })
    for _, faction in pairs(rep) do faction.value, faction.reaction, faction.low, faction.high = 42500, 8, 42000, 43000 end
    local text = PageTexts()
    has(text, "Exalted")
    lacks(text, "games to Exalted")
    lacks(text, "not measured yet")
end)

-- The bars of the page in this colour: at the foot the colour made deeper, at the head no
-- darker than it is, and lighter than the foot
local function Wearing(r, g, b)
    local function Near(a, c) return math.abs(a - c) < 1e-9 end
    local count = 0
    for _, widget in ipairs(made) do
        local way, foot, head = unpack(rawget(widget, "gradient") or {})
        if way == "VERTICAL" then
            local deep = (foot[1] + foot[2] + foot[3]) / (r + g + b)
            if deep <= 1 and Near(foot[1], deep * r) and Near(foot[2], deep * g) and Near(foot[3], deep * b)
                and head[1] >= r and head[2] >= g and head[3] >= b and head[2] > foot[2] then
                count = count + 1
            end
        end
    end
    return count
end

test("the bar of a standing has the colour of the game's own: yellow at Neutral, green from Friendly on", function()
    Start()
    local r, g, b = ns.RepColor({ standing = 4 })
    eq(r, 0.9) eq(g, 0.7) eq(b, 0)
    for standing = 5, 8 do
        r, g, b = ns.RepColor({ standing = standing })
        eq(r, 0) eq(g, 0.6) eq(b, 0.1)
    end
    eq(ns.RepColor({}), nil)
end)

test("a game that tells the colours of its bar is believed, standing by standing", function()
    Start()
    FACTION_BAR_COLORS = { [6] = { r = 0.1, g = 0.2, b = 0.3 }, [7] = "green" }
    local ok, err = pcall(function()
        local r, g, b = ns.RepColor({ standing = 6 })
        eq(r, 0.1) eq(g, 0.2) eq(b, 0.3)
        r, g, b = ns.RepColor({ standing = 7 })
        eq(r, 0) eq(g, 0.6) eq(b, 0.1)
        r, g, b = ns.RepColor({ standing = 4 })
        eq(r, 0.9) eq(g, 0.7) eq(b, 0)
    end)
    FACTION_BAR_COLORS = nil
    if not ok then error(err, 0) end
end)

test("the bars of the page wear the colour of the standing, and change it with the standing", function()
    Start(0, { "Pages.lua" })
    local _, synced = PageTexts()
    eq(Wearing(0.9, 0.7, 0), 4)
    eq(Wearing(0, 0.6, 0.1), 0)
    local raiders = rep[2798]
    raiders.value, raiders.reaction, raiders.low, raiders.high = 10000, 6, 9000, 21000
    for _, control in ipairs(synced) do control.Sync() end
    eq(Wearing(0.9, 0.7, 0), 3)
    eq(Wearing(0, 0.6, 0.1), 1)
end)

test("the bar of a battleground the game tells no reputation of stays gold", function()
    Start(0, { "Pages.lua" })
    rep[2798] = nil
    PageTexts()
    eq(Wearing(0.9, 0.7, 0), 3)
    eq(Wearing(0, 0.6, 0.1), 0)
    eq(Wearing(232 / 255, 176 / 255, 74 / 255), 1)
end)

test("the switch of the page turns the line of the chat off", function()
    Start(0, { "Pages.lua" })
    local _, synced = PageTexts()
    local switch
    for _, control in ipairs(synced) do
        if control.scripts and control.scripts.OnClick then switch = control end
    end
    assert(switch, "no switch on the page")
    eq(BGWinRateDB.options.repLine, true)
    switch.scripts.OnClick(switch)
    eq(BGWinRateDB.options.repLine, false)
end)

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
