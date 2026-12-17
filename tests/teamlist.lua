-- The list of a team, in the tooltip of the team line: what stands beside a player whose
-- win rate is not known, and why it is not. The addon's own files, against a game that
-- answers as it is told to.
-- From the addon's folder, with Lua 5.1:  lua tests/teamlist.lua

--------------------------------------------------------------------------------------
-- A game: a clock, frames that take any call, a scoreboard, nameplates and statistics
--------------------------------------------------------------------------------------

local now, timers, tickers, frames
local texts = {}                -- every text made, in its order: { text, parent }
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
    function methods.CreateTexture() return Widget() end
    function methods.CreateFontString(self)
        local text = Widget()
        text.parent = self
        texts[#texts + 1] = text
        return text
    end
    function methods.SetText(self, text) self.text = text end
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
    has(Line(1, "Anna"), "R7|r")
    has(Line(1, "Bert"), "R3|r")
    has(Line(0, "Mark"), "R5|r")
    eq(Line(1, "Anna"):find("R7", 1, true) < Line(1, "Anna"):find("Anna", 1, true), true)
end)

-- In the tests every text is 1 wide, so a digit and an R are too: no R and no two digits are 3
test("who has no rank has the room of one, so that what follows stands in a row", function()
    Start({ Anna = { side = 1, rank = 12 }, Bert = { side = 1, rank = 3 }, Cleo = { side = 1, rank = 0 } })
    has(Line(1, "Bert"), "Circle:1:1:")
    has(Line(1, "Cleo"), "Circle:1:3:")
    eq(Line(1, "Cleo"):find("R%d"), nil)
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
    eq(row[2], "R3.7")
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
    eq(Line(1, "Anna"):find("R7", 1, true), nil)
    eq(List(1)[2][1] ~= "Average rank", true)
end)

test("the bar of the line is shared between the teams as their win rates are", function()
    Start({})
    local line = ns.Theme.TeamLine(nil, UIParent)
    local wide = {}
    for i = 1, 2 do
        local bar = line.ends[i].bar
        function bar.SetWidth(_, width) wide[i] = width end
    end
    line.Show2(0, { [0] = { 60, 14, 16, rank = 6 }, [1] = { 40, 15, 15, rank = 5 } })
    eq(("%.2f"):format(wide[1] / (wide[1] + wide[2])), "0.60")
    -- With no win rate known yet: half each
    line.Show2(0, { [0] = { nil, 0, 16 }, [1] = { nil, 0, 15 } })
    eq(wide[1], wide[2])
end)

test("on the line the average stands as R and the number", function()
    Start({})
    local line = ns.Theme.TeamLine(nil, UIParent)
    local texts = {}
    for i = 1, 2 do
        local rank = line.ends[i].rank
        function rank.SetText(_, text) texts[i] = text end
    end
    line.Show2(0, { [0] = { 58, 14, 16, rank = 6.44 }, [1] = { 52, 15, 15, rank = 0 } })
    eq(texts[1], "R6.4")
    eq(texts[2], "R0")
    line.Show2(0, { [0] = { 58, 14, 16 }, [1] = { 52, 15, 15, rank = 13.96 } })
    eq(texts[1], "")
    eq(texts[2], "R14.0")
end)

--------------------------------------------------------------------------------------
-- The table of players in the settings: the rank they had when last met
--------------------------------------------------------------------------------------

-- The Players page, and what stands in its rows: one list of texts for each player, by name
local function Table()
    ns.UnitKey = ns.UnitKey or function() return "mark" end
    ns.Pages = nil
    assert(loadfile("Pages.lua"))("BGWinRate", ns)
    local page, first = Widget(), #texts + 1
    local kit = { width = 720, opt = BGWinRateDB.options, Changed = function() end }
    function kit.Add(widget) return widget end
    kit.Live = kit.Add
    for _, each in ipairs(ns.Pages) do
        if each.name == "Players" then each.Build(page, kit) end
    end
    page.Fill()
    local function Row(name)
        for i = first, #texts do
            if texts[i].text == name then
                local cells = {}
                for k = first, #texts do
                    if texts[k].parent == texts[i].parent then cells[#cells + 1] = texts[k].text or "" end
                end
                return cells
            end
        end
    end
    -- A click on the head of a column
    local function Head(name)
        for i = first, #texts do
            if texts[i].text == name and texts[i].parent.scripts.OnClick then return texts[i].parent.scripts.OnClick() end
        end
        error("no such column: " .. name, 2)
    end
    return page, Row, Head
end

local function Order(page)
    local names = {}
    for i, entry in ipairs(page.list) do names[i] = entry.name end
    return table.concat(names, " ")
end

local function Met()
    Start({ Anna = { side = 1, played = 30, won = 15, rank = 12 }, Bert = { side = 1, played = 20, won = 15, rank = 0 },
        Cleo = { side = 0, played = 10, won = 5, rank = 7 }, Dora = { side = 0, played = 40, won = 5 } })
    for _, name in ipairs({ "Anna", "Bert", "Cleo", "Dora" }) do
        Show(name)
        Pass(6)
    end
end

test("the table of players has their rank, after the role", function()
    Met()
    local _, Row = Table()
    has(Row("Anna")[3], "R12")
    has(Row("Cleo")[3], "R7")
    has(Row("Bert")[3], "R0")              -- the scoreboard said so: none
    has(Row("Dora")[3], "-|r")             -- never told
end)

test("a click on its head sorts by rank: the highest first, who is not known last", function()
    Met()
    local page, _, Head = Table()
    eq(Order(page), "Dora Anna Bert Cleo")
    Head("Rank")
    eq(Order(page), "Anna Cleo Bert Dora")
    Head("Rank")
    eq(Order(page), "Dora Bert Cleo Anna")
end)

test("the rank is kept after the match, and is the last one told", function()
    Met()
    eq(BGWinRateDB.met.anna.rank, 12)
    players.Anna.rank = 13
    Pass(3)
    eq(BGWinRateDB.met.anna.rank, 13)
    -- A scoreboard that does not tell takes nothing away
    players.Anna.rank = nil
    Pass(3)
    eq(BGWinRateDB.met.anna.rank, 13)
end)

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
