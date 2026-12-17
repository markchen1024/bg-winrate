-- The list of a team, in the tooltip of the team line: what stands beside a player whose
-- win rate is not known, and why it is not. The addon's own files, against a game that
-- answers as it is told to.
-- From the addon's folder, with Lua 5.1:  lua tests/teamlist.lua

--------------------------------------------------------------------------------------
-- A game: a clock, frames that take any call, a scoreboard, nameplates and statistics
--------------------------------------------------------------------------------------

local now, timers, tickers, frames
local me, players               -- our name, and [name] = { side, played, won, silent, guild, rank } of everybody else
local myRank                    -- our PvP rank
local myGuild
local shown, plates             -- [unit] = the name of the player whose nameplate it is, and that nameplate
local compared                  -- the player the game was last asked about
local cursor                    -- where the mouse is, from the left
local tip                       -- the lines of the tooltip: { left, right }, or { text }
local ns

local say = print
function print() end            -- what the addon writes to the chat is not looked at here

-- Stands for a frame, a texture or a text: takes any call
local Widget
do
    local methods = {}
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.SetFont() return true end
    function methods.GetCenter() return 500, 100 end
    for _, name in ipairs({ "CreateTexture", "CreateFontString" }) do
        methods[name] = function() return Widget() end
    end
    for _, name in ipairs({ "GetStringWidth", "GetEffectiveScale", "GetFrameLevel" }) do
        methods[name] = function() return 1 end
    end
    local function Nothing() end
    local meta = { __index = function(_, key) return methods[key] or Nothing end }
    function Widget() return setmetatable({ scripts = {}, events = {} }, meta) end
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
function GameTooltip:SetOwner() tip = {} end
function GameTooltip:AddDoubleLine(left, right) tip[#tip + 1] = { left, right } end
function GameTooltip:AddLine(text) tip[#tip + 1] = { text } end
-- What the addon lays behind the tooltip, and what it asked to be told of it
local grounds, hooked
function GameTooltip:CreateTexture(_, layer)
    local ground = Widget()
    ground.layer, ground.shown, ground.points = layer, true, {}
    function ground:SetColorTexture(_, _, _, alpha) self.alpha = alpha end
    function ground:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function ground:Show() self.shown = true end
    function ground:Hide() self.shown = false end
    function ground:SetShown(on) self.shown = on and true or false end
    grounds[#grounds + 1] = ground
    return ground
end
function GameTooltip:HookScript(name, fn) hooked[name] = fn end
-- The game tells whoever asked that the tooltip is gone
function GameTooltip:Hide()
    if hooked.OnHide then hooked.OnHide(self) end
end

STANDARD_TEXT_FONT = "font"
function wipe(t) for key in pairs(t) do t[key] = nil end return t end
function GetTime() return now end
function time() return math.floor(now) end
function CreateColor(...) return { ... } end
function GetCursorPosition() return cursor, 0 end
C_Timer = {
    After = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn } end,
    NewTicker = function(seconds, fn) tickers[#tickers + 1] = { at = now + seconds, every = seconds, fn = fn } end,
}

function IsInInstance() return true, "pvp" end
function GetInstanceInfo() return "Warsong Gulch", "pvp", 0, "", 10, 0, false, 489 end
function InCombatLockdown() return false end

-- We are "player"; the others have a unit while their nameplate is on the screen
local function NameOf(unit)
    if unit == "player" then return me end
    local n = tonumber(unit:match("^raid(%d+)$"))
    if not n then return shown[unit] end
    -- Our own team is our raid, wherever they are
    local team = { me }
    for name, player in pairs(players) do
        if player.side == 0 then team[#team + 1] = name end
    end
    table.sort(team)
    return team[n]
end
local function SideOf(unit)
    local name = NameOf(unit)
    if name == me then return 0 end
    return name and players[name].side
end
function UnitName(unit) return NameOf(unit) end
function UnitExists(unit) return NameOf(unit) ~= nil end
function UnitIsPlayer(unit) return NameOf(unit) ~= nil end
function UnitIsUnit(a, b) return NameOf(a) ~= nil and NameOf(a) == NameOf(b) end
function UnitGUID(unit) return NameOf(unit) and "guid of " .. NameOf(unit) end
function UnitLevel(unit) return NameOf(unit) and 60 end
function UnitClass(unit) if NameOf(unit) then return "Warrior", "WARRIOR" end end
function UnitCanAttack(_, unit) return SideOf(unit) == 1 end
function UnitFactionGroup(unit)
    local side = SideOf(unit)
    return side == 0 and "Horde" or side == 1 and "Alliance" or nil
end
C_NamePlate = { GetNamePlateForUnit = function(unit) return plates[unit] end }

-- The guild is told of a player who is near, and whether one is of our own guild of the raid
local function GuildOf(unit)
    local name = NameOf(unit)
    if name == me then return myGuild end
    return name and players[name].guild
end
function GetGuildInfo(unit) if not unit:find("^raid") then return GuildOf(unit) end end
function UnitIsInMyGuild(unit) return myGuild ~= nil and GuildOf(unit) == myGuild end

-- The scoreboard has everybody, wherever they are: 0 Horde, 1 Alliance
local function Board()
    local names = {}
    for name in pairs(players) do names[#names + 1] = name end
    table.sort(names)
    local rows = { { name = me, faction = 0, classToken = "WARRIOR", honorLevel = myRank } }
    for _, name in ipairs(names) do
        rows[#rows + 1] = { name = name, faction = players[name].side, classToken = "WARRIOR",
            honorLevel = players[name].rank }
    end
    return rows
end
function GetNumBattlefieldScores() return #Board() end
C_PvP = { GetScoreInfo = function(i) return Board()[i] end }

-- The statistics of a player: battlegrounds played and won, "--" for one who played none.
-- Our own the game tells at once: 40 played, 20 won.
local PLAYED, WON = 839, 840
function GetStatisticsCategoryList() return {} end
function GetAchievementInfo(id)
    if id == PLAYED or id == WON then return id, "a statistic" end
end
function GetStatistic(id) return id == PLAYED and "40" or id == WON and "20" or "--" end
function GetComparisonStatistic(id)
    local player = compared and players[compared]
    if not (player and player.played) then return "--" end
    return tostring(id == PLAYED and player.played or id == WON and player.won or "--")
end
-- Asked about a player, the game answers a little later; about a silent one, never
function SetAchievementComparisonUnit(unit)
    local name = NameOf(unit)
    compared = name
    if players[name].silent then return end
    C_Timer.After(0.5, function() Fire("INSPECT_ACHIEVEMENT_READY", "guid of " .. name) end)
end
function ClearAchievementComparisonUnit() compared = nil end

--------------------------------------------------------------------------------------
-- The addon, and what is done to it
--------------------------------------------------------------------------------------

-- The addon as after a /reload, in a battleground just entered. We are Mark of the Horde,
-- side 0; `others` are on the scoreboard with us.
local function Start(others, guild, rank)
    myGuild, myRank = guild, rank
    now, timers, tickers, frames = 1000, {}, {}, {}
    me, players, shown, plates, compared, cursor, tip = "Mark", others, {}, {}, nil, 0, {}
    grounds, hooked = {}, {}
    BGWinRateDB = { platesDone = true }     -- the friendly nameplates were switched on long ago
    SlashCmdList = {}
    ns = {}
    for _, file in ipairs({ "Locales/Locales.lua", "BGWinRate.lua", "Theme.lua", "Match.lua" }) do
        assert(loadfile(file))("BGWinRate", ns)
    end
    Fire("ADDON_LOADED", "BGWinRate")
    Fire("PLAYER_ENTERING_WORLD", false, false)
    Pass(2)                                 -- the scoreboard is read, and the team line stands
end

-- A player comes near: their nameplate is on the screen
local function Show(name)
    local n = 1
    while shown["nameplate" .. n] do n = n + 1 end
    local unit = "nameplate" .. n
    shown[unit], plates[unit] = name, { GetFrameLevel = function() return 1 end }
    Fire("NAME_PLATE_UNIT_ADDED", unit)
end

-- The tooltip of the team line with the mouse over the half of one side: ours is on the left
local function List(side)
    cursor = side == 0 and 0 or 1000
    local line = ns.TeamLine()
    line.scripts.OnEnter(line)
    return tip
end

-- What stands beside a player's name in the list of their side
local function Beside(side, name)
    for i, row in ipairs(List(side)) do
        if i > 1 and row[2] and row[1]:find(name, 1, true) then return row[2] end
    end
end

-- The players of a side in the order of the list
local function Names(side)
    local names = {}
    for i, row in ipairs(List(side)) do
        for name in pairs(players) do
            if i > 1 and row[2] and row[1]:find(name, 1, true) then names[#names + 1] = name end
        end
    end
    return names
end

-- Whether a dot stands after a player's name, for a group of one guild
local function Dotted(side, name)
    for i, row in ipairs(List(side)) do
        if i > 1 and row[2] and row[1]:find(name, 1, true) then return row[1]:find("Circle", 1, true) ~= nil end
    end
end

-- Whether a line under the list says this
local function Told(side, part)
    for _, row in ipairs(List(side)) do
        if not row[2] and row[1]:find(part, 1, true) then return true end
    end
    return false
end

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

--------------------------------------------------------------------------------------
-- Beside a player without a win rate: why there is none
--------------------------------------------------------------------------------------

test("the game answered, and the player has played no battleground: no games", function()
    Start({ Anna = { side = 1 } })
    Show("Anna")
    Pass(5)
    has(Beside(1, "Anna"), "no games")
end)

test("the nameplate was never on the screen: not nearby", function()
    Start({ Bert = { side = 1, played = 30, won = 15 } })
    Pass(5)
    has(Beside(1, "Bert"), "not nearby")
end)

test("on the screen, and the game was not asked yet: waiting", function()
    Start({ Cora = { side = 1, played = 30, won = 15 } })
    Show("Cora")
    has(Beside(1, "Cora"), "waiting")
end)

test("the game was asked and did not answer: no answer", function()
    Start({ Erik = { side = 1, silent = true } })
    Show("Erik")
    Pass(5)
    has(Beside(1, "Erik"), "no answer")
end)

test("the enemies are switched off in the settings: off in settings, near or not", function()
    Start({ Fred = { side = 1, played = 30, won = 15 }, Gina = { side = 1, played = 30, won = 15 } })
    BGWinRateDB.options.enemies = false
    Show("Fred")
    Pass(5)
    has(Beside(1, "Fred"), "off in settings")
    has(Beside(1, "Gina"), "off in settings")
end)

test("with the enemies switched off a teammate is asked about as ever", function()
    Start({ Hans = { side = 0, played = 30, won = 15 }, Ines = { side = 0, played = 30, won = 15 } })
    BGWinRateDB.options.enemies = false
    Show("Hans")
    Pass(5)
    has(Beside(0, "Hans"), "50%")
    has(Beside(0, "Ines"), "not nearby")
end)

test("the game blocked the queries: no answer, and a line under the list says so", function()
    Start({ Jana = { side = 1, played = 30, won = 15 } })
    Fire("ADDON_ACTION_BLOCKED", "BGWinRate", "SetAchievementComparisonUnit()")
    Show("Jana")
    Pass(5)
    has(Beside(1, "Jana"), "no answer")
    eq(Told(1, "The game blocked the queries."), true)
end)

--------------------------------------------------------------------------------------
-- Under the list, and its order
--------------------------------------------------------------------------------------

test("a line under the list says why a player not nearby is not known", function()
    Start({ Bert = { side = 1, played = 30, won = 15 } })
    eq(Told(1, "Not nearby:"), true)
end)

test("with everybody known there is no such line", function()
    Start({ Ivy = { side = 1, played = 30, won = 15 } })
    Show("Ivy")
    Pass(5)
    has(Beside(1, "Ivy"), "50%")
    eq(Told(1, "Not nearby:"), false)
end)

test("the order: win rates, no games, waiting, no answer, not nearby", function()
    Start({
        Ivy = { side = 1, played = 30, won = 15 }, Anna = { side = 1 }, Erik = { side = 1, silent = true },
        Cora = { side = 1, played = 30, won = 15 }, Bert = { side = 1, played = 30, won = 15 },
    })
    Show("Ivy")
    Show("Anna")
    Show("Erik")
    Pass(9)
    Show("Cora")
    eq(table.concat(Names(1), " "), "Ivy Anna Cora Erik Bert")
end)

--------------------------------------------------------------------------------------
-- Behind the list
--------------------------------------------------------------------------------------

test("nothing is laid behind the tooltip until the list is shown", function()
    Start({ Anna = { side = 1 } })
    eq(#grounds, 0)
end)

--------------------------------------------------------------------------------------
-- Players of one guild
--------------------------------------------------------------------------------------

-- The groups of a side: "guild: names; guild: names", the largest first
local function Grouped(kind)
    local told = {}
    for i, group in ipairs(ns.Groups(kind).list) do told[i] = group.guild .. ": " .. table.concat(group.names, ", ") end
    return table.concat(told, "; ")
end

-- All of them come near and answer, and the groups are told anew
local function Meet()
    for name in pairs(players) do
        Show(name)
        Pass(3)
    end
    Pass(6)
end

test("you and one more of your guild are a group", function()
    Start({ Anna = { side = 0, guild = "Ours" }, Bea = { side = 0, guild = "Others" } }, "Ours")
    Meet()
    eq(Grouped("with"), "Ours: Anna, Mark")
    eq(Dotted(0, "Anna"), true)
    eq(Dotted(0, "Mark"), true)
    eq(Dotted(0, "Bea"), false)
    eq(Told(0, "or 2 of your own"), true)
end)

test("two of another guild are none, with us or against us", function()
    Start({ Anna = { side = 0, guild = "Others" }, Bea = { side = 0, guild = "Others" },
        Cora = { side = 1, guild = "Theirs" }, Dora = { side = 1, guild = "Theirs" } }, "Ours")
    Meet()
    eq(Grouped("with"), "")
    eq(Grouped("vs"), "")
end)

test("three of another guild stand before two of ours", function()
    Start({ Anna = { side = 0, guild = "Ours" }, Bea = { side = 0, guild = "Others" }, Cora = { side = 0, guild = "Others" },
        Dora = { side = 0, guild = "Others" } }, "Ours")
    Meet()
    eq(Grouped("with"), "Others: Bea, Cora, Dora; Ours: Anna, Mark")
end)

test("of our own guild the game tells before a player was seen", function()
    Start({ Anna = { side = 0, guild = "Ours" }, Bea = { side = 0, guild = "Others" } }, "Ours")
    Pass(6)
    eq(Grouped("with"), "Ours: Anna, Mark")
end)

test("alone of our guild, or without one, we are no group", function()
    Start({ Anna = { side = 0, guild = "Others" }, Bea = { side = 0 } }, "Ours")
    Meet()
    eq(Grouped("with"), "")
    Start({ Anna = { side = 0 }, Bea = { side = 0 } })
    Meet()
    eq(Grouped("with"), "")
end)

test("of the enemies it takes three, and the list says so without a word of our guild", function()
    Start({ Anna = { side = 1, guild = "Theirs" }, Bea = { side = 1, guild = "Theirs" }, Cora = { side = 1, guild = "Theirs" } }, "Ours")
    Meet()
    eq(Grouped("vs"), "Theirs: Anna, Bea, Cora")
    eq(Told(1, "3 or more players of one guild"), true)
    eq(Told(1, "of your own"), false)
end)

test("behind the list lies a ground that lets nothing through: under the team line stands the pad", function()
    Start({ Anna = { side = 1 } })
    List(1)
    eq(#grounds, 1)
    eq(grounds[1].layer, "BACKGROUND")
    eq(grounds[1].alpha, 1)
    eq(grounds[1].shown, true)
end)

test("the ground lies within the border of the tooltip, whose corners are round", function()
    Start({ Anna = { side = 1 } })
    List(1)
    local points = grounds[1].points
    eq(#points, 2)
    eq(table.concat(points[1], " "), "TOPLEFT 4 -4")
    eq(table.concat(points[2], " "), "BOTTOMRIGHT -4 4")
end)

test("the ground is laid once, however often the list is shown", function()
    Start({ Anna = { side = 1 } })
    List(1)
    List(0)
    List(1)
    eq(#grounds, 1)
    eq(grounds[1].shown, true)
end)

test("the ground goes with the list: the tooltip of anything else is the game's own", function()
    Start({ Anna = { side = 1 } })
    List(1)
    local line = ns.TeamLine()
    line.scripts.OnLeave(line)
    eq(grounds[1].shown, false)
    List(1)
    eq(grounds[1].shown, true)
end)

test("the pad of the callouts is of its whole size until the settings say otherwise", function()
    Start({})
    eq(BGWinRateDB.options.calloutScale, 100)
end)

test("the pad of the callouts has no place of its own until it is dragged", function()
    Start({})
    eq(BGWinRateDB.options.calloutAt, "")
end)

test("/bgwr texts writes down what it finds where the addon keeps what it knows", function()
    Start({})
    strtrim = strtrim or function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
    eq(BGWinRateDB.texts.dump, nil)
    SlashCmdList.BGWINRATE("texts")
    eq(type(BGWinRateDB.texts.dump), "table")
    eq(BGWinRateDB.texts.dumpAt, time())
end)

--------------------------------------------------------------------------------------
-- The PvP rank: the scoreboard has it of everybody, as their honor level
--------------------------------------------------------------------------------------

-- The line of a player in the list of their side
local function Line(side, name)
    for i, row in ipairs(List(side)) do
        if i > 1 and row[2] and row[1]:find(name, 1, true) then return row[1] end
    end
end

-- What the team line was last told of both teams
local function Sides()
    local line, told = ns.TeamLine(), nil
    local Show2 = line.Show2
    function line.Show2(_, data) told = data end
    ns.UpdateTeams()
    line.Show2 = Show2
    return told
end

test("the list has the rank of every player before the name, of those never near too", function()
    Start({ Anna = { side = 1, rank = 7 }, Bert = { side = 1, rank = 3 } }, nil, 5)
    has(Line(1, "Anna"), "|A:UI-Character-Info-Honor-Icon-7:14:14|a")
    has(Line(1, "Anna"), "7|r")
    has(Line(1, "Bert"), "|A:UI-Character-Info-Honor-Icon-3:14:14|a")
    has(Line(0, "Mark"), "|A:UI-Character-Info-Honor-Icon-5:14:14|a")
    eq(Line(1, "Anna"):find("Honor-Icon", 1, true) < Line(1, "Anna"):find("Anna", 1, true), true)
end)

-- In the tests every text is 1 wide, so a digit is too: no icon and no two digits are 16
test("who has no rank has the room of one, so that what follows stands in a row", function()
    Start({ Anna = { side = 1, rank = 12 }, Bert = { side = 1, rank = 3 }, Cleo = { side = 1, rank = 0 } })
    has(Line(1, "Bert"), "Circle:1:1:")
    has(Line(1, "Cleo"), "Circle:1:16:")
    eq(Line(1, "Cleo"):find("Honor-Icon", 1, true), nil)
    eq(Line(1, "Anna"):find("Circle", 1, true), nil)
end)

test("a team of which nobody has a rank has no column for it", function()
    Start({ Anna = { side = 1, rank = 0 }, Bert = { side = 1 } }, nil, 4)
    eq(Line(1, "Anna"):find("Circle", 1, true), nil)
    eq(Line(1, "Bert"):find("Circle", 1, true), nil)
    for _, row in ipairs(List(1)) do eq(row[1] ~= "Average rank", true) end
end)

test("the list begins with the average of the team", function()
    Start({ Anna = { side = 1, rank = 7 }, Bert = { side = 1, rank = 4 }, Cleo = { side = 1, rank = 0 } })
    local row = List(1)[2]
    eq(row[1], "Average rank")
    has(row[2], "3.7")
    has(row[2], "Honor-Icon-4:")
end)

test("the team line is told the average rank of each team, who has none counted as none", function()
    Start({ Anna = { side = 1, rank = 7 }, Bert = { side = 1, rank = 4 }, Cleo = { side = 1, rank = 0 }, Dora = { side = 0, rank = 2 } }, nil, 9)
    local told = Sides()
    eq(("%.2f"):format(told[0].rank), "5.50")
    eq(("%.2f"):format(told[1].rank), "3.67")
end)

test("a rank the scoreboard does not tell is left out, and no rank at all is nothing", function()
    Start({ Anna = { side = 1, rank = 6 }, Bert = { side = 1 }, Dora = { side = 0 } })
    local told = Sides()
    eq(told[1].rank, 6)
    eq(told[0].rank, nil)
end)

test("switched off there is no rank, neither on the line nor in the list", function()
    Start({ Anna = { side = 1, rank = 7 } }, nil, 5)
    eq(BGWinRateDB.options.ranks, true)
    BGWinRateDB.options.ranks = false
    local told = Sides()
    eq(told[0].rank, nil)
    eq(told[1].rank, nil)
    eq(Line(1, "Anna"):find("Honor-Icon", 1, true), nil)
    eq(List(1)[2][1] ~= "Average rank", true)
end)

test("on the line the average has the icon of the rank it is nearest to", function()
    Start({})
    local line = ns.Theme.TeamLine(nil, UIParent)
    local function Told(i)
        local rank, told = line.ends[i].rank, {}
        function rank.icon.SetAtlas(_, atlas) told.atlas = atlas end
        function rank.icon.SetShown(_, on) told.shown = on end
        function rank.icon.SetAlpha(_, alpha) told.alpha = alpha end
        function rank.number.SetText(_, text) told.text = text end
        return told
    end
    local left, right = Told(1), Told(2)
    line.Show2(0, { [0] = { 58, 14, 16, rank = 6.44 }, [1] = { 52, 15, 15, rank = 0 } })
    eq(left.text, "6.4")
    eq(left.atlas, "UI-Character-Info-Honor-Icon-6")
    eq(left.shown, true)
    eq(left.alpha, 1)
    -- A team of nobody with a rank: dim, as a role nobody plays
    eq(right.text, "0")
    eq(right.atlas, "UI-Character-Info-Honor-Icon-1")
    eq(right.alpha < 1, true)
    line.Show2(0, { [0] = { 58, 14, 16 }, [1] = { 52, 15, 15, rank = 13.96 } })
    eq(left.text, "")
    eq(left.shown, false)
    eq(right.text, "14.0")
    eq(right.atlas, "UI-Character-Info-Honor-Icon-14")
end)

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
