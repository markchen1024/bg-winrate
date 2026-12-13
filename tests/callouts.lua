-- The callouts tried without the game: what is said, when, and which keys are bound.
-- From the addon's folder, with Lua 5.1:  lua tests/callouts.lua

--------------------------------------------------------------------------------------
-- A game that does nothing, and remembers what was asked of it
--------------------------------------------------------------------------------------

local now = 1000
local timers = {}
local tickers = {}
local sent = {}                -- { text, channel } of every message the game sent for a macro
local direct = 0               -- messages the addon tried to send by itself
local bound = {}               -- [key] = "the button it clicks:with which button of the mouse"
local frames = {}
local blocked = {}             -- what the game would have forbidden, named as it was asked
local world, match, opt
local keysDown = {}            -- modifiers held: alt, ctrl, shift
local secure = false           -- the game's own code runs, as at a click on a button of its kind

-- Stands for a frame, a texture or a text: takes any call
local Widget
do
    local methods = {}
    -- In a fight the game lets no addon touch a frame of its protected kind
    local function Touch(self, what)
        if rawget(self, "protected") and world and world.combat and not secure then blocked[#blocked + 1] = what end
    end
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.GetScript(self, name) return self.scripts[name] end
    function methods.HookScript(self, name, fn)
        self.hooks[name] = self.hooks[name] or {}
        table.insert(self.hooks[name], fn)
    end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.SetText(self, text) self.text = text end
    function methods.GetText(self) return self.text end
    function methods.Show(self) Touch(self, "Show") self.shown = true end
    function methods.Hide(self) Touch(self, "Hide") self.shown = false end
    function methods.SetShown(self, on) Touch(self, "SetShown") self.shown = on and true or false end
    function methods.IsShown(self) return self.shown end
    function methods.IsVisible(self) return self.shown end
    function methods.SetFont(self, _, size) self.fontSize = size return true end
    function methods.SetTexture(self, file) self.texture = file return true end
    function methods.SetColorTexture(self, r, g, b, a) self.color = { r, g, b, a } end
    function methods.GetCenter(self) return rawget(self, "x") or 100, 100 end
    function methods.GetTop(self) return rawget(self, "top") or 100 end
    function methods.GetBottom(self) return rawget(self, "bottom") or 100 end
    function methods.EnableKeyboard(self, on) self.keyboard = on and true or false end
    function methods.SetSize(self, width, height) Touch(self, "SetSize") self.width, self.height = width, height end
    function methods.SetPoint(self, ...) Touch(self, "SetPoint") self.point = { ... } end
    function methods.ClearAllPoints(self) Touch(self, "ClearAllPoints") self.point = nil end
    -- What a button of the game's kind does at a click is written on it
    function methods.SetAttribute(self, name, value)
        Touch(self, "SetAttribute")
        self.attributes[name] = value
        for _, fn in ipairs(self.hooks.OnAttributeChanged or {}) do fn(self, name, value) end
    end
    function methods.GetAttribute(self, name) return self.attributes[name] end
    function methods.SetFrameRef(self, name, frame) self.refs[name] = frame end
    function methods.GetFrameRef(self, name) return self.refs[name] end
    for _, name in ipairs({ "CreateTexture", "CreateFontString", "CreateMaskTexture", "GetThumbTexture" }) do
        methods[name] = function() return Widget() end
    end
    for _, name in ipairs({ "GetWidth", "GetHeight", "GetStringWidth", "GetEffectiveScale", "GetLeft", "GetFrameLevel" }) do
        methods[name] = function() return 100 end
    end
    -- How wide a text is: what a test says of it, else as wide as any
    function methods.GetStringWidth(self)
        return world and world.measure and world.measure(self) or 100
    end
    local function Nothing() end
    local meta = { __index = function(_, key) return methods[key] or Nothing end }
    function Widget()
        return setmetatable({ scripts = {}, events = {}, shown = true, attributes = {}, hooks = {}, refs = {} }, meta)
    end
end

-- A frame made from one of the game's secure templates is protected, and so is all it stands in
function CreateFrame(_, name, parent, template)
    local protected = type(template) == "string" and template:find("Secure") ~= nil
    if protected and world and world.noSecure then error("no such template: " .. template) end
    local frame = Widget()
    frame.name, frame.parent, frame.template = name, parent, template
    if protected then
        if world and world.combat then blocked[#blocked + 1] = "CreateFrame" end
        local up = frame
        while type(up) == "table" do
            up.protected = true
            up = rawget(up, "parent")
        end
    end
    frames[#frames + 1] = frame
    return frame
end

-- What the game is to run itself before a click on a frame does its own
function SecureHandlerWrapScript(frame, script, _, body)
    frame.wrapped = rawget(frame, "wrapped") or {}
    frame.wrapped[script] = body
end

local function Named(name)
    for _, frame in ipairs(frames) do
        if frame.name == name then return frame end
    end
end

local function Count(name)
    local count = 0
    for _, frame in ipairs(frames) do
        if frame.name == name then count = count + 1 end
    end
    return count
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
SLASH_INSTANCE_CHAT1 = "/i"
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
-- From the start of a match to its end the game takes no message from an addon
function SendChatMessage() direct = direct + 1 end
C_ChatInfo = {
    SendChatMessage = SendChatMessage,
    InChatMessagingLockdown = function() return world.locked end,
}
local refuse                   -- the game takes no key: called in place of setting one
local asked = 0                -- times the game was asked to set a key
local owner = {}               -- [key] = the frame it was bound for
function SetOverrideBindingClick(who, _, key, button, mouse)
    asked = asked + 1
    if refuse then return refuse() end
    if world.combat then blocked[#blocked + 1] = "SetOverrideBindingClick" end
    bound[key], owner[key] = button .. ":" .. mouse, who
end
-- Of one frame: the keys bound for another stay
function ClearOverrideBindings(who)
    if world.combat then blocked[#blocked + 1] = "ClearOverrideBindings" end
    for key in pairs(bound) do
        if owner[key] == who then bound[key], owner[key] = nil, nil end
    end
end

--------------------------------------------------------------------------------------
-- The addon: its own files, and in place of the others what they tell
--------------------------------------------------------------------------------------

-- What the callouts ask of the addon's other files
local OTHERS = { "ROLES", "Plain", "Call", "Say", "UnitKey", "InBattleground", "MapID", "MapName", "IsEnabled",
    "Roster", "BoardInfo", "Opponent", "IsHealer", "FlagCarriers", "TeamLine" }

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
function ns.MapID(map) return ({ ["Warsong Gulch"] = 489, ["Arathi Basin"] = 529, ["Darkspear Islands"] = 2997 })[map] end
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
Load("Nodes.lua")
Load("Pages.lua")

local SLOTS = 11

-- A match of Warsong Gulch just begun, with nothing known, no key set and no fight
local function Reset()
    Pass(60)
    world = { instance = "pvp", map = 489, group = true, combat = false, locked = true, enabled = true }
    match = { board = {}, healers = {} }
    keysDown = {}
    refuse = nil
    direct = 0
    for i = #sent, 1, -1 do sent[i] = nil end
    for i = #blocked, 1, -1 do blocked[i] = nil end
    for key in pairs(opt) do opt[key] = nil end
    opt.callouts, opt.calloutPad = true, true
    for slot = 1, SLOTS do opt["calloutKey" .. slot] = "" end
    for slot = 1, 15 do opt["arathiKey" .. slot] = "" end
    for slot = 1, 20 do opt["darkspearKey" .. slot] = "" end
    function ns.TeamLine() return nil end
    ns.TestCallouts(false)
    ns.TryCallouts(false)
    ns.SetCalloutSide("ours")
    ns.UpdateCallouts()
    for _, kind in ipairs(ns.NodePads) do
        kind.Test(false)
        kind.Try(false)
        kind.SetNode(nil)
        kind.Update()
    end
end

opt = {}
world = { instance = "pvp", map = 489, group = true, combat = false, locked = true, enabled = true }
match = { board = {}, healers = {} }
ns.InitCallouts(opt)
for _, kind in ipairs(ns.NodePads) do kind.Init(opt) end

-- The pad on the screen, brought up to date
local function Screen()
    ns.UpdateCallouts()
    return Named("BGWinRateCallouts")
end

-- A click on a button of the addon's own making
local function Click(button, which)
    button.scripts.OnClick(button, which or "LeftButton")
end

-- A click on a button of the game's kind, by the mouse or by a key bound to it. The game
-- runs what was laid on the button, in a fight too, and tells the addon after.
-- `held`: the keys held with it, as the game writes them before a name: "shift-", "alt-ctrl-".
local NUMBER = { LeftButton = "1", RightButton = "2", MiddleButton = "3" }
local function Press(button, which, held)
    which, held = which or "LeftButton", held or ""
    local attributes, go = button.attributes, true
    -- What is laid on a button under a name is found as the game finds it, by the mouse
    -- button and by the keys held: the first of five names that has something
    -- (warcraft.wiki.gg/wiki/API_Frame_GetAttribute, with three arguments)
    local function Laid(name)
        local suffix = NUMBER[which]
        for _, full in ipairs({ held .. name .. suffix, "*" .. name .. suffix, held .. name .. "*", "*" .. name .. "*", name }) do
            if attributes[full] ~= nil then return attributes[full] end
        end
    end
    secure = true
    local body = rawget(button, "wrapped") and button.wrapped.OnClick
    if body then
        go = assert(loadstring("local self, button, down = ...\n" .. body))(button, which, false) ~= false
    end
    local line = Laid("macrotext")
    if go and Laid("type") == "macro" and line then
        local slash, text = line:match("^(%S+) (.+)$")
        sent[#sent + 1] = { text, slash == "/i" and "INSTANCE_CHAT" or slash }
    end
    secure = false
    if button.scripts.PostClick then button.scripts.PostClick(button, which, false) end
end

-- A key pressed and let go: the game clicks the button the key is bound to, and what was
-- held with the key is still held then
local function Key(key)
    local name, mouse = (bound[key] or ""):match("^(.-):(.+)$")
    local held = ""
    for _, with in ipairs({ "ALT", "CTRL", "SHIFT" }) do
        if key:find(with .. "-", 1, true) then held = held .. with:lower() .. "-" end
    end
    if name then Press(Named(name), mouse, held) end
end

-- A fight begins: the game tells of it first, and from then on lets nothing protected be touched
local function Fight()
    Fire("PLAYER_REGEN_DISABLED")
    world.combat = true
end

local function Peace()
    world.combat = false
    Fire("PLAYER_REGEN_ENABLED")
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

test("a long list of healers ends where one line of a macro does", function()
    for i = 1, 30 do
        local key = ("healer%02dwithalongname"):format(i)
        match.board[key] = { name = key, class = "PRIEST", side = 1 }
        match.healers[key] = true
    end
    local text = ns.CalloutText(7)
    eq(#("/i " .. text) <= 255, true)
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

test("asked for without names, the words name nobody who carries", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    match.ours = "mark"
    eq(ns.CalloutText(2, false, true), "EFC: our ramp")
    eq(ns.CalloutText(2, true, true), "Our FC going our ramp - escort")
    eq(ns.CalloutText(8, false, true), "Our FC needs help!")
    eq(ns.CalloutText(9, false, true), "We can cap - kill the EFC!")
end)

test("the healers keep their names whenever they are listed: who heals does not change", function()
    match.board.aaa, match.healers.aaa = { name = "Aaa", class = "PRIEST", side = 1 }, true
    eq(ns.CalloutText(7, false, true), "Enemy healers: Aaa (Priest)")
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

test("the words of a place can be asked for either base, whichever is chosen", function()
    eq(ns.CalloutText(4, false, false, "theirs"), "EFC: their roof")
    eq(ns.CalloutText(4, false, false, "ours"), "EFC: our roof")
end)

test("a click on the banner makes the places of the other base, a second click of ours again", function()
    local pad = Screen()
    Press(pad.switch)
    Press(pad.slots[4])
    eq(sent[1][1], "EFC: their roof")
    Press(pad.switch)
    Press(pad.slots[4])
    eq(sent[2][1], "EFC: our roof")
end)

test("a click on the banner sends nothing", function()
    Press(Screen().switch)
    eq(#sent, 0)
end)

test("every pad shows the base chosen on any of them", function()
    local pad, sample = Screen(), ns.CalloutPad(UIParent)
    Press(pad.switch)
    eq(sample.switch.label.text, "Theirs")
    Click(sample.switch)
    eq(pad.switch.label.text, "Ours")
end)

test("the base chosen on the sample of the settings is the one the pad sends for", function()
    local pad, sample = Screen(), ns.CalloutPad(UIParent)
    Click(sample.switch)
    Press(pad.slots[4])
    eq(sent[1][1], "EFC: their roof")
end)

test("the banner is of the faction whose base is chosen: for the Horde its own red one first", function()
    local pad = Screen()
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_01")
    eq(pad.switch.label.text, "Ours")
    Press(pad.switch)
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
    opt.calloutKey11 = "F9"
    local pad = Screen()
    Key("F9")
    eq(pad.switch.icon.texture, "Interface\\Icons\\INV_BannerPVP_02")
    eq(pad.switch.label.text, "Theirs")
end)

test("the key of the switch goes to the other base each time it is pressed, and sends nothing", function()
    opt.calloutKey11 = "F9"
    ns.UpdateCallouts()
    Key("F9")
    eq(ns.CalloutSide(), "theirs")
    Key("F9")
    eq(ns.CalloutSide(), "ours")
    eq(#sent, 0)
end)

test("the key of the switch clicks the banner of the pad, and is shown on it", function()
    opt.calloutKey11 = "F9"
    local pad = Screen()
    eq(bound["F9"], "BGWinRateCalloutSwitch:LeftButton")
    eq(pad.switch.key.text, "F9")
end)

test("after a switch by key the places are of the other base", function()
    opt.calloutKey11, opt.calloutKey2 = "F9", "F2"
    ns.UpdateCallouts()
    Key("F9")
    Key("F2")
    eq(sent[1][1], "EFC: their ramp")
end)

test("a match begins with our own base chosen", function()
    ns.SetCalloutSide("theirs")
    Fire("PLAYER_ENTERING_WORLD")
    eq(ns.CalloutSide(), "ours")
end)

test("the switch has a name, for the settings", function()
    eq(ns.CalloutName(11), "Switch base")
end)

--------------------------------------------------------------------------------------
-- The game sends: in a match it takes no message from an addon, but runs a macro
--------------------------------------------------------------------------------------

test("a click on a place tells the battleground where their carrier is, a right click where ours goes", function()
    local pad = Screen()
    Press(pad.slots[2])
    Press(pad.slots[2], "RightButton")
    eq(#sent, 2)
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[1][2], "INSTANCE_CHAT")
    eq(sent[2][1], "Our FC going our ramp - escort")
end)

test("a click on a phrase says it, with either button of the mouse", function()
    local pad = Screen()
    Press(pad.slots[10])
    Press(pad.slots[10], "RightButton")
    eq(#sent, 2)
    eq(sent[2][1], "Need defense in our flag room")
end)

test("another button of the mouse on a place says nothing, and the pad claims nothing", function()
    local pad = Screen()
    local hint = pad.strip.text
    Press(pad.slots[2], "MiddleButton")
    eq(#sent, 0)
    eq(pad.strip.text, hint)
end)

test("the addon sends nothing by itself, though the game holds its chat back all match long", function()
    opt.calloutKey2 = "F2"
    local pad = Screen()
    Press(pad.slots[2])
    Press(pad.slots[10])
    Key("F2")
    eq(#sent, 3)
    eq(direct, 0)
end)

test("the same words can be said again at once: the game sees to how often", function()
    local pad = Screen()
    Press(pad.slots[2])
    Press(pad.slots[2])
    eq(#sent, 2)
end)

test("while there is no fight the words name who carries", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    Press(Screen().slots[2])
    eq(sent[1][1], "EFC Tunnelrat (Druid): our ramp")
end)

test("who carries is looked at again every second", function()
    local pad = Screen()
    match.theirs = "ada stone"
    Tick()
    Press(pad.slots[2])
    eq(sent[1][1], "EFC Ada Stone: our ramp")
end)

test("as a fight begins the words lose their names: who carries may be another before it ends", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    match.ours = "mark"
    local pad = Screen()
    Fight()
    Press(pad.slots[2])
    Press(pad.slots[2], "RightButton")
    Press(pad.slots[9])
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[2][1], "Our FC going our ramp - escort")
    eq(sent[3][1], "We can cap - kill the EFC!")
    eq(#blocked, 0)
end)

test("after the fight the names are back", function()
    match.theirs = "ada stone"
    local pad = Screen()
    Fight()
    Peace()
    Press(pad.slots[2])
    eq(sent[1][1], "EFC Ada Stone: our ramp")
end)

test("in a fight the banner still goes to the other base, and the places with it", function()
    local pad = Screen()
    Fight()
    Press(pad.switch)
    Press(pad.slots[4])
    Press(pad.slots[4], "RightButton")
    eq(sent[1][1], "EFC: their roof")
    eq(sent[2][1], "Our FC going their roof - escort")
    eq(pad.switch.label.text, "Theirs")
    eq(ns.CalloutSide(), "theirs")
    eq(#blocked, 0)
end)

test("the base chosen in a fight stays chosen after it", function()
    local pad = Screen()
    Fight()
    Press(pad.switch)
    Peace()
    Press(pad.slots[4])
    eq(sent[1][1], "EFC: their roof")
end)

test("in a fight the banner of the settings' sample changes nothing: the game would not let the buttons follow", function()
    Screen()
    local sample = ns.CalloutPad(UIParent)
    Fight()
    Click(sample.switch)
    eq(ns.CalloutSide(), "ours")
    eq(#blocked, 0)
end)

test("in a fight nothing of the pad is touched: it waits for the end", function()
    opt.calloutKey2 = "F2"
    local pad = Screen()
    Fight()
    match.theirs = "ada stone"
    opt.calloutPad, opt.calloutKey2 = false, "F3"
    ns.UpdateCallouts()
    Tick()
    ns.TestCallouts(true)
    ns.TestCallouts(false)
    eq(#blocked, 0)
    eq(pad.shown, true)
    eq(bound["F2"], "BGWinRateCallout2:LeftButton")
    Peace()
    eq(pad.shown, false)
    eq(bound["F2"], nil)
    eq(bound["F3"], "BGWinRateCallout2:LeftButton")
end)

test("with no healer known the button sends nothing, and the pad says why", function()
    local pad = Screen()
    Press(pad.slots[7])
    eq(#sent, 0)
    eq(pad.strip.text, "No enemy healer is known yet")
end)

test("the healers are sent with their names, in a fight too", function()
    match.board.aaa, match.healers.aaa = { name = "Aaa", class = "PRIEST", side = 1 }, true
    local pad = Screen()
    Fight()
    Press(pad.slots[7])
    eq(sent[1][1], "Enemy healers: Aaa (Priest)")
end)

test("in another battleground nothing is sent", function()
    local pad = Screen()
    world.map = 529
    ns.UpdateCallouts()
    Press(pad.slots[2])
    eq(#sent, 0)
end)

test("outside a battleground nothing is sent, in a group or not", function()
    local pad = Screen()
    world.instance, world.map = nil, 0
    ns.UpdateCallouts()
    Press(pad.slots[2])
    eq(#sent, 0)
end)

test("with the callouts switched off nothing is sent", function()
    local pad = Screen()
    opt.callouts = false
    ns.UpdateCallouts()
    Press(pad.slots[2])
    eq(#sent, 0)
end)

test("with the addon switched off nothing is sent", function()
    local pad = Screen()
    world.enabled = false
    ns.UpdateCallouts()
    Press(pad.slots[2])
    eq(#sent, 0)
end)

test("outside the group of the battleground nothing is sent, and the pad shows the words", function()
    world.group = false
    local pad = Screen()
    Press(pad.slots[2])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: EFC: our ramp")
end)

--------------------------------------------------------------------------------------
-- The keys: one for their carrier, the same with Shift for ours
--------------------------------------------------------------------------------------

test("the key of a place tells the battleground where their carrier is", function()
    opt.calloutKey2 = "F2"
    ns.UpdateCallouts()
    Key("F2")
    eq(#sent, 1)
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[1][2], "INSTANCE_CHAT")
end)

test("the same key with Shift tells where ours goes", function()
    opt.calloutKey2 = "F2"
    ns.UpdateCallouts()
    eq(bound["SHIFT-F2"], "BGWinRateCallout2:RightButton")
    Key("SHIFT-F2")
    eq(sent[1][1], "Our FC going our ramp - escort")
end)

test("Shift stands where the game writes it, after what else is held", function()
    opt.calloutKey1, opt.calloutKey2, opt.calloutKey3 = "ALT-1", "ALT-CTRL-F", "CTRL--"
    ns.UpdateCallouts()
    eq(bound["ALT-SHIFT-1"], "BGWinRateCallout1:RightButton")
    eq(bound["ALT-CTRL-SHIFT-F"], "BGWinRateCallout2:RightButton")
    eq(bound["CTRL-SHIFT--"], "BGWinRateCallout3:RightButton")
end)

test("a key that has Shift in it has no second one", function()
    opt.calloutKey2 = "SHIFT-2"
    ns.UpdateCallouts()
    local count = 0
    for _ in pairs(bound) do count = count + 1 end
    eq(bound["SHIFT-2"], "BGWinRateCallout2:LeftButton")
    eq(count, 1)
end)

test("a key set for another button is not taken from it for Shift", function()
    opt.calloutKey2, opt.calloutKey3 = "F2", "SHIFT-F2"
    ns.UpdateCallouts()
    eq(bound["SHIFT-F2"], "BGWinRateCallout3:LeftButton")
end)

test("a phrase is said by its key, and has none with Shift", function()
    opt.calloutKey10 = "F5"
    ns.UpdateCallouts()
    eq(bound["F5"], "BGWinRateCallout10:LeftButton")
    eq(bound["SHIFT-F5"], nil)
    Key("F5")
    eq(sent[1][1], "Need defense in our flag room")
end)

test("other words are said at once", function()
    opt.calloutKey2, opt.calloutKey3 = "F2", "F3"
    ns.UpdateCallouts()
    Key("F2")
    Key("F3")
    eq(#sent, 2)
    eq(sent[2][1], "EFC: our GY")
end)

--------------------------------------------------------------------------------------
-- The keys are ours in Warsong Gulch only
--------------------------------------------------------------------------------------

test("the keys set are bound in Warsong Gulch", function()
    opt.calloutKey2, opt.calloutKey7 = "ALT-2", "F5"
    ns.UpdateCallouts()
    eq(bound["ALT-2"], "BGWinRateCallout2:LeftButton")
    eq(bound["F5"], "BGWinRateCallout7:LeftButton")
end)

test("the keys are given back on leaving", function()
    opt.calloutKey2 = "ALT-2"
    ns.UpdateCallouts()
    world.instance, world.map = nil, 0
    Fire("PLAYER_ENTERING_WORLD")
    eq(bound["ALT-2"], nil)
    eq(bound["ALT-SHIFT-2"], nil)
end)

test("keys still bound after leaving are given back at the next look, whatever the game told", function()
    opt.calloutKey2, opt.calloutPad = "ALT-2", false
    ns.UpdateCallouts()
    eq(bound["ALT-2"], "BGWinRateCallout2:LeftButton")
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
    eq(bound["ALT-SHIFT-2"], nil)
    eq(bound["F6"], "BGWinRateCallout2:LeftButton")
end)

test("in a fight the keys wait for its end", function()
    world.combat = true
    opt.calloutKey1 = "F5"
    ns.UpdateCallouts()
    eq(bound["F5"], nil)
    eq(#blocked, 0)
    Peace()
    eq(bound["F5"], "BGWinRateCallout1:LeftButton")
end)

test("while the settings show the keys they work anywhere, and nothing is sent", function()
    world.instance, world.map = nil, 0
    opt.calloutKey2 = "ALT-2"
    local sample = ns.CalloutPad(UIParent)
    ns.TryCallouts(true)
    eq(bound["ALT-2"], "BGWinRateCallout2:LeftButton")
    Key("ALT-2")
    eq(#sent, 0)
    eq(sample.strip.text, "Not sent here: EFC: our ramp")
    ns.TryCallouts(false)
    eq(bound["ALT-2"], nil)
end)

test("keys the game refused as a fight began are set after it", function()
    opt.calloutKey1 = "F5"
    refuse = function()
        world.combat = true
        ns.CalloutBlocked("SetOverrideBindingClick()")
    end
    ns.UpdateCallouts()
    eq(bound["F5"], nil)
    refuse = nil
    Peace()
    eq(bound["F5"], "BGWinRateCallout1:LeftButton")
end)

test("keys the game refuses outside a fight are not asked for again", function()
    opt.calloutKey1 = "F5"
    refuse = function() ns.CalloutBlocked("SetOverrideBindingClick()") end
    ns.UpdateCallouts()
    local before = asked
    ns.UpdateCallouts()
    eq(asked, before)
end)

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

test("the pad shows what was said, and then its hint again", function()
    local pad = Screen()
    local hint = pad.strip.text
    Press(pad.slots[2])
    eq(pad.strip.text, "EFC: our ramp")
    Pass(4)
    eq(pad.strip.text, hint)
end)

test("the pad shows what the game sent, not what the addon would say now", function()
    match.theirs = "ada stone"
    local pad = Screen()
    Fight()
    Press(pad.slots[2])
    eq(pad.strip.text, "EFC: our ramp")
end)

test("the sample of the settings sends nothing, in a match either: it shows the words", function()
    local sample = ns.CalloutPad(UIParent)
    Click(sample.slots[2])
    Click(sample.slots[2], "RightButton")
    eq(#sent, 0)
    eq(sample.strip.text, "Not sent here: Our FC going our ramp - escort")
end)

test("the sample of the settings shows why a button says nothing", function()
    local sample = ns.CalloutPad(UIParent)
    Click(sample.slots[7])
    eq(sample.strip.text, "No enemy healer is known yet")
end)

test("the sample of the settings is of the addon's own making: the settings open and close in a fight", function()
    local sample = ns.CalloutPad(UIParent)
    eq(rawget(sample, "protected"), nil)
    eq(rawget(sample.slots[2], "protected"), nil)
    eq(rawget(sample.switch, "protected"), nil)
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
    eq(pad.strip.text, "Key: their carrier is there. Shift and the key: ours goes there.")
end)

test("what was just said stays on the pad when the keys are looked at again", function()
    local pad = Screen()
    Press(pad.slots[2])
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

-- The colour a texture was painted, as it is written: the red of the Horde, the blue of the Alliance
local RED, BLUE = "e2574b", "5590ee"
local function Hue(texture)
    local c = type(texture) == "table" and texture.color
    if not c then return "none" end
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- Where a button lies on its pad: left, top, right, bottom, from the pad's top left corner
local function Lies(button)
    local point = button.point
    eq(point[1], "TOPLEFT")
    return point[2], -point[3], point[2] + button.width, -point[3] + button.height
end

test("the head of the pad is the switch: all of it, from side to side, is clicked for the other base", function()
    local pad = ns.CalloutPad(UIParent)
    local left, top, right = Lies(pad.switch)
    eq(left, 1)
    eq(top, 1)
    eq(right, 379)
end)

test("under the head the places stand in one row and the phrases in another, inside the pad and none on another", function()
    local pad = ns.CalloutPad(UIParent)
    eq(pad.width, 380)
    local rows = {}
    for slot = 1, SLOTS - 1 do
        local left, top, right, bottom = Lies(pad.slots[slot])
        eq(left >= 1 and right <= pad.width - 1 and bottom <= pad.height - 1, true)
        -- Under the head, which ends where the switch does
        eq(top >= select(4, Lies(pad.switch)), true)
        rows[top] = rows[top] or {}
        table.insert(rows[top], { left, right, slot })
    end
    local count = 0
    for _, row in pairs(rows) do
        count = count + 1
        for i = 2, #row do eq(row[i][1] >= row[i - 1][2], true) end
        eq(#row, row[1][3] == 1 and 6 or 4)
    end
    eq(count, 2)
    -- The rows do not lie on each other either
    eq(select(4, Lies(pad.slots[1])) <= select(2, Lies(pad.slots[7])), true)
end)

test("a place is large enough to hit in a fight", function()
    local pad = ns.CalloutPad(UIParent)
    for slot = 1, 6 do
        eq(pad.slots[slot].width >= 44 and pad.slots[slot].height >= 28, true)
    end
end)

test("a place wears the colour of the faction whose base is chosen along its foot, the middle that of neither", function()
    local pad = Screen()
    eq(Hue(pad.slots[1].band), RED)
    eq(Hue(pad.slots[5].band), RED)
    local middle = Hue(pad.slots[6].band)
    eq(middle ~= RED and middle ~= BLUE and middle ~= "none", true)
    Press(pad.switch)
    eq(Hue(pad.slots[1].band), BLUE)
    eq(Hue(pad.slots[5].band), BLUE)
    eq(Hue(pad.slots[6].band), middle)
end)

test("a place just pressed wears the colour of the team spoken of, and after a moment that of its base again", function()
    local pad = Screen()
    -- Their carrier, said by a player of the Horde: the Alliance
    Press(pad.slots[2])
    eq(Hue(pad.slots[2].band), BLUE)
    Pass(1)
    eq(Hue(pad.slots[2].band), RED)
    -- And ours, of a place in their base
    Press(pad.switch)
    Press(pad.slots[2], "RightButton")
    eq(Hue(pad.slots[2].band), RED)
    Pass(1)
    eq(Hue(pad.slots[2].band), BLUE)
end)

test("the base switched while a place is lit: after the moment the place wears the colour of the new base", function()
    local pad = Screen()
    Press(pad.slots[2], "RightButton")
    Press(pad.switch)
    eq(Hue(pad.slots[2].band), RED)
    Pass(1)
    eq(Hue(pad.slots[2].band), BLUE)
end)

test("the middle just pressed is lit as any place, and wears no faction's colour after", function()
    local pad = Screen()
    local middle = Hue(pad.slots[6].band)
    Press(pad.slots[6])
    eq(Hue(pad.slots[6].band), BLUE)
    Pass(1)
    eq(Hue(pad.slots[6].band), middle)
end)

test("the name of a button stands beside its key; with no key it stands alone, in all the room", function()
    opt.calloutKey2, opt.calloutKey8 = "F2", "F8"
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    eq(pad.slots[2].label.text, "Ramp")
    eq(pad.slots[2].alone.text, "")
    eq(pad.slots[3].label.text, "")
    eq(pad.slots[3].alone.text, "GY")
    eq(pad.slots[8].label.text, "FC help")
    eq(pad.slots[8].alone.text, "")
    eq(pad.slots[9].label.text, "")
    eq(pad.slots[9].alone.text, "Kill EFC")
end)

test("a key set in a fight is shown at once, by the texts alone: nothing of the game's buttons is touched", function()
    local pad = Screen()
    Fight()
    ns.SetCalloutKey(2, "F2")
    eq(pad.slots[2].key.text, "F2")
    eq(pad.slots[2].label.text, "Ramp")
    eq(pad.slots[2].alone.text, "")
    eq(#blocked, 0)
end)

test("a phrase wider than its room beside the key is written smaller, and never under 10", function()
    -- Of this width "Kill EFC" is 57 at 13, with room for 54; "Need D" is 43
    world.measure = function(text) return #(text.text or "") * (text.fontSize or 0) * 0.55 end
    local pad = ns.CalloutPad(UIParent)
    eq(pad.slots[9].label.fontSize, 12)
    eq(pad.slots[10].label.fontSize, 13)
    -- Alone it has the room of the key as well
    eq(pad.slots[9].alone.fontSize, 13)
    world.measure = function(text) return #(text.text or "") * (text.fontSize or 0) * 3 end
    pad = ns.CalloutPad(UIParent)
    eq(pad.slots[9].label.fontSize, 10)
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
    eq(lines[1], "Click, or the key")
    eq(lines[2], "EFC Tunnelrat (Druid): our ramp")
    eq(lines[3], "Right-click, or Shift and the key")
    eq(lines[4], "Our FC going our ramp - escort")
end)

test("pointing at a place of the pad in a fight shows the words as the game will send them", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    local pad = Screen()
    Fight()
    local lines = Pointed(pad.slots[2])
    eq(lines[2], "EFC: our ramp")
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
    local pad = Screen()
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

test("with the pad switched off the keys still say their words", function()
    opt.calloutPad, opt.calloutKey2 = false, "F2"
    local pad = Screen()
    eq(pad.shown, false)
    Key("F2")
    eq(sent[1][1], "EFC: our ramp")
end)

test("the pad stands under the team line, and in its place while that is hidden", function()
    local line = Widget()
    line.x, line.top, line.bottom = 400, 300, 250
    function ns.TeamLine() return line end
    local pad = Screen()
    local under = pad.point
    line.shown = false
    ns.UpdateCallouts()
    local inPlace = pad.point
    eq(under[1], "TOP")
    eq(under[3], "BOTTOMLEFT")
    eq(under[4], 400)
    eq(under[5], 246)
    eq(inPlace[4], 400)
    eq(inPlace[5], 300)
end)

test("the pad is tied to the screen, never to the team line: that could then not be moved in a fight", function()
    local line = Widget()
    function ns.TeamLine() return line end
    eq(Screen().point[2], UIParent)
end)

test("with no team line the pad has a place of its own", function()
    local point = Screen().point
    eq(point[1], "TOP")
    eq(point[2], UIParent)
    eq(point[3], "TOP")
end)

test("a team line moved in a fight is followed after it", function()
    local line = Widget()
    line.x, line.top, line.bottom = 400, 300, 250
    function ns.TeamLine() return line end
    local pad = Screen()
    Fight()
    line.x = 500
    Tick()
    eq(pad.point[4], 400)
    eq(#blocked, 0)
    Peace()
    eq(pad.point[4], 500)
end)

test("the pad on the screen shows the keys as they are set", function()
    ns.UpdateCallouts()
    ns.SetCalloutKey(2, "ALT-2")
    eq(Named("BGWinRateCallouts").slots[2].key.text, "A-2")
end)

test("/bgwr say tells of the keys, of what the game sends for a button, and of who carries", function()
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
    eq(all:find("Ramp sends: /i EFC: our ramp", 1, true) ~= nil, true)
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
    if not ok then error(why, 0) end
    eq(words[1], "Switch base")
    eq(words[2], "Tunnel")
    -- And after those of the gulch the fifteen of the basin, the nodes down the first column
    eq(words[12], "ST")
    eq(words[15], "LM")
    -- And then the twenty of the islands: a base, the flag cell under it, and so across
    eq(words[27], "Cove")
    eq(words[28], "FC Cove")
    eq(words[29], "Inc")
    eq(words[31], "Tower")
    eq(#words, 11 + 15 + 20)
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
    Press(pad.slots[2])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): our ramp")
    Press(pad.slots[2], "RightButton")
    eq(pad.strip.text, "Not sent here: FC Bannerman going our ramp - escort")
    Press(pad.slots[7])
    eq(pad.strip.text, "Not sent here: Enemy healers: Holybolt (Priest), Tidecaller (Shaman)")
    eq(#sent, 0)
end)

test("tried outside, the banner goes to the other base as in a match", function()
    Outside()
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    Press(pad.switch)
    Press(pad.slots[4])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): their roof")
end)

test("tried outside, the keys are ours, and given back when the test ends", function()
    Outside()
    opt.calloutKey2 = "ALT-2"
    ns.TestCallouts(true)
    eq(bound["ALT-2"], "BGWinRateCallout2:LeftButton")
    Key("ALT-SHIFT-2")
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
    Press(pad.slots[2])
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
    for _, name in ipairs(OTHERS) do bare[name] = ns[name] end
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

--------------------------------------------------------------------------------------
-- The pad is made of the game's own buttons: when the game lets it be
--------------------------------------------------------------------------------------

-- Another copy of the addon, as after the game was started: it has made no pad yet.
-- The second value takes it out of the game again.
local function Fresh()
    local copy = {}
    for _, name in ipairs(OTHERS) do copy[name] = ns[name] end
    local firstFrame, firstTicker = #frames + 1, #tickers + 1
    for _, file in ipairs({ "Locales/Locales.lua", "Theme.lua", "Callouts.lua" }) do
        assert(loadfile(file))("BGWinRate", copy)
    end
    return copy, function()
        for i = #frames, firstFrame, -1 do frames[i].events = {} end
        for i = #tickers, firstTicker, -1 do tickers[i] = nil end
    end
end

test("a pad first wanted in a fight is made after it", function()
    local copy, Gone = Fresh()
    local before = Count("BGWinRateCallouts")
    world.combat = true
    copy.InitCallouts(opt)
    local during, forbidden = Count("BGWinRateCallouts"), #blocked
    Peace()
    local after = Count("BGWinRateCallouts")
    Gone()
    eq(during, before)
    eq(forbidden, 0)
    eq(after, before + 1)
end)

test("a pad the game does not let be made is told of once, and nothing else breaks", function()
    local copy, Gone = Fresh()
    local said = {}
    function copy.Say(text, ...) said[#said + 1] = text:format(...) end
    world.noSecure = true
    local ok, why = pcall(function()
        copy.InitCallouts(opt)
        copy.UpdateCallouts()
        copy.SetCalloutSide("theirs")
        copy.TestCallouts(true)
    end)
    world.noSecure = nil
    Gone()
    if not ok then error(why, 0) end
    eq(#said, 1)
end)

test("a click on a place with a key held sends as one without", function()
    local pad = Screen()
    Press(pad.slots[2], "LeftButton", "ctrl-")
    eq(sent[1][1], "EFC: our ramp")
    Press(pad.slots[2], "RightButton", "shift-")
    eq(sent[2][1], "Our FC going our ramp - escort")
end)

--------------------------------------------------------------------------------------
-- Arathi Basin: a node is chosen and stays, and the buttons under the head speak of it
--------------------------------------------------------------------------------------

local NODES, SAYS = 5, 10      -- the nodes; the six numbers and the four phrases

-- Every pad brought up to date
local function All()
    ns.UpdateCallouts()
    for _, kind in ipairs(ns.NodePads) do kind.Update() end
end

-- A match of Arathi Basin just begun: its pad on the screen
local function Basin()
    world.map = 529
    All()
    return Named("BGWinRateArathi")
end

-- Out of every battleground
local function Away()
    world.instance, world.map = nil, 0
    All()
end

test("what is said of a node: that enemies come, how many, and the four phrases", function()
    eq(ns.Arathi.Text(3, 1), "Inc BS")
    eq(ns.Arathi.Text(3, 4), "Inc BS: 3")
    eq(ns.Arathi.Text(3, 6), "Inc BS: 5+")
    eq(ns.Arathi.Text(1, 7), "ST safe")
    eq(ns.Arathi.Text(2, 8), "LM needs help")
    eq(ns.Arathi.Text(4, 9), "GM taken")
    eq(ns.Arathi.Text(5, 10), "Attack Farm")
end)

test("in Arathi Basin the pad of the basin is on the screen, and that of the gulch is not", function()
    local gulch = Screen()
    eq(gulch.shown, true)
    local pad = Basin()
    eq(pad ~= nil, true)
    eq(pad.shown, true)
    eq(gulch.shown, false)
end)

test("in Warsong Gulch the pad of the basin is not on the screen", function()
    local pad = Basin()
    world.map = 489
    ns.Arathi.Update()
    eq(pad.shown, false)
end)

test("before a node is chosen a button sends nothing, and the pad tells to choose one", function()
    local pad = Basin()
    Press(pad.says[4])
    eq(#sent, 0)
    eq(pad.strip.text, "Choose a node first")
end)

test("a click on a node chooses it without a word, and then a number tells how many come there", function()
    local pad = Basin()
    Press(pad.tabs[3])
    eq(#sent, 0)
    eq(ns.Arathi.Node(), 3)
    Press(pad.says[4])
    eq(#sent, 1)
    eq(sent[1][1], "Inc BS: 3")
    eq(sent[1][2], "INSTANCE_CHAT")
    eq(pad.strip.text, "Inc BS: 3")
end)

test("the node stays chosen: every button speaks of it until another is chosen", function()
    local pad = Basin()
    Press(pad.tabs[3])
    Press(pad.says[1])
    Press(pad.says[7])
    Press(pad.tabs[5])
    Press(pad.says[8])
    eq(#sent, 3)
    eq(sent[1][1], "Inc BS")
    eq(sent[2][1], "BS safe")
    eq(sent[3][1], "Farm needs help")
end)

test("in a fight a node is chosen all the same: the game itself lays its words on the buttons", function()
    local pad = Basin()
    Press(pad.tabs[1])
    Fight()
    Press(pad.tabs[4])
    Press(pad.says[3])
    eq(#blocked, 0)
    eq(ns.Arathi.Node(), 4)
    eq(sent[1][1], "Inc GM: 2")
end)

test("a right click on a node tells at once that enemies come there, and the node chosen stays", function()
    local pad = Basin()
    Press(pad.tabs[3])
    Press(pad.tabs[2], "RightButton")
    eq(sent[1][1], "Inc LM")
    eq(pad.strip.text, "Inc LM")
    eq(ns.Arathi.Node(), 3)
    Press(pad.says[2])
    eq(sent[2][1], "Inc BS: 1")
end)

test("a match begins with no node chosen", function()
    local pad = Basin()
    Press(pad.tabs[3])
    Fire("PLAYER_ENTERING_WORLD")
    eq(ns.Arathi.Node(), nil)
    Press(pad.says[2])
    eq(#sent, 0)
end)

test("outside the group of the battleground the basin sends nothing: the pad shows what would be", function()
    world.group = false
    local pad = Basin()
    Press(pad.tabs[3])
    Press(pad.says[4])
    eq(pad.strip.text, "Not sent here: Inc BS: 3")
    Press(pad.tabs[2], "RightButton")
    eq(pad.strip.text, "Not sent here: Inc LM")
    eq(#sent, 0)
end)

test("the foot of the basin's pad tells to choose a node, and then names the one chosen", function()
    local pad = Basin()
    eq(pad.strip.text, "Click a node first. Right-click one: enemies come there.")
    Press(pad.tabs[3])
    eq(pad.strip.text, "Speaks of BS. Right-click a node: enemies come there.")
    opt.arathiKey1 = "F1"
    ns.Arathi.Update()
    eq(pad.strip.text, "Speaks of BS. Shift and the key of a node: enemies come there.")
end)

test("what was said stands on the foot for a moment, and then the hint again", function()
    local pad = Basin()
    Press(pad.tabs[3])
    Press(pad.says[7])
    eq(pad.strip.text, "BS safe")
    Pass(4)
    eq(pad.strip.text, "Speaks of BS. Right-click a node: enemies come there.")
end)

test("the node chosen wears gold along its foot, and no other node wears a colour", function()
    local pad = Basin()
    for n = 1, NODES do eq(pad.tabs[n].band.shown, false) end
    Press(pad.tabs[3])
    eq(pad.tabs[3].band.shown, true)
    eq(Hue(pad.tabs[3].band), "e8b04a")
    Press(pad.tabs[2])
    eq(pad.tabs[3].band.shown, false)
    eq(pad.tabs[2].band.shown, true)
end)

test("the numbers wear the colour of the other team along their foot, and a phrase wears none", function()
    world.faction = "Horde"
    local pad = Basin()
    for what = 1, 6 do eq(Hue(pad.says[what].band), BLUE) end
    for what = 7, SAYS do eq(rawget(pad.says[what], "band"), nil) end
    world.faction = "Alliance"
    ns.Arathi.Update()
    eq(Hue(pad.says[1].band), RED)
end)

test("a button just pressed is lit for a moment: in their colour for enemies who come, in ours for a node that is safe", function()
    world.faction = "Horde"
    local pad = Basin()
    Press(pad.tabs[3])
    Press(pad.says[4])
    eq(pad.says[4].lit.shown, true)
    eq(Hue(pad.says[4].lit), BLUE)
    Press(pad.says[7])
    eq(Hue(pad.says[7].lit), RED)
    Pass(1)
    eq(pad.says[4].lit.shown, false)
    eq(pad.says[7].lit.shown, false)
end)

test("a node told of by a right click is lit for a moment in the colour of the other team", function()
    world.faction = "Horde"
    local pad = Basin()
    Press(pad.tabs[2], "RightButton")
    eq(pad.tabs[2].band.shown, true)
    eq(Hue(pad.tabs[2].band), BLUE)
    Pass(1)
    eq(pad.tabs[2].band.shown, false)
end)

test("the nodes stand in the head, the numbers under them and the phrases under those, inside the pad and none on another", function()
    local pad = ns.Arathi.Pad(UIParent)
    eq(pad.width, 380)
    eq(#pad.tabs, NODES)
    eq(#pad.says, SAYS)
    local boxes = {}
    for i, button in ipairs(pad.slots) do
        local left, top, right, bottom = Lies(button)
        if left < 0 or top < 0 or right > pad.width or bottom > pad.height then error("button " .. i .. " is not inside the pad", 0) end
        for j, other in ipairs(boxes) do
            if left < other[3] and other[1] < right and top < other[4] and other[2] < bottom then
                error(("buttons %d and %d lie on each other"):format(j, i), 0)
            end
        end
        boxes[i] = { left, top, right, bottom }
    end
    -- Three rows, one under the other
    for i = 2, 5 do eq(boxes[i][2], boxes[1][2]) end
    for i = 7, 11 do eq(boxes[i][2], boxes[6][2]) end
    for i = 13, 15 do eq(boxes[i][2], boxes[12][2]) end
    eq(boxes[6][2] >= boxes[1][4], true)
    eq(boxes[12][2] >= boxes[6][4], true)
end)

test("a number of the basin is large enough to hit", function()
    local pad = ns.Arathi.Pad(UIParent)
    for what = 1, 6 do
        eq(pad.says[what].width >= 44, true)
        eq(pad.says[what].height >= 28, true)
    end
end)

test("the keys of the basin are bound in Arathi Basin and those of the gulch are not, and the other way round", function()
    opt.calloutKey2, opt.arathiKey3, opt.arathiKey9 = "F2", "F3", "N3"
    Screen()
    ns.Arathi.Update()
    eq(bound.F2, "BGWinRateCallout2:LeftButton")
    eq(bound.F3, nil)
    Basin()
    eq(bound.F3, "BGWinRateArathiNode3:LeftButton")
    eq(bound["SHIFT-F3"], "BGWinRateArathiNode3:RightButton")
    eq(bound.N3, "BGWinRateArathiSay4:LeftButton")
    eq(bound["SHIFT-N3"], nil)
    eq(bound.F2, nil)
end)

test("the key of a node chooses it, and with Shift tells that enemies come there; the key of a number tells how many", function()
    opt.arathiKey3, opt.arathiKey2, opt.arathiKey9 = "F3", "F2", "N3"
    Basin()
    Key("F3")
    eq(#sent, 0)
    eq(ns.Arathi.Node(), 3)
    Key("N3")
    eq(sent[1][1], "Inc BS: 3")
    Key("SHIFT-F2")
    eq(sent[2][1], "Inc LM")
    eq(ns.Arathi.Node(), 3)
end)

test("a key given to a second button of the basin is taken from the first", function()
    opt.arathiKey1 = "F5"
    ns.Arathi.SetKey(7, "F5")
    eq(opt.arathiKey1, "")
    eq(opt.arathiKey7, "F5")
end)

test("the keys of the basin are written on its buttons: the name beside the key, or alone", function()
    opt.arathiKey3, opt.arathiKey9 = "F3", "NUMPAD3"
    local pad = Basin()
    eq(pad.tabs[3].key.text, "F3")
    eq(pad.tabs[3].label.text, "BS")
    eq(pad.tabs[3].alone.text, "")
    eq(pad.tabs[2].key.text, "")
    eq(pad.tabs[2].label.text, "")
    eq(pad.tabs[2].alone.text, "LM")
    eq(pad.says[4].key.text, "N3")
    eq(pad.says[4].label.text, "3")
end)

test("a key of the basin set in a fight is bound after it, and nothing is forbidden", function()
    local pad = Basin()
    Fight()
    ns.Arathi.SetKey(3, "F3")
    eq(#blocked, 0)
    eq(bound.F3, nil)
    eq(pad.tabs[3].key.text, "F3")
    Peace()
    eq(bound.F3, "BGWinRateArathiNode3:LeftButton")
end)

test("with the callouts off the pad of the basin is not shown and its keys are not bound", function()
    opt.arathiKey3, opt.callouts = "F3", false
    local pad = Basin()
    eq(pad.shown, false)
    eq(bound.F3, nil)
end)

test("with the pad not shown the keys of the basin work all the same", function()
    opt.arathiKey3, opt.arathiKey9, opt.calloutPad = "F3", "N3", false
    local pad = Basin()
    eq(pad.shown, false)
    Key("F3")
    Key("N3")
    eq(sent[1][1], "Inc BS: 3")
end)

test("a match of the basin come into in a fight: the pad waits for its end, and nothing is forbidden", function()
    local pad = Basin()
    world.map = 489
    ns.Arathi.Update()
    eq(pad.shown, false)
    Fight()
    world.map = 529
    ns.Arathi.Update()
    Tick()
    eq(#blocked, 0)
    eq(pad.shown, false)
    Peace()
    eq(pad.shown, true)
end)

test("the pad of the basin can be tried outside a battleground: nothing is sent, the words are shown", function()
    Away()
    ns.Arathi.Test(true)
    local pad = Named("BGWinRateArathi")
    eq(pad.shown, true)
    eq(ns.Arathi.Testing(), true)
    Press(pad.tabs[3])
    Press(pad.says[4])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: Inc BS: 3")
    ns.Arathi.Test(false)
    eq(pad.shown, false)
end)

test("one pad is tried at a time: that of the gulch or that of the basin", function()
    Away()
    ns.TestCallouts(true)
    ns.Arathi.Test(true)
    eq(ns.TestingCallouts(), false)
    eq(Named("BGWinRateCallouts").shown, false)
    eq(Named("BGWinRateArathi").shown, true)
    ns.TestCallouts(true)
    eq(ns.Arathi.Testing(), false)
    eq(Named("BGWinRateArathi").shown, false)
    eq(Named("BGWinRateCallouts").shown, true)
end)

test("the sample of the basin in the settings sends nothing: it shows the words, and its nodes are chosen by a click", function()
    local sample = ns.Arathi.Pad(UIParent)
    eq(rawget(sample, "protected"), nil)
    Click(sample.tabs[3])
    eq(ns.Arathi.Node(), 3)
    Click(sample.says[4])
    eq(sample.strip.text, "Not sent here: Inc BS: 3")
    Click(sample.tabs[2], "RightButton")
    eq(sample.strip.text, "Not sent here: Inc LM")
    eq(ns.Arathi.Node(), 3)
    eq(#sent, 0)
end)

test("the node chosen on the sample of the settings is the one the pad of the basin sends for", function()
    local pad, sample = Basin(), ns.Arathi.Pad(UIParent)
    Click(sample.tabs[4])
    Press(pad.says[1])
    eq(sent[1][1], "Inc GM")
end)

test("in a fight the sample of the settings chooses no node: the game would not let the buttons follow", function()
    local pad, sample = Basin(), ns.Arathi.Pad(UIParent)
    Press(pad.tabs[1])
    Fight()
    Click(sample.tabs[4])
    eq(ns.Arathi.Node(), 1)
    eq(#blocked, 0)
end)

test("a right click on a node with a key held tells that enemies come there, as one without", function()
    local pad = Basin()
    Press(pad.tabs[2], "RightButton", "alt-")
    eq(sent[1][1], "Inc LM")
end)

test("/bgwr say tells of the basin: the node chosen, the keys, and what the game sends for a button", function()
    opt.arathiKey3 = "F3"
    local pad = Basin()
    Press(pad.tabs[3])
    local lines = {}
    local say = ns.Say
    function ns.Say(text, ...) lines[#lines + 1] = text:format(...) end
    local ok, err = pcall(ns.Arathi.Status)
    ns.Say = say
    if not ok then error(err, 0) end
    local all = table.concat(lines, "\n")
    eq(all:find("in Arathi Basin true", 1, true) ~= nil, true)
    eq(all:find("node chosen BS", 1, true) ~= nil, true)
    eq(all:find("keys: BS F3", 1, true) ~= nil, true)
    eq(all:find("bound now: 3=F3", 1, true) ~= nil, true)
    eq(all:find("3 sends: /i Inc BS: 3", 1, true) ~= nil, true)
    eq(all:find("right click on LM sends: /i Inc LM", 1, true) ~= nil, true)
end)

-- The page of the settings, built
local function Built()
    local page = Widget()
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget) return widget end
    kit.Live = kit.Add
    CalloutsPage().Build(page, kit)
    return page
end

test("the settings page shows one battleground at a time: the gulch first, and a chip for each", function()
    local page = Built()
    eq(#page.chips, 3)
    eq(page.views[1].shown, true)
    eq(page.views[2].shown, false)
    Click(page.chips[2])
    eq(page.views[1].shown, false)
    eq(page.views[2].shown, true)
    Click(page.chips[1])
    eq(page.views[1].shown, true)
    eq(page.views[2].shown, false)
end)

test("the button of the settings page tries the pad of the battleground shown", function()
    Away()
    local page = Built()
    Click(page.chips[2])
    Click(page.try)
    eq(ns.Arathi.Testing(), true)
    eq(ns.TestingCallouts(), false)
    eq(Named("BGWinRateArathi").shown, true)
    Click(page.try)
    eq(ns.Arathi.Testing(), false)
    Click(page.chips[1])
    Click(page.try)
    eq(ns.TestingCallouts(), true)
    eq(ns.Arathi.Testing(), false)
end)

test("while the settings show a battleground its keys work, to be tried, and those of the other do not", function()
    opt.calloutKey2, opt.arathiKey3 = "F2", "F3"
    Away()
    local page = Built()
    eq(bound.F2, nil)
    page.scripts.OnShow()
    eq(bound.F2, "BGWinRateCallout2:LeftButton")
    eq(bound.F3, nil)
    Click(page.chips[2])
    eq(bound.F2, nil)
    eq(bound.F3, "BGWinRateArathiNode3:LeftButton")
    page.scripts.OnHide()
    eq(bound.F2, nil)
    eq(bound.F3, nil)
end)

test("a key of the basin is set on the settings page", function()
    local theme, boxes = ns.Theme, {}
    local KeyBox = theme.KeyBox
    theme.KeyBox = function(parent, width, get, set)
        boxes[#boxes + 1] = { get = get, set = set }
        return KeyBox(parent, width, get, set)
    end
    local ok, why = pcall(Built)
    theme.KeyBox = KeyBox
    if not ok then error(why, 0) end
    eq(#boxes, 11 + 15 + 20)
    -- The first of the basin: its first node
    boxes[12].set("F7")
    eq(opt.arathiKey1, "F7")
    eq(boxes[12].get(), "F7")
end)

test("after an update that brought Nodes.lua, until the game starts again, the settings page is of Warsong Gulch alone", function()
    local copy, Gone = Fresh()
    assert(loadfile("Pages.lua"))("BGWinRate", copy)
    copy.InitCallouts(opt)
    local page = Widget()
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget) return widget end
    kit.Live = kit.Add
    local ok, why = pcall(function()
        for _, each in ipairs(copy.Pages) do
            if each.name == "Callouts" then each.Build(page, kit) end
        end
    end)
    Gone()
    if not ok then error(why, 0) end
    eq(#page.views, 1)
    eq(#page.chips, 0)
end)

--------------------------------------------------------------------------------------
-- Darkspear Islands: four bases and the middle, where a flag stands. The nodes are as in
-- Arathi Basin, and under each is a cell that tells where a flag carrier goes
--------------------------------------------------------------------------------------

-- A match of Darkspear Islands just begun: its pad on the screen
local function Islands()
    world.map = 2997
    All()
    return Named("BGWinRateDarkspear")
end

test("what is said in the islands: of a node as in Arathi Basin, and where a flag carrier goes", function()
    eq(ns.Darkspear.Text(2, 4), "Inc Tower: 3")
    eq(ns.Darkspear.Text(1, 1), "Inc Cove")
    eq(ns.Darkspear.Text(5, 8), "Mid needs help")
    eq(ns.Darkspear.Text(4, 9), "Ruins taken")
    eq(ns.Darkspear.FlagText(2, false), "EFC going Tower")
    eq(ns.Darkspear.FlagText(3, true), "Our FC going Camp - escort")
    eq(ns.Darkspear.FlagText(5, false), "Flag is up - get it")
    eq(ns.Darkspear.FlagText(5, true), "Flag is up - get it")
end)

test("a button of the islands has a name for the settings: a node, a flag cell by its base, a number, a phrase", function()
    eq(ns.Darkspear.slots, 20)
    eq(ns.Darkspear.Name(2), "Tower")
    eq(ns.Darkspear.Name(5), "Mid")
    eq(ns.Darkspear.Name(7), "FC Tower")
    eq(ns.Darkspear.Name(10), "Flag up")
    eq(ns.Darkspear.Name(11), "Inc")
    eq(ns.Darkspear.Name(14), "3")
    eq(ns.Darkspear.Name(20), "Attack")
    -- Arathi Basin has no flag: its buttons are numbered as they were
    eq(ns.Arathi.slots, 15)
    eq(ns.Arathi.Name(6), "Inc")
end)

test("in the islands their own pad is on the screen, and no other; and it is on no other battleground's", function()
    local gulch, basin = Screen(), Basin()
    local pad = Islands()
    eq(pad ~= nil, true)
    eq(pad.shown, true)
    eq(gulch.shown, false)
    eq(basin.shown, false)
    Basin()
    eq(pad.shown, false)
    eq(basin.shown, true)
end)

test("a node of the islands is chosen as one of the basin is, and a number tells how many come there", function()
    local pad = Islands()
    Press(pad.says[4])
    eq(#sent, 0)
    eq(pad.strip.text, "Choose a node first")
    Press(pad.tabs[3])
    Press(pad.says[4])
    eq(sent[1][1], "Inc Camp: 3")
    eq(ns.Darkspear.Node(), 3)
    eq(ns.Arathi.Node(), nil)
    Press(pad.tabs[5], "RightButton")
    eq(sent[2][1], "Inc Mid")
    eq(ns.Darkspear.Node(), 3)
end)

test("a click on the flag cell under a base tells that their carrier goes there, and a right click that ours does", function()
    local pad = Islands()
    Press(pad.flags[2])
    eq(#sent, 1)
    eq(sent[1][1], "EFC going Tower")
    eq(sent[1][2], "INSTANCE_CHAT")
    eq(pad.strip.text, "EFC going Tower")
    Press(pad.flags[3], "RightButton")
    eq(sent[2][1], "Our FC going Camp - escort")
    eq(pad.strip.text, "Our FC going Camp - escort")
end)

test("a flag cell needs no node chosen, and leaves the one chosen as it is", function()
    local pad = Islands()
    Press(pad.flags[1])
    eq(sent[1][1], "EFC going Cove")
    eq(ns.Darkspear.Node(), nil)
    Press(pad.tabs[3])
    Press(pad.flags[2])
    eq(ns.Darkspear.Node(), 3)
    Press(pad.says[2])
    eq(sent[3][1], "Inc Camp: 1")
end)

test("the cell under the middle tells that the flag is up, by either button of the mouse", function()
    local pad = Islands()
    Press(pad.flags[5])
    Press(pad.flags[5], "RightButton")
    eq(#sent, 2)
    eq(sent[1][1], "Flag is up - get it")
    eq(sent[2][1], "Flag is up - get it")
end)

test("in a fight a flag cell sends all the same, and nothing is forbidden", function()
    local pad = Islands()
    Fight()
    Press(pad.flags[4])
    Press(pad.flags[4], "RightButton")
    eq(#blocked, 0)
    eq(sent[1][1], "EFC going Ruins")
    eq(sent[2][1], "Our FC going Ruins - escort")
end)

test("a click on a flag cell with a key held sends as one without", function()
    local pad = Islands()
    Press(pad.flags[2], "LeftButton", "ctrl-")
    eq(sent[1][1], "EFC going Tower")
    Press(pad.flags[2], "RightButton", "shift-")
    eq(sent[2][1], "Our FC going Tower - escort")
    Press(pad.flags[5], "LeftButton", "alt-")
    eq(sent[3][1], "Flag is up - get it")
end)

test("outside the group of the battleground a flag cell sends nothing: the pad shows what would be", function()
    world.group = false
    local pad = Islands()
    Press(pad.flags[2], "RightButton")
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: Our FC going Tower - escort")
    Press(pad.flags[5])
    eq(pad.strip.text, "Not sent here: Flag is up - get it")
end)

test("a flag cell just pressed is lit for a moment: in their colour for their carrier, in ours for ours", function()
    world.faction = "Horde"
    local pad = Islands()
    Press(pad.flags[2])
    eq(pad.flags[2].lit.shown, true)
    eq(Hue(pad.flags[2].lit), BLUE)
    Press(pad.flags[2], "RightButton")
    eq(Hue(pad.flags[2].lit), RED)
    Pass(1)
    eq(pad.flags[2].lit.shown, false)
end)

test("a flag cell under a base wears their colour at its left and ours at its right, and the one under the middle none", function()
    world.faction = "Horde"
    local pad = Islands()
    eq(Hue(pad.flags[1].theirs), BLUE)
    eq(Hue(pad.flags[1].ours), RED)
    eq(rawget(pad.flags[5], "theirs"), nil)
    world.faction = "Alliance"
    ns.Darkspear.Update()
    eq(Hue(pad.flags[1].theirs), RED)
    eq(Hue(pad.flags[1].ours), BLUE)
end)

test("the flag cells stand under the nodes, each under its own, and over the numbers: inside the pad and none on another", function()
    local pad = ns.Darkspear.Pad(UIParent)
    eq(pad.width, 380)
    eq(#pad.tabs, 5)
    eq(#pad.flags, 5)
    eq(#pad.says, 10)
    eq(#pad.slots, 20)
    local boxes = {}
    for i, button in ipairs(pad.slots) do
        local left, top, right, bottom = Lies(button)
        if left < 0 or top < 0 or right > pad.width or bottom > pad.height then error("button " .. i .. " is not inside the pad", 0) end
        for j, other in ipairs(boxes) do
            if left < other[3] and other[1] < right and top < other[4] and other[2] < bottom then
                error(("buttons %d and %d lie on each other"):format(j, i), 0)
            end
        end
        boxes[i] = { left, top, right, bottom }
    end
    for n = 1, 5 do
        eq(pad.slots[n], pad.tabs[n])
        eq(pad.slots[5 + n], pad.flags[n])
        -- Under its node, as wide as it
        eq(boxes[5 + n][1], boxes[n][1])
        eq(boxes[5 + n][3], boxes[n][3])
        eq(boxes[5 + n][2] >= boxes[n][4], true)
    end
    eq(pad.slots[11], pad.says[1])
    eq(boxes[11][2] >= boxes[6][4], true)
    -- The foot has its room under the phrases
    eq(pad.height - boxes[20][4] >= 19, true)
end)

test("the pad of the basin has no flag cells, and is as high as it was", function()
    local basin, islands = ns.Arathi.Pad(UIParent), ns.Darkspear.Pad(UIParent)
    eq(basin.height, 114)
    eq(#basin.slots, 15)
    eq(#basin.flags, 0)
    eq(islands.height > basin.height, true)
    eq(ns.Arathi.height, 114)
    eq(ns.Darkspear.height, islands.height)
end)

test("a flag cell is large enough to hit", function()
    local pad = ns.Darkspear.Pad(UIParent)
    for n = 1, 5 do
        eq(pad.flags[n].width >= 44, true)
        eq(pad.flags[n].height >= 20, true)
    end
end)

test("the keys of the islands are bound there only: a flag cell by its key, and with Shift by the right button", function()
    opt.darkspearKey2, opt.darkspearKey7, opt.darkspearKey10, opt.darkspearKey14 = "F2", "G", "B", "N3"
    opt.arathiKey3 = "F3"
    Islands()
    eq(bound.F2, "BGWinRateDarkspearNode2:LeftButton")
    eq(bound["SHIFT-F2"], "BGWinRateDarkspearNode2:RightButton")
    eq(bound.G, "BGWinRateDarkspearFlag2:LeftButton")
    eq(bound["SHIFT-G"], "BGWinRateDarkspearFlag2:RightButton")
    eq(bound.B, "BGWinRateDarkspearFlag5:LeftButton")
    eq(bound["SHIFT-B"], nil)
    eq(bound.N3, "BGWinRateDarkspearSay4:LeftButton")
    eq(bound["SHIFT-N3"], nil)
    eq(bound.F3, nil)
    Basin()
    eq(bound.G, nil)
    eq(bound.F2, nil)
    eq(bound.F3, "BGWinRateArathiNode3:LeftButton")
end)

test("the key of a flag cell tells that their carrier goes there, and with Shift that ours does", function()
    opt.darkspearKey7, opt.darkspearKey10 = "G", "B"
    Islands()
    Key("G")
    eq(sent[1][1], "EFC going Tower")
    Key("SHIFT-G")
    eq(sent[2][1], "Our FC going Tower - escort")
    Key("B")
    eq(sent[3][1], "Flag is up - get it")
end)

test("a key given to a flag cell is taken from the button of the islands that had it, and from no other pad", function()
    opt.darkspearKey2, opt.arathiKey2 = "F2", "F2"
    ns.Darkspear.SetKey(7, "F2")
    eq(opt.darkspearKey2, "")
    eq(opt.darkspearKey7, "F2")
    eq(opt.arathiKey2, "F2")
end)

test("the keys of the islands are written on its buttons: the name beside the key, or alone", function()
    opt.darkspearKey7, opt.darkspearKey14 = "G", "NUMPAD3"
    local pad = Islands()
    eq(pad.flags[2].key.text, "G")
    eq(pad.flags[2].label.text, "FC")
    eq(pad.flags[2].alone.text, "")
    eq(pad.flags[1].key.text, "")
    eq(pad.flags[1].alone.text, "FC")
    eq(pad.flags[5].alone.text, "Flag up")
    eq(pad.says[4].key.text, "N3")
end)

test("the foot of the islands' pad tells to choose a node, and of the flag cells once one is chosen", function()
    local pad = Islands()
    eq(pad.strip.text, "Click a node first. Right-click one: enemies come there.")
    Press(pad.tabs[2])
    eq(pad.strip.text, "Speaks of Tower. FC: click, theirs goes there. Right-click: ours.")
    opt.darkspearKey7 = "G"
    ns.Darkspear.Update()
    eq(pad.strip.text, "Speaks of Tower. FC key: theirs goes there. With Shift: ours.")
    -- That of the basin has no flag to tell of
    local basin = Basin()
    Press(basin.tabs[3])
    eq(basin.strip.text, "Speaks of BS. Right-click a node: enemies come there.")
end)

test("the pad of the islands can be tried outside a battleground: nothing is sent, and one pad is tried at a time", function()
    Away()
    ns.Arathi.Test(true)
    ns.Darkspear.Test(true)
    eq(ns.Arathi.Testing(), false)
    eq(Named("BGWinRateArathi").shown, false)
    local pad = Named("BGWinRateDarkspear")
    eq(pad.shown, true)
    Press(pad.flags[2])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: EFC going Tower")
    ns.TestCallouts(true)
    eq(ns.Darkspear.Testing(), false)
    eq(pad.shown, false)
    ns.Darkspear.Test(true)
    eq(ns.TestingCallouts(), false)
    ns.Arathi.Test(true)
    eq(ns.Darkspear.Testing(), false)
end)

test("the sample of the islands in the settings sends nothing: its flag cells show the words", function()
    local sample = ns.Darkspear.Pad(UIParent)
    eq(rawget(sample, "protected"), nil)
    Click(sample.flags[2])
    eq(sample.strip.text, "Not sent here: EFC going Tower")
    Click(sample.flags[2], "RightButton")
    eq(sample.strip.text, "Not sent here: Our FC going Tower - escort")
    Click(sample.flags[5])
    eq(sample.strip.text, "Not sent here: Flag is up - get it")
    eq(ns.Darkspear.Node(), nil)
    eq(#sent, 0)
end)

test("/bgwr say tells of the islands too: what the game sends for a flag cell, by either button", function()
    local pad = Islands()
    Press(pad.tabs[3])
    local lines = {}
    local say = ns.Say
    function ns.Say(text, ...) lines[#lines + 1] = text:format(...) end
    local ok, err = pcall(function()
        for _, kind in ipairs(ns.NodePads) do kind.Status() end
    end)
    ns.Say = say
    if not ok then error(err, 0) end
    local all = table.concat(lines, "\n")
    eq(all:find("in Arathi Basin false", 1, true) ~= nil, true)
    eq(all:find("in Darkspear Islands true", 1, true) ~= nil, true)
    eq(all:find("node chosen Camp", 1, true) ~= nil, true)
    eq(all:find("FC Tower sends: /i EFC going Tower", 1, true) ~= nil, true)
    eq(all:find("a right click on it: /i Our FC going Tower - escort", 1, true) ~= nil, true)
end)

test("the settings page shows the pad of the islands whole: its stage is as high as the pad needs", function()
    local page = Built()
    Click(page.chips[3])
    eq(page.views[1].shown, false)
    eq(page.views[2].shown, false)
    eq(page.views[3].shown, true)
    for i = 1, 3 do
        local view = page.views[i]
        eq(view.stage.height >= view.sample.height + 10, true)
    end
    -- Those of the gulch and of the basin are as they were
    eq(page.views[1].stage.height, 124)
    eq(page.views[2].stage.height, 124)
end)

test("the button of the settings page tries the pad of the islands when they are shown", function()
    Away()
    local page = Built()
    Click(page.chips[3])
    Click(page.try)
    eq(ns.Darkspear.Testing(), true)
    eq(Named("BGWinRateDarkspear").shown, true)
    Click(page.chips[2])
    Click(page.try)
    eq(ns.Arathi.Testing(), true)
    eq(ns.Darkspear.Testing(), false)
end)

test("a key of the islands is set on the settings page, and its boxes stand in four columns", function()
    local theme, boxes = ns.Theme, {}
    local KeyBox = theme.KeyBox
    theme.KeyBox = function(parent, width, get, set)
        boxes[#boxes + 1] = { get = get, set = set, width = width }
        return KeyBox(parent, width, get, set)
    end
    local ok, why = pcall(Built)
    theme.KeyBox = KeyBox
    if not ok then error(why, 0) end
    -- The first of the islands: their first node. The second: the flag cell under it
    boxes[27].set("F7")
    eq(opt.darkspearKey1, "F7")
    boxes[28].set("G")
    eq(opt.darkspearKey6, "G")
    -- Four boxes and their names in the width of the page
    eq(boxes[27].width, 80)
    eq(boxes[12].width, 130)
end)

print(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
