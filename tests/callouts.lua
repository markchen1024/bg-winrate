-- The callouts tried without the game: what is said, when, and which keys are bound.
-- From the addon's folder, with Lua 5.1:  lua tests/callouts.lua

--------------------------------------------------------------------------------------
-- A game that does nothing, and remembers what was asked of it
--------------------------------------------------------------------------------------

local now = 1000
local timers = {}
local tickers = {}
local sent = {}                -- { text, channel } of every message
local bound = {}               -- [key] = command
local frames = {}
local world, match, opt
local keysDown = {}            -- modifiers held: alt, ctrl, shift

-- Stands for a frame, a texture or a text: takes any call
local Widget
do
    local methods = {}
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.GetScript(self, name) return self.scripts[name] end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.SetText(self, text) self.text = text end
    function methods.GetText(self) return self.text end
    function methods.Show(self) self.shown = true end
    function methods.Hide(self) self.shown = false end
    function methods.SetShown(self, on) self.shown = on and true or false end
    function methods.IsShown(self) return self.shown end
    function methods.IsVisible(self) return self.shown end
    function methods.SetFont() return true end
    function methods.SetTexture(self, file) self.texture = file return true end
    function methods.GetCenter() return 100, 100 end
    function methods.EnableKeyboard(self, on) self.keyboard = on and true or false end
    function methods.SetPoint(self, ...) self.point = { ... } end
    function methods.ClearAllPoints(self) self.point = nil end
    for _, name in ipairs({ "CreateTexture", "CreateFontString", "CreateMaskTexture", "GetThumbTexture" }) do
        methods[name] = function() return Widget() end
    end
    for _, name in ipairs({ "GetWidth", "GetHeight", "GetStringWidth", "GetEffectiveScale", "GetLeft", "GetFrameLevel" }) do
        methods[name] = function() return 100 end
    end
    local function Nothing() end
    local meta = { __index = function(_, key) return methods[key] or Nothing end }
    function Widget()
        return setmetatable({ scripts = {}, events = {}, shown = true }, meta)
    end
end

