-- Who carries the flags, for the callouts: read from the news of Warsong Gulch.
-- From the addon's folder, with Lua 5.1:  lua tests/carriers.lua

local frames = {}
local roster, faction

local function Widget()
    local widget = { scripts = {}, events = {} }
    function widget:SetScript(name, fn) self.scripts[name] = fn end
    function widget:RegisterEvent(event) self.events[event] = true end
    return widget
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

time, date = os.time, os.date
function wipe(t) for key in pairs(t) do t[key] = nil end return t end
function GetTime() return 0 end
function GetLocale() return "enUS" end
function GetInstanceInfo() return "Warsong Gulch", "pvp", 0, "", 10, 0, false, 489 end
function UnitFactionGroup() return faction end
function InCombatLockdown() return false end
FACTION_HORDE, FACTION_ALLIANCE = "Horde", "Alliance"
C_Timer = { After = function() end, NewTicker = function() end }

local ns = {}
local function Load(file) assert(loadfile(file))("BGWinRate", ns) end
Load("Locales/Locales.lua")
function ns.Plain(v) return v end
function ns.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end
function ns.Say() end
function ns.InBattleground() return true end
function ns.MapID() return 489 end
function ns.Roster() return roster end
-- The scoreboard knows the side of everybody on it: 0 Horde, 1 Alliance
function ns.Opponent(key)
    if not roster[key] then return nil end
    return roster[key].side ~= (faction == "Horde" and 0 or 1)
end
Load("Marks.lua")

local db = { enabled = true, match = { id = 1 } }
ns.InitMarks(db, {})

local failed, ran = 0, 0
local function test(name, fn)
    -- A new match, with nobody carrying
    db.match = { id = db.match.id + 1 }
    faction = "Horde"
    roster = { alice = { name = "Alice", side = 1 }, bob = { name = "Bob", side = 0 } }
    ran = ran + 1
    local ok, err = pcall(fn)
    if not ok then
        failed = failed + 1
        print("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end

local function eq(got, want)
    if got ~= want then error(("got %s, wanted %s"):format(tostring(got), tostring(want)), 2) end
end

test("nobody carries when the battleground has said nothing", function()
    local theirs, ours = ns.FlagCarriers()
    eq(theirs, nil)
    eq(ours, nil)
end)

test("who took our flag is their carrier", function()
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was picked up by Alice!")
    local theirs, ours = ns.FlagCarriers()
    eq(theirs, "alice")
    eq(ours, nil)
end)

test("who took their flag is our carrier", function()
    Fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Alliance Flag was picked up by Bob!")
    local theirs, ours = ns.FlagCarriers()
    eq(theirs, nil)
    eq(ours, "bob")
end)

test("both flags are out", function()
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was picked up by Alice!")
    Fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Alliance Flag was picked up by Bob!")
    local theirs, ours = ns.FlagCarriers()
    eq(theirs, "alice")
    eq(ours, "bob")
end)

test("for a player of the Alliance it is the other way round", function()
    faction = "Alliance"
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was picked up by Alice!")
    local theirs, ours = ns.FlagCarriers()
    eq(theirs, nil)
    eq(ours, "alice")
end)

test("a flag dropped has no carrier", function()
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was picked up by Alice!")
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was dropped by Alice!")
    eq((ns.FlagCarriers()), nil)
end)

test("a new match begins with nobody carrying", function()
    Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Horde flag was picked up by Alice!")
    db.match = { id = db.match.id + 1 }
    eq((ns.FlagCarriers()), nil)
end)

print(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