function CreateFrame(_, name)
    local frame = Widget()
    frame.name = name
    frames[#frames + 1] = frame
    return frame
end

local function Named(name)
    for _, frame in ipairs(frames) do
        if frame.name == name then return frame end
    end
end

local function Fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

-- Time goes by, and what was due in it is done
local function Pass(seconds)
    local to = now + seconds
    while true do
        local first
        for i, timer in ipairs(timers) do
            if timer.at <= to and (not first or timer.at < timers[first].at) then first = i end
        end
        if not first then break end
        local timer = table.remove(timers, first)
        now = timer.at
        timer.fn()
    end
    now = to
end

UIParent, GameTooltip = Widget(), Widget()
STANDARD_TEXT_FONT = "font"
LOCALIZED_CLASS_NAMES_MALE = { DRUID = "Druid", PRIEST = "Priest", SHAMAN = "Shaman" }
function GetLocale() return "enUS" end
function GetTime() return now end
function CreateColor(...) return { ... } end
C_Timer = {
    After = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn } end,
    NewTicker = function(_, fn) tickers[#tickers + 1] = fn end,
}

-- What the addon does every second or so, done once
local function Tick()
    for _, fn in ipairs(tickers) do fn() end
end
function IsInInstance() return world.instance ~= nil, world.instance end
function GetInstanceInfo() return "A battleground", world.instance, 0, "", 10, 0, false, world.map end
function IsInGroup() return world.group end
function InCombatLockdown() return world.combat end
function UnitFactionGroup() return world.faction or "Horde" end
function IsAltKeyDown() return keysDown.alt or false end
function IsControlKeyDown() return keysDown.ctrl or false end
function IsShiftKeyDown() return keysDown.shift or false end
C_ChatInfo = {
    SendChatMessage = function(text, channel) sent[#sent + 1] = { text, channel } end,
    InChatMessagingLockdown = function() return world.locked end,
}
local refuse                   -- the game takes no key: called in place of setting one
local asked = 0                -- times the game was asked to set a key
function SetOverrideBinding(_, _, key, command)
    asked = asked + 1
    if refuse then return refuse() end
    bound[key] = command
end
function ClearOverrideBindings() for key in pairs(bound) do bound[key] = nil end end

--------------------------------------------------------------------------------------
-- The addon: its own files, and in place of the others what they tell
--------------------------------------------------------------------------------------

local ns = {}
local function Load(file) assert(loadfile(file))("BGWinRate", ns) end

Load("Locales/Locales.lua")
ns.ROLES = {}
function ns.Plain(v) return v end
function ns.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end
function ns.Say() end
function ns.UnitKey() return "mark" end
function ns.InBattleground() return world.instance == "pvp" end
function ns.MapID(map) return map == "Warsong Gulch" and 489 or nil end
function ns.MapName(map) return map end
function ns.IsEnabled() return world.enabled end
function ns.Roster() return match.board end
function ns.BoardInfo(key) return match.board[key] end
function ns.Opponent(key) return match.board[key] and match.board[key].side == 1 end
function ns.IsHealer(key) return match.healers[key] or false end
function ns.FlagCarriers() return match.theirs, match.ours end
function ns.TeamLine() return nil end
Load("Theme.lua")
Load("Callouts.lua")
Load("Pages.lua")

local SLOTS = 11

-- A match of Warsong Gulch just begun, with nothing known and no key set
local function Reset()
    Pass(60)
    world = { instance = "pvp", map = 489, group = true, combat = false, locked = false, enabled = true }
    match = { board = {}, healers = {} }
    keysDown = {}
    refuse = nil
    for i = #sent, 1, -1 do sent[i] = nil end
    for key in pairs(opt) do opt[key] = nil end
    opt.callouts, opt.calloutPad = true, true
    for slot = 1, SLOTS do opt["calloutKey" .. slot] = "" end
    if ns.TestCallouts then ns.TestCallouts(false) end
    if ns.SetCalloutSide then ns.SetCalloutSide("ours") end
    ns.UpdateCallouts()
end

opt = {}
world = { instance = "pvp", map = 489, group = true, combat = false, locked = false, enabled = true }
match = { board = {}, healers = {} }
ns.InitCallouts(opt)

local function Tap(slot)
    BGWinRate_Callout(slot, "down")
    Pass(0.1)
    BGWinRate_Callout(slot, "up")
end

local function Click(button, which)
    button.scripts.OnClick(button, which or "LeftButton")
end

local failed, ran = 0, 0
local function test(name, fn)
    Reset()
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

--------------------------------------------------------------------------------------
-- What is said
--------------------------------------------------------------------------------------

test("their carrier is named, with the class", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    eq(ns.CalloutText(2), "EFC Tunnelrat (Druid): our ramp")
end)

test("their carrier of whom the scoreboard tells nothing is named as the news named them", function()
    match.theirs = "ada stone"
    eq(ns.CalloutText(1), "EFC Ada Stone: our tunnel")
end)

test("their carrier is told of without a name when nobody is known to carry", function()
    eq(ns.CalloutText(2), "EFC: our ramp")
end)

test("our carrier is the player", function()
    match.ours = "mark"
    eq(ns.CalloutText(1, true), "I have the flag, going our tunnel - escort me")
end)

test("our carrier is a teammate", function()
    match.ours, match.board.bob = "bob", { name = "Bob", class = "PRIEST", side = 0 }
    eq(ns.CalloutText(3, true), "FC Bob going our GY - escort")
end)

test("our carrier is told of without a name when nobody is known to carry", function()
    eq(ns.CalloutText(6, true), "Our FC going mid - escort")
end)

test("the healers of the other team are listed by name, with the class", function()
    match.board = {
        ccc = { name = "Ccc", class = "SHAMAN", side = 1 }, aaa = { name = "Aaa", class = "PRIEST", side = 1 },
        bbb = { name = "Bbb", class = "DRUID", side = 1 }, ddd = { name = "Ddd", class = "PRIEST", side = 0 },
    }
    match.healers = { aaa = true, ccc = true, ddd = true }
    eq(ns.CalloutText(7), "Enemy healers: Aaa (Priest), Ccc (Shaman)")
end)

test("with no healer known of the other team there is nothing to say", function()
    local text, why = ns.CalloutText(7)
    eq(text, nil)
    eq(why, "No enemy healer is known yet")
end)

test("a long list of healers ends where one message does", function()
    for i = 1, 30 do
        local key = ("healer%02dwithalongname"):format(i)
        match.board[key] = { name = key, class = "PRIEST", side = 1 }
        match.healers[key] = true
    end
    local text = ns.CalloutText(7)
    eq(#text <= 255, true)
    eq(text:sub(-8), "(Priest)")
end)

test("our carrier needs help: the player", function()
    match.ours = "mark"
    eq(ns.CalloutText(8), "I have the flag - need help!")
end)

test("our carrier needs help: a teammate", function()
    match.ours, match.board.bob = "bob", { name = "Bob", class = "PRIEST", side = 0 }
    eq(ns.CalloutText(8), "FC Bob needs help!")
end)

test("our carrier needs help: nobody known", function()
    eq(ns.CalloutText(8), "Our FC needs help!")
end)

test("their carrier is to be killed, by name", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    eq(ns.CalloutText(9), "We can cap - kill EFC Tunnelrat (Druid)!")
end)

test("their carrier is to be killed, nobody known", function()
    eq(ns.CalloutText(9), "We can cap - kill the EFC!")
end)

test("the flag room needs defenders", function()
    eq(ns.CalloutText(10), "Need defense in our flag room")
end)

--------------------------------------------------------------------------------------
-- Whose base a place is of: both have a tunnel, a ramp, a graveyard, a roof, a flag room
--------------------------------------------------------------------------------------

test("a place is of our base until the pad is switched to theirs", function()
    eq(ns.CalloutSide(), "ours")
    eq(ns.CalloutText(4), "EFC: our roof")
    ns.SetCalloutSide("theirs")
    eq(ns.CalloutSide(), "theirs")
    eq(ns.CalloutText(4), "EFC: their roof")
    eq(ns.CalloutText(5), "EFC: their FR")
end)

test("where our carrier goes is told with the base as well", function()
    match.ours, match.board.bob = "bob", { name = "Bob", class = "PRIEST", side = 0 }
    ns.SetCalloutSide("theirs")
    eq(ns.CalloutText(1, true), "FC Bob going their tunnel - escort")
    ns.SetCalloutSide("ours")
    eq(ns.CalloutText(4, true), "FC Bob going our roof - escort")
end)

test("the middle is of neither base", function()
    eq(ns.CalloutText(6), "EFC: mid")
    ns.SetCalloutSide("theirs")
    eq(ns.CalloutText(6), "EFC: mid")
end)

test("the phrases do not change with the base", function()
    ns.SetCalloutSide("theirs")
    eq(ns.CalloutText(10), "Need defense in our flag room")
end)

test("a click on the switch makes the places of the other base, a second click of ours again", function()
    local pad = ns.CalloutPad(UIParent)
    Click(pad.switch)
    Click(pad.slots[4])
    eq(sent[1][1], "EFC: their roof")
    Click(pad.switch)
    Click(pad.slots[4])
    eq(sent[2][1], "EFC: our roof")
end)

test("every pad shows the base chosen on any of them", function()
    local one, other = ns.CalloutPad(UIParent), ns.CalloutPad(UIParent)
    Click(one.switch)
    eq(other.switch.label.text, "Theirs")
end)

test("the switch shows the banner of the faction whose base is chosen: for the Horde its own red one first", function()
    local pad = ns.CalloutPad(UIParent)
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_01")
    eq(pad.switch.label.text, "Ours")
    Click(pad.switch)
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_02")
    eq(pad.switch.label.text, "Theirs")
end)

test("for a player of the Alliance the banners are the other way round", function()
    world.faction = "Alliance"
    local pad = ns.CalloutPad(UIParent)
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_02")
    Click(pad.switch)
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_01")
end)

test("the key of the switch changes the banner as a click does", function()
    local pad = ns.CalloutPad(UIParent)
    BGWinRate_Callout(11, "down")
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_02")
    eq(pad.switch.label.text, "Theirs")
end)

test("the key of the switch goes to the other base, each time it goes down", function()
    BGWinRate_Callout(11, "down")
    eq(ns.CalloutSide(), "theirs")
    BGWinRate_Callout(11, "up")
    eq(ns.CalloutSide(), "theirs")
    BGWinRate_Callout(11, "down")
    BGWinRate_Callout(11, "up")
    eq(ns.CalloutSide(), "ours")
    eq(#sent, 0)
end)

test("the key of the switch can be set and is bound like the others", function()
    opt.calloutKey11 = "F9"
    ns.UpdateCallouts()
    eq(bound["F9"], "BGWINRATE_CALLOUT11")
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    eq(pad.switch.key.text, "F9")
end)

test("after a switch by key the places are of the other base", function()
    BGWinRate_Callout(11, "down")
    BGWinRate_Callout(11, "up")
    Tap(2)
    eq(sent[1][1], "EFC: their ramp")
end)

test("a match begins with our own base chosen", function()
    ns.SetCalloutSide("theirs")
    Fire("PLAYER_ENTERING_WORLD")
    eq(ns.CalloutSide(), "ours")
end)

test("the switch has a name, for the settings and the game's key bindings", function()
    eq(ns.CalloutName(11), "Switch base")
    eq(_G.BINDING_NAME_BGWINRATE_CALLOUT11, "Warsong Gulch: Switch base")
end)

--------------------------------------------------------------------------------------
-- The keys: a tap for their carrier, held for ours
--------------------------------------------------------------------------------------

test("a tap tells the battleground where their carrier is", function()
    Tap(2)
    Pass(2)
    eq(#sent, 1)
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[1][2], "INSTANCE_CHAT")
end)

test("a key held tells where ours goes, as it is let go", function()
    BGWinRate_Callout(2, "down")
    Pass(0.5)
    eq(#sent, 0)
    BGWinRate_Callout(2, "up")
    Pass(2)
    eq(#sent, 1)
    eq(sent[1][1], "Our FC going our ramp - escort")
end)

test("a key let go just short of a hold still tells of their carrier", function()
    BGWinRate_Callout(2, "down")
    Pass(0.3)
    BGWinRate_Callout(2, "up")
    eq(sent[1][1], "EFC: our ramp")
end)

test("the same words are not said twice within five seconds", function()
    Tap(2)
    Pass(1)
    Tap(2)
    eq(#sent, 1)
    Pass(5)
    Tap(2)
    eq(#sent, 2)
end)

test("other words are said at once", function()
    Tap(2)
    Tap(3)
    eq(#sent, 2)
    eq(sent[2][1], "EFC: our GY")
end)

test("a key let go that was not seen going down says nothing", function()
    BGWinRate_Callout(2, "up")
    eq(#sent, 0)
end)

test("a phrase is said as its key goes down, and once", function()
    BGWinRate_Callout(10, "down")
    eq(#sent, 1)
    eq(sent[1][1], "Need defense in our flag room")
    Pass(1)
    BGWinRate_Callout(10, "up")
    Pass(1)
    eq(#sent, 1)
end)

test("in another battleground nothing is sent", function()
    world.map = 529
    Tap(2)
    eq(#sent, 0)
end)

test("outside a battleground nothing is sent, in a group or not", function()
    world.instance, world.map = nil, 0
    Tap(2)
    eq(#sent, 0)
end)

test("with the callouts switched off a key does nothing", function()
    opt.callouts = false
    Tap(2)
    eq(#sent, 0)
end)

test("with the addon switched off a key does nothing", function()
    world.enabled = false
    Tap(2)
    eq(#sent, 0)
end)

test("while the game holds chat back nothing is sent", function()
    world.locked = true
    Tap(2)
    eq(#sent, 0)
end)

test("what the game held back can be said as soon as it lets go", function()
    world.locked = true
    Tap(2)
    world.locked = false
    Tap(2)
    eq(#sent, 1)
end)

--------------------------------------------------------------------------------------
-- The keys are ours in Warsong Gulch only
--------------------------------------------------------------------------------------

test("the keys set are bound in Warsong Gulch", function()
    opt.calloutKey2, opt.calloutKey7 = "ALT-2", "F5"
    ns.UpdateCallouts()
    eq(bound["ALT-2"], "BGWINRATE_CALLOUT2")
    eq(bound["F5"], "BGWINRATE_CALLOUT7")
end)

test("the keys are given back on leaving", function()
    opt.calloutKey2 = "ALT-2"
    ns.UpdateCallouts()
    world.instance, world.map = nil, 0
    Fire("PLAYER_ENTERING_WORLD")
    eq(bound["ALT-2"], nil)
end)

test("keys still bound after leaving are given back at the next look, whatever the game told", function()
    opt.calloutKey2, opt.calloutPad = "ALT-2", false
    ns.UpdateCallouts()
    eq(bound["ALT-2"], "BGWINRATE_CALLOUT2")
    world.instance, world.map = nil, 0
    Tick()
    eq(bound["ALT-2"], nil)
end)

test("the keys are given back when the callouts are switched off", function()
    opt.calloutKey2 = "ALT-2"
    ns.UpdateCallouts()
    opt.callouts = false
    ns.UpdateCallouts()
    eq(bound["ALT-2"], nil)
end)

test("a key changed takes the place of the old one", function()
    opt.calloutKey2 = "ALT-2"
    ns.UpdateCallouts()
    opt.calloutKey2 = "F6"
    ns.UpdateCallouts()
    eq(bound["ALT-2"], nil)
    eq(bound["F6"], "BGWINRATE_CALLOUT2")
end)

test("in combat the keys wait for its end", function()
    world.combat = true
    opt.calloutKey1 = "F5"
    ns.UpdateCallouts()
    eq(bound["F5"], nil)
    world.combat = false
    Fire("PLAYER_REGEN_ENABLED")
    eq(bound["F5"], "BGWINRATE_CALLOUT1")
end)

test("while the settings show the keys they work anywhere, and nothing is sent", function()
    world.instance, world.map = nil, 0
    opt.calloutKey2 = "ALT-2"
    ns.TryCallouts(true)
    eq(bound["ALT-2"], "BGWINRATE_CALLOUT2")
    Tap(2)
    eq(#sent, 0)
    ns.TryCallouts(false)
    eq(bound["ALT-2"], nil)
end)

test("keys the game refused as a fight began are set after it", function()
    opt.calloutKey1 = "F5"
    refuse = function()
        world.combat = true
        ns.CalloutBlocked("SetOverrideBinding()")
    end
    ns.UpdateCallouts()
    eq(bound["F5"], nil)
    refuse, world.combat = nil, false
    Fire("PLAYER_REGEN_ENABLED")
    eq(bound["F5"], "BGWINRATE_CALLOUT1")
end)

test("keys the game refuses outside a fight are not asked for again", function()
    opt.calloutKey1 = "F5"
    refuse = function() ns.CalloutBlocked("SetOverrideBinding()") end
    ns.UpdateCallouts()
    local before = asked
    ns.UpdateCallouts()
    eq(asked, before)
end)

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

test("a click on a place tells of their carrier, a right click of ours", function()
    local pad = ns.CalloutPad(UIParent)
    Click(pad.slots[2])
    Click(pad.slots[2], "RightButton")
    eq(#sent, 2)
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[2][1], "Our FC going our ramp - escort")
end)

test("a click on a phrase says it", function()
    local pad = ns.CalloutPad(UIParent)
    Click(pad.slots[10])
    eq(sent[1][1], "Need defense in our flag room")
end)

test("the pad shows what was said, and then its hint again", function()
    local pad = ns.CalloutPad(UIParent)
    local hint = pad.strip.text
    Click(pad.slots[2])
    eq(pad.strip.text, "EFC: our ramp")
    Pass(4)
    eq(pad.strip.text, hint)
end)

test("the pad shows why nothing was said", function()
    local pad = ns.CalloutPad(UIParent)
    Click(pad.slots[7])
    eq(pad.strip.text, "No enemy healer is known yet")
end)

test("outside Warsong Gulch the pad shows what would be said", function()
    world.instance, world.map = nil, 0
    local pad = ns.CalloutPad(UIParent)
    Click(pad.slots[2])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: EFC: our ramp")
end)

test("a message the game forbade is told of on the pad, and can be said again at once", function()
    local pad = ns.CalloutPad(UIParent)
    Tap(2)
    ns.CalloutBlocked("SendChatMessage()")
    eq(pad.strip.text, "The game did not take the message")
    Tap(2)
    eq(#sent, 2)
end)

test("a key the game never told of letting go does not stay lit", function()
    local pad = ns.CalloutPad(UIParent)
    local button = pad.slots[2]
    BGWinRate_Callout(2, "down")
    eq(type(button.scripts.OnUpdate), "function")
    button.scripts.OnUpdate(button, 5)
    eq(button.scripts.OnUpdate, nil)
end)

test("the pad tells how it is clicked; with a key set for a place, how the key is pressed", function()
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    eq(pad.strip.text, "Click: their carrier is there. Right-click: ours goes there.")
    opt.calloutKey8 = "F6"
    pad.Sync()
    eq(pad.strip.text, "Click: their carrier is there. Right-click: ours goes there.")
    opt.calloutKey2 = "F5"
    pad.Sync()
    eq(pad.strip.text, "Tap: their carrier is there. Hold: ours goes there.")
end)

test("what was just said stays on the pad when the keys are looked at again", function()
    local pad = ns.CalloutPad(UIParent)
    Click(pad.slots[2])
    pad.Sync()
    eq(pad.strip.text, "EFC: our ramp")
end)

test("the pad shows the key of each button, in short", function()
    opt.calloutKey1, opt.calloutKey2, opt.calloutKey3 = "ALT-1", "CTRL-SHIFT-F", "BUTTON4"
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    eq(pad.slots[1].key.text, "A-1")
    eq(pad.slots[2].key.text, "C-S-F")
    eq(pad.slots[3].key.text, "M4")
    eq(pad.slots[4].key.text, "")
end)

-- What the tooltip is given while a button is pointed at
local function Pointed(button)
    local lines = {}
    function GameTooltip.AddLine(_, text) lines[#lines + 1] = text end
    button.scripts.OnEnter(button)
    GameTooltip.AddLine = nil
    return lines
end

test("pointing at a place shows both things its button says", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    local pad = ns.CalloutPad(UIParent)
    local lines = Pointed(pad.slots[2])
    eq(lines[2], "EFC Tunnelrat (Druid): our ramp")
    eq(lines[4], "Our FC going our ramp - escort")
end)

test("pointing at a phrase shows what it would say, or why it says nothing", function()
    local pad = ns.CalloutPad(UIParent)
    eq(Pointed(pad.slots[7])[1], "No enemy healer is known yet")
    eq(Pointed(pad.slots[10])[1], "Need defense in our flag room")
end)

test("pointing at the switch tells what it does, and its key or where one is set", function()
    local pad = ns.CalloutPad(UIParent)
    local lines = Pointed(pad.switch)
    eq(lines[1], "The places are of this base. Click for the other.")
    eq(lines[#lines], "No key yet. /bgwr options, Callouts")
    opt.calloutKey11 = "F9"
    lines = Pointed(pad.switch)
    eq(lines[#lines], "Key: F9")
end)

test("pointing at a button tells its key, or where one is set", function()
    opt.calloutKey2 = "ALT-2"
    local pad = ns.CalloutPad(UIParent)
    local with, without = Pointed(pad.slots[2]), Pointed(pad.slots[3])
    eq(with[#with], "Key: ALT-2")
    eq(without[#without], "No key yet. /bgwr options, Callouts")
end)

test("the pad on the screen is shown in Warsong Gulch, unless switched off", function()
    ns.UpdateCallouts()
    local pad = Named("BGWinRateCallouts")
    eq(pad.shown, true)
    opt.calloutPad = false
    ns.UpdateCallouts()
    eq(pad.shown, false)
    opt.calloutPad = true
    ns.UpdateCallouts()
    eq(pad.shown, true)
    world.map = 529
    ns.UpdateCallouts()
    eq(pad.shown, false)
end)

test("the pad stands under the team line, and in its place while that is hidden", function()
    local line = Widget()
    ns.TeamLine = function() return line end
    ns.UpdateCallouts()
    local pad = Named("BGWinRateCallouts")
    local point = pad.point
    ns.TeamLine = function() return nil end
    eq(point[1], "TOP")
    eq(point[2], line)
    eq(point[3], "BOTTOM")
    line.shown = false
    ns.TeamLine = function() return line end
    ns.UpdateCallouts()
    point = pad.point
    ns.TeamLine = function() return nil end
    eq(point[2], line)
    eq(point[3], "TOP")
end)

test("the pad on the screen shows the keys as they are set", function()
    ns.UpdateCallouts()
    ns.SetCalloutKey(2, "ALT-2")
    eq(Named("BGWinRateCallouts").slots[2].key.text, "A-2")
end)

test("/bgwr say tells of the keys and of who carries", function()
    opt.calloutKey2 = "ALT-2"
    ns.UpdateCallouts()
    match.theirs = "tunnelrat"
    local lines = {}
    local say = ns.Say
    function ns.Say(text, ...) lines[#lines + 1] = text:format(...) end
    local ok, err = pcall(ns.CalloutStatus)
    ns.Say = say
    if not ok then error(err, 0) end
    local all = table.concat(lines, "\n")
    eq(all:find("Ramp ALT-2", 1, true) ~= nil, true)
    eq(all:find("bound now: 2=ALT-2", 1, true) ~= nil, true)
    eq(all:find("theirs tunnelrat, ours nil", 1, true) ~= nil, true)
end)

--------------------------------------------------------------------------------------
-- Setting a key
--------------------------------------------------------------------------------------

local function KeyBox()
    local value = "F1"
    local box = ns.Theme.KeyBox(UIParent, 120, function() return value end, function(key) value = key end)
    box.Sync()
    return box, function() return value end
end

test("a key box takes the key pressed, with what is held", function()
    local box, Value = KeyBox()
    Click(box)
    keysDown.alt = true
    box.scripts.OnKeyDown(box, "1")
    eq(Value(), "ALT-1")
    eq(box.keyboard, false)
end)

test("what is held with a key stands in the order the game writes it", function()
    local box, Value = KeyBox()
    Click(box)
    keysDown.alt, keysDown.ctrl, keysDown.shift = true, true, true
    box.scripts.OnKeyDown(box, "F")
    eq(Value(), "ALT-CTRL-SHIFT-F")
end)

test("a key that only holds is not taken: the box goes on listening", function()
    local box, Value = KeyBox()
    Click(box)
    box.scripts.OnKeyDown(box, "LALT")
    eq(Value(), "F1")
    eq(box.keyboard, true)
end)

test("escape leaves the key as it was", function()
    local box, Value = KeyBox()
    Click(box)
    box.scripts.OnKeyDown(box, "ESCAPE")
    eq(Value(), "F1")
    eq(box.keyboard, false)
end)

test("a right click takes the key away", function()
    local box, Value = KeyBox()
    Click(box, "RightButton")
    eq(Value(), "")
end)

test("a side button of the mouse is a key", function()
    local box, Value = KeyBox()
    Click(box)
    Click(box, "Button4")
    eq(Value(), "BUTTON4")
end)

--------------------------------------------------------------------------------------
-- The settings page
--------------------------------------------------------------------------------------

local function CalloutsPage()
    for _, page in ipairs(ns.Pages) do
        if page.name == "Callouts" then return page end
    end
end

test("the settings have a page for the callouts, and it can be built", function()
    local page = CalloutsPage()
    eq(page ~= nil, true)
    local widgets = {}
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget) widgets[#widgets + 1] = widget return widget end
    kit.Live = kit.Add
    page.Build(Widget(), kit)
    for _, widget in ipairs(widgets) do widget.Sync() end
end)

test("on the settings page the key of the switch stands first, as the switch does on the pad", function()
    local theme, words = ns.Theme, {}
    local Words = theme.Words
    theme.Words = function(row, label, ...)
        words[#words + 1] = label
        return Words(row, label, ...)
    end
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget) return widget end
    kit.Live = kit.Add
    local ok, why = pcall(CalloutsPage().Build, Widget(), kit)
    theme.Words = Words
    eq(ok, true, why)
    eq(words[1], "Switch base")
    eq(words[2], "Tunnel")
    eq(#words, 11)
end)

test("a key given to a second button is taken from the first", function()
    opt.calloutKey1 = "F5"
    ns.SetCalloutKey(2, "F5")
    eq(opt.calloutKey1, "")
    eq(opt.calloutKey2, "F5")
end)

--------------------------------------------------------------------------------------
-- The pad tried on the screen, outside a battleground
--------------------------------------------------------------------------------------

local function Outside()
    world.instance, world.map = nil, 0
    ns.UpdateCallouts()
end

test("the pad can be tried on the screen outside a battleground", function()
    Outside()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    eq(pad.shown, true)
    eq(ns.TestingCallouts(), true)
    ns.TestCallouts(false)
    eq(pad.shown, false)
    eq(ns.TestingCallouts(), false)
end)

test("tried outside, a click sends nothing and shows the words, with the names of a sample match", function()
    Outside()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    Click(pad.slots[2])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): our ramp")
    Click(pad.slots[2], "RightButton")
    eq(pad.strip.text, "Not sent here: FC Bannerman going our ramp - escort")
    Click(pad.slots[7])
    eq(pad.strip.text, "Not sent here: Enemy healers: Holybolt (Priest), Tidecaller (Shaman)")
    eq(#sent, 0)
end)

test("tried outside, the same words can be tried again at once", function()
    Outside()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    Click(pad.slots[2])
    Click(pad.slots[3])
    Click(pad.slots[2])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): our ramp")
end)

test("tried outside, the keys are ours, and given back when the test ends", function()
    Outside()
    opt.calloutKey2 = "ALT-2"
    ns.TestCallouts(true)
    eq(bound["ALT-2"], "BGWINRATE_CALLOUT2")
    BGWinRate_Callout(2, "down")
    Pass(0.5)
    BGWinRate_Callout(2, "up")
    eq(Named("BGWinRateCallouts").strip.text, "Not sent here: FC Bannerman going our ramp - escort")
    ns.TestCallouts(false)
    eq(bound["ALT-2"], nil)
end)

test("the pad is tried even when it is switched off for matches", function()
    Outside()
    opt.callouts, opt.calloutPad = false, false
    ns.TestCallouts(true)
    eq(Named("BGWinRateCallouts").shown, true)
end)

test("the pad tried has a button beside it that ends the test", function()
    Outside()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    eq(pad.close.shown, true)
    Click(pad.close)
    eq(ns.TestingCallouts(), false)
    eq(pad.shown, false)
end)

test("the test ends at the next loading screen", function()
    Outside()
    ns.TestCallouts(true)
    Fire("PLAYER_ENTERING_WORLD")
    eq(ns.TestingCallouts(), false)
    eq(Named("BGWinRateCallouts").shown, false)
end)

test("in Warsong Gulch a test changes nothing: the words are sent, with the names of the match", function()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    Click(pad.slots[2])
    eq(#sent, 1)
    eq(sent[1][1], "EFC: our ramp")
    eq(pad.close.shown, false)
end)

test("the settings page has a button that puts the pad on the screen, and takes it off again", function()
    Outside()
    local page = Widget()
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget) return widget end
    kit.Live = kit.Add
    CalloutsPage().Build(page, kit)
    Click(page.try)
    eq(ns.TestingCallouts(), true)
    eq(Named("BGWinRateCallouts").shown, true)
    Click(page.try)
    eq(ns.TestingCallouts(), false)
end)

--------------------------------------------------------------------------------------
-- After an update while the game runs: a new file is not found until the game starts again
--------------------------------------------------------------------------------------

-- The addon as it is then: everything but Callouts.lua
local function WithoutCallouts()
    local bare = {}
    for _, name in ipairs({ "ROLES", "Plain", "Call", "Say", "UnitKey", "InBattleground", "MapID", "MapName", "IsEnabled",
        "Roster", "BoardInfo", "Opponent", "IsHealer", "FlagCarriers", "TeamLine" }) do
        bare[name] = ns[name]
    end
    function bare.UpdateTeams() end
    function bare.RefreshAll() end
    for _, file in ipairs({ "Locales/Locales.lua", "Theme.lua", "Pages.lua", "Options.lua" }) do
        assert(loadfile(file))("BGWinRate", bare)
    end
    return bare
end

test("without the callouts' file the settings have no page for them", function()
    local bare = WithoutCallouts()
    eq(#bare.Pages > 0, true)
    for _, page in ipairs(bare.Pages) do eq(page.name ~= "Callouts", true) end
end)

test("without the callouts' file the settings are brought up to date all the same", function()
    local bare = WithoutCallouts()
    bare.InitOptions({ minimap = false })
    bare.SyncOptions()
end)

print(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
