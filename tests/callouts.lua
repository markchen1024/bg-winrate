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
    -- A text once given one font keeps it: a font object has no effect on it any more
    function methods.SetFont(self, _, size) self.fontSize, self.pinned = size, true return true end
    function methods.SetTexture(self, file) self.texture = file return true end
    function methods.SetColorTexture(self, r, g, b, a) self.color = { r, g, b, a } end
    function methods.GetCenter(self) return rawget(self, "x") or 100, 100 end
    function methods.GetTop(self) return rawget(self, "top") or 100 end
    function methods.GetBottom(self) return rawget(self, "bottom") or 100 end
    function methods.EnableKeyboard(self, on) self.keyboard = on and true or false end
    function methods.SetSize(self, width, height) Touch(self, "SetSize") self.width, self.height = width, height end
    function methods.SetWidth(self, width) Touch(self, "SetWidth") self.width = width end
    -- As wide as it was made, else as wide as any
    function methods.GetWidth(self) return rawget(self, "width") or 100 end
    function methods.SetPoint(self, ...) Touch(self, "SetPoint") self.point = { ... } end
    function methods.ClearAllPoints(self) Touch(self, "ClearAllPoints") self.point = nil end
    function methods.SetScale(self, scale) Touch(self, "SetScale") self.scale = scale end
    -- A frame counts in its own measure: the screen's, times its size
    function methods.GetEffectiveScale(self) return 100 * (rawget(self, "scale") or 1) end
    function methods.StartMoving(self) Touch(self, "StartMoving") self.moving = true end
    function methods.StopMovingOrSizing(self) Touch(self, "StopMovingOrSizing") self.moving = false end
    function methods.SetUserPlaced(self, on) self.userPlaced = on end
    function methods.RegisterForDrag(self, button) self.drag = button end
    function methods.EnableMouse(self, on) self.mouse = on end
    function methods.SetNormalTexture(self, file) self.normal = file end
    function methods.SetFontObject(self, font)
        if not rawget(self, "pinned") then self.family = font end
    end
    function methods.SetHeight(self, height) Touch(self, "SetHeight") self.height = height end
    function methods.GetScale(self) return rawget(self, "scale") or 1 end
    function methods.SetMinMaxValues(self, low, high) self.low, self.high = low, high end
    function methods.SetValueStep(self, step) self.step = step end
    function methods.SetValue(self, value) self.value = value end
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
    function methods.GetHeight(self) return rawget(self, "height") or 100 end
    for _, name in ipairs({ "GetStringWidth", "GetLeft", "GetFrameLevel" }) do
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
-- Where the mouse is, in the dots of the display: a hundred to one of the screen's measure,
-- as UIParent's own scale says here
local mouse = { 0, 0 }
function GetCursorPosition() return mouse[1] * 100, mouse[2] * 100 end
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
local CODES = { "deDE", "frFR", "esES", "ptBR", "itIT", "ruRU", "zhCN", "zhTW", "koKR" }       -- as in the .toc
for _, code in ipairs(CODES) do Load("Locales/" .. code .. ".lua") end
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
    for slot = 1, 18 do opt["darkspearKey" .. slot] = "" end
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
-- Whose base a place is of: both have a tunnel, a ramp, a graveyard, a roof, a flag room.
-- Both stand on the pad, and a click on a place tells of the base it is of. The keys of
-- the places speak of one base at a time: of the one marked.
--------------------------------------------------------------------------------------

test("asked for with no base, a place is of the one the keys speak of: ours until they are switched to theirs", function()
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

test("both bases are on the pad: a click on a place tells of the base it is of, and nothing is switched for it", function()
    local pad = Screen()
    Press(pad.Block("theirs")[4])
    Press(pad.Block("ours")[4])
    Press(pad.Block("theirs")[4], "RightButton")
    eq(sent[1][1], "EFC: their roof")
    eq(sent[2][1], "EFC: our roof")
    eq(sent[3][1], "Our FC going their roof - escort")
    eq(ns.CalloutSide(), "ours")
end)

test("a click on the name of a base makes the keys speak of it, and a second click on it changes nothing", function()
    opt.calloutKey2 = "F2"
    local pad = Screen()
    Press(pad.Caption("theirs"))
    eq(ns.CalloutSide(), "theirs")
    Press(pad.Caption("theirs"))
    eq(ns.CalloutSide(), "theirs")
    Key("F2")
    eq(sent[1][1], "EFC: their ramp")
    Press(pad.Caption("ours"))
    Key("F2")
    eq(sent[2][1], "EFC: our ramp")
    eq(#sent, 2)
end)

test("the keys are written on the places of the base they speak of, and on none of the other", function()
    opt.calloutKey2, opt.calloutKey6 = "F2", "F6"
    local pad = Screen()
    eq(pad.Block("ours")[2].key.text, "F2")
    eq(pad.Block("ours")[2].label.text, "Ramp")
    eq(pad.Block("theirs")[2].key.text, "")
    eq(pad.Block("theirs")[2].alone.text, "Ramp")
    eq(pad.slots[6].key.text, "F6")
    Press(pad.switch)
    eq(pad.Block("ours")[2].key.text, "")
    eq(pad.Block("ours")[2].alone.text, "Ramp")
    eq(pad.Block("theirs")[2].key.text, "F2")
    eq(pad.slots[6].key.text, "F6")
end)

test("a base is marked while a key could speak of it: with no key of a place of a base, and none of the switch, neither is", function()
    local pad = Screen()
    eq(pad.Caption("ours").mark.shown, false)
    eq(pad.Caption("theirs").mark.shown, false)
    -- A phrase and the middle are of no base
    ns.SetCalloutKey(8, "F8")
    ns.SetCalloutKey(6, "F6")
    eq(pad.Caption("ours").mark.shown, false)
    ns.SetCalloutKey(2, "F2")
    eq(pad.Caption("ours").mark.shown, true)
    eq(pad.Caption("theirs").mark.shown, false)
    ns.SetCalloutKey(2, "")
    eq(pad.Caption("ours").mark.shown, false)
    ns.SetCalloutKey(11, "F9")
    eq(pad.Caption("ours").mark.shown, true)
end)

test("a click on the name of a base sends nothing", function()
    local pad = Screen()
    Press(pad.Caption("theirs"))
    Press(pad.Caption("ours"))
    eq(#sent, 0)
end)

test("every pad marks the base the keys speak of, chosen on any of them", function()
    opt.calloutKey2 = "F2"
    local pad, sample = Screen(), ns.CalloutPad(UIParent)
    Press(pad.Caption("theirs"))
    eq(sample.Caption("theirs").mark.shown, true)
    eq(sample.Caption("ours").mark.shown, false)
    eq(sample.Block("theirs")[2].key.text, "F2")
    Click(sample.Caption("ours"))
    eq(pad.Caption("ours").mark.shown, true)
    eq(pad.Caption("theirs").mark.shown, false)
    eq(pad.Block("ours")[2].key.text, "F2")
end)

test("the base chosen on the sample of the settings is the one the keys speak of", function()
    opt.calloutKey4 = "F4"
    local sample = ns.CalloutPad(UIParent)
    ns.UpdateCallouts()
    Click(sample.Caption("theirs"))
    Key("F4")
    eq(sent[1][1], "EFC: their roof")
end)

test("a base has the banner of its faction and tells whose it is: for a player of the Horde the Alliance's, at the top, is theirs", function()
    local pad = Screen()
    eq(pad.captions.north.icon.texture, "Interface\\Icons\\INV_BannerPVP_02")
    eq(pad.captions.north.label.text, "Theirs")
    eq(pad.captions.south.icon.texture, "Interface\\Icons\\INV_BannerPVP_01")
    eq(pad.captions.south.label.text, "Ours")
    eq(pad.Caption("ours"), pad.captions.south)
    eq(pad.Caption("theirs"), pad.captions.north)
    eq(pad.Block("ours"), pad.south)
    eq(pad.Block("theirs"), pad.north)
end)

test("for a player of the Alliance the upper base is ours, and its places say so", function()
    world.faction = "Alliance"
    local pad = Screen()
    eq(pad.captions.north.label.text, "Ours")
    eq(pad.captions.south.label.text, "Theirs")
    eq(pad.Block("ours"), pad.north)
    eq(pad.Caption("theirs"), pad.captions.south)
    Press(pad.north[2])
    Press(pad.south[2])
    Press(pad.south[2], "RightButton")
    eq(sent[1][1], "EFC: our ramp")
    eq(sent[2][1], "EFC: their ramp")
    eq(sent[3][1], "Our FC going their ramp - escort")
end)

test("the key of the switch marks the other base, as a click on its name does", function()
    opt.calloutKey11 = "F9"
    local pad = Screen()
    eq(pad.Caption("ours").mark.shown, true)
    Key("F9")
    eq(pad.Caption("theirs").mark.shown, true)
    eq(pad.Caption("ours").mark.shown, false)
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

test("the key of the switch clicks the switch of the pad, and is written by the name of the base marked", function()
    opt.calloutKey11 = "F9"
    local pad = Screen()
    eq(bound["F9"], "BGWinRateCalloutSwitch:LeftButton")
    eq(pad.Caption("ours").key.text, "F9")
    eq(pad.Caption("theirs").key.text, "")
    Key("F9")
    eq(pad.Caption("ours").key.text, "")
    eq(pad.Caption("theirs").key.text, "F9")
end)

test("the switch and the buttons the keys of the places click are not seen: they lie nowhere on the pad", function()
    local pad = Screen()
    eq(pad.switch.name, "BGWinRateCalloutSwitch")
    eq(rawget(pad.switch, "point"), nil)
    for slot = 1, 5 do
        eq(pad.relays[slot].name, "BGWinRateCallout" .. slot)
        eq(rawget(pad.relays[slot], "point"), nil)
    end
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
    Press(pad.Block("ours")[2])
    Press(pad.Block("ours")[2], "RightButton")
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
    Press(pad.Block("ours")[2], "MiddleButton")
    eq(#sent, 0)
    eq(pad.strip.text, hint)
end)

test("the addon sends nothing by itself, though the game holds its chat back all match long", function()
    opt.calloutKey2 = "F2"
    local pad = Screen()
    Press(pad.Block("ours")[2])
    Press(pad.slots[10])
    Key("F2")
    eq(#sent, 3)
    eq(direct, 0)
end)

test("the same words can be said again at once: the game sees to how often", function()
    local pad = Screen()
    Press(pad.Block("ours")[2])
    Press(pad.Block("ours")[2])
    eq(#sent, 2)
end)

test("while there is no fight the words name who carries", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    Press(Screen().Block("ours")[2])
    eq(sent[1][1], "EFC Tunnelrat (Druid): our ramp")
end)

test("who carries is looked at again every second", function()
    local pad = Screen()
    match.theirs = "ada stone"
    Tick()
    Press(pad.Block("ours")[2])
    eq(sent[1][1], "EFC Ada Stone: our ramp")
end)

test("as a fight begins the words lose their names: who carries may be another before it ends", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    match.ours = "mark"
    local pad = Screen()
    Fight()
    Press(pad.Block("ours")[2])
    Press(pad.Block("ours")[2], "RightButton")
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
    Press(pad.Block("ours")[2])
    eq(sent[1][1], "EFC Ada Stone: our ramp")
end)

test("in a fight a click on a place of either base sends all the same, and nothing is forbidden", function()
    local pad = Screen()
    Fight()
    Press(pad.Block("theirs")[4])
    Press(pad.Block("ours")[4], "RightButton")
    eq(sent[1][1], "EFC: their roof")
    eq(sent[2][1], "Our FC going our roof - escort")
    eq(#blocked, 0)
end)

test("in a fight the keys still go to the other base, by the key of the switch or a click on a name", function()
    opt.calloutKey4, opt.calloutKey11 = "F4", "F9"
    local pad = Screen()
    Fight()
    Key("F9")
    Key("F4")
    Key("SHIFT-F4")
    eq(sent[1][1], "EFC: their roof")
    eq(sent[2][1], "Our FC going their roof - escort")
    eq(pad.Caption("theirs").mark.shown, true)
    eq(pad.Caption("theirs").key.text, "F9")
    eq(pad.Block("theirs")[4].key.text, "F4")
    eq(pad.Block("ours")[4].key.text, "")
    eq(ns.CalloutSide(), "theirs")
    Press(pad.Caption("ours"))
    Key("F4")
    eq(sent[3][1], "EFC: our roof")
    eq(#blocked, 0)
end)

test("the base chosen in a fight stays chosen after it", function()
    opt.calloutKey4 = "F4"
    local pad = Screen()
    Fight()
    Press(pad.switch)
    Peace()
    Key("F4")
    eq(sent[1][1], "EFC: their roof")
end)

test("in a fight the name of a base on the settings' sample changes nothing: the game would not let the buttons follow", function()
    Screen()
    local sample = ns.CalloutPad(UIParent)
    Fight()
    Click(sample.Caption("theirs"))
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
    Press(pad.Block("ours")[2])
    eq(#sent, 0)
end)

test("outside a battleground nothing is sent, in a group or not", function()
    local pad = Screen()
    world.instance, world.map = nil, 0
    ns.UpdateCallouts()
    Press(pad.Block("ours")[2])
    eq(#sent, 0)
end)

test("with the callouts switched off nothing is sent", function()
    local pad = Screen()
    opt.callouts = false
    ns.UpdateCallouts()
    Press(pad.Block("ours")[2])
    eq(#sent, 0)
end)

test("with the addon switched off nothing is sent", function()
    local pad = Screen()
    world.enabled = false
    ns.UpdateCallouts()
    Press(pad.Block("ours")[2])
    eq(#sent, 0)
end)

test("outside the group of the battleground nothing is sent, and the pad shows the words", function()
    world.group = false
    local pad = Screen()
    Press(pad.Block("ours")[2])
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
    Press(pad.Block("ours")[2])
    eq(pad.strip.text, "EFC: our ramp")
    Pass(4)
    eq(pad.strip.text, hint)
end)

test("the pad shows what the game sent, not what the addon would say now", function()
    match.theirs = "ada stone"
    local pad = Screen()
    Fight()
    Press(pad.Block("ours")[2])
    eq(pad.strip.text, "EFC: our ramp")
end)

test("the sample of the settings sends nothing, in a match either: it shows the words, of the base a place is of", function()
    local sample = ns.CalloutPad(UIParent)
    Click(sample.Block("ours")[2])
    Click(sample.Block("ours")[2], "RightButton")
    eq(#sent, 0)
    eq(sample.strip.text, "Not sent here: Our FC going our ramp - escort")
    Click(sample.Block("theirs")[2])
    eq(sample.strip.text, "Not sent here: EFC: their ramp")
    eq(#sent, 0)
end)

test("the sample of the settings shows why a button says nothing", function()
    local sample = ns.CalloutPad(UIParent)
    Click(sample.slots[7])
    eq(sample.strip.text, "No enemy healer is known yet")
end)

test("the sample of the settings is of the addon's own making: the settings open and close in a fight", function()
    local sample = ns.CalloutPad(UIParent)
    eq(rawget(sample, "protected"), nil)
    eq(rawget(sample.Block("ours")[2], "protected"), nil)
    eq(rawget(sample.Block("theirs")[2], "protected"), nil)
    eq(rawget(sample.slots[6], "protected"), nil)
    eq(rawget(sample.Caption("ours"), "protected"), nil)
    -- It has no keys to click anything: no switch, and none of the buttons of the keys
    eq(rawget(sample, "switch"), nil)
    eq(rawget(sample, "relays"), nil)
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
    Press(pad.Block("ours")[2])
    pad.Sync()
    eq(pad.strip.text, "EFC: our ramp")
end)

test("the pad shows the key of each button, in short", function()
    opt.calloutKey1, opt.calloutKey2, opt.calloutKey3 = "ALT-1", "CTRL-SHIFT-F", "BUTTON4"
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    local places = pad.Block("ours")
    eq(places[1].key.text, "A-1")
    eq(places[2].key.text, "C-S-F")
    eq(places[3].key.text, "M4")
    eq(places[4].key.text, "")
end)

-- The colour a texture was painted, as it is written: the red of the Horde, the blue of the Alliance
local RED, BLUE = "e2574b", "5590ee"
local function Hue(texture)
    local c = type(texture) == "table" and texture.color
    if not c then return "none" end
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- The colour a button wears along its foot now, or "none"
local function Worn(button)
    return button.band.shown and Hue(button.band) or "none"
end

-- Where a button lies on its pad: left, top, right, bottom, from the pad's top left corner
local function Lies(button)
    local point = button.point
    eq(point[1], "TOPLEFT")
    return point[2], -point[3], point[2] + button.width, -point[3] + button.height
end

-- The places as the pad numbers them
local TUNNEL, RAMP, GY, ROOF, FR, MIDDLE = 1, 2, 3, 4, 5, 6

test("both bases stand on the pad as on the map: the Alliance's at the top, the middle under it, the Horde's under that", function()
    local pad = ns.CalloutPad(UIParent)
    eq(pad.width, 380)
    eq(pad.height, 192)
    local _, top, _, bottom = Lies(pad.slots[MIDDLE])
    for slot = 1, 5 do
        eq(select(4, Lies(pad.north[slot])) <= top, true)
        eq(select(2, Lies(pad.south[slot])) >= bottom, true)
    end
    eq(select(4, Lies(pad.captions.north)) <= top, true)
    eq(select(2, Lies(pad.captions.south)) >= bottom, true)
end)

test("a base is laid out as it lies: from the west the Alliance's graveyard, tunnel and ramp, and the Horde's the other way round", function()
    local pad = ns.CalloutPad(UIParent)
    local function Left(button) return (Lies(button)) end
    local function Top(button) return (select(2, Lies(button))) end
    local north, south = pad.north, pad.south
    -- The Alliance: before the base its graveyard, its tunnel and its ramp
    eq(Left(north[GY]) < Left(north[TUNNEL]) and Left(north[TUNNEL]) < Left(north[RAMP]), true)
    eq(Top(north[GY]) == Top(north[TUNNEL]) and Top(north[TUNNEL]) == Top(north[RAMP]), true)
    -- Behind the tunnel, to the north, the flag room; and the roof on the side of the ramp
    eq(Left(north[FR]), Left(north[TUNNEL]))
    eq(Top(north[FR]) < Top(north[TUNNEL]), true)
    eq(Left(north[ROOF]), Left(north[RAMP]))
    eq(Top(north[ROOF]), Top(north[FR]))
    -- The Horde: the same turned round
    eq(Left(south[RAMP]) < Left(south[TUNNEL]) and Left(south[TUNNEL]) < Left(south[GY]), true)
    eq(Top(south[RAMP]) == Top(south[TUNNEL]) and Top(south[TUNNEL]) == Top(south[GY]), true)
    eq(Left(south[FR]), Left(south[TUNNEL]))
    eq(Top(south[FR]) > Top(south[TUNNEL]), true)
    eq(Left(south[ROOF]), Left(south[RAMP]))
    eq(Top(south[ROOF]), Top(south[FR]))
    -- The middle between the two tunnels
    eq(Left(pad.slots[MIDDLE]), Left(north[TUNNEL]))
    -- And the name of a base in the corner its places leave
    eq(Left(pad.captions.north), Left(north[GY]))
    eq(Top(pad.captions.north), Top(north[FR]))
    eq(Left(pad.captions.south), Left(south[GY]))
    eq(Top(pad.captions.south), Top(south[FR]))
end)

test("every button of the pad lies inside it and none on another, and the phrases stand in one row under the bases", function()
    local pad = ns.CalloutPad(UIParent)
    local all = {}
    for _, block in ipairs({ "north", "south" }) do
        for slot = 1, 5 do all[#all + 1] = pad[block][slot] end
        all[#all + 1] = pad.captions[block]
    end
    for slot = MIDDLE, SLOTS - 1 do all[#all + 1] = pad.slots[slot] end
    eq(#all, 17)
    for i, button in ipairs(all) do
        local left, top, right, bottom = Lies(button)
        eq(left >= 1 and top >= 1 and right <= pad.width - 1 and bottom <= pad.height - 1, true)
        for k = 1, i - 1 do
            local l, t, r, b = Lies(all[k])
            eq(right <= l or left >= r or bottom <= t or top >= b, true)
        end
    end
    local top = select(2, Lies(pad.slots[7]))
    for slot = 8, 10 do eq(select(2, Lies(pad.slots[slot])), top) end
    for slot = 1, 5 do eq(select(4, Lies(pad.south[slot])) <= top, true) end
end)

test("a place is large enough to hit in a fight", function()
    local pad = ns.CalloutPad(UIParent)
    for slot = 1, 5 do
        eq(pad.north[slot].width >= 100 and pad.north[slot].height >= 26, true)
        eq(pad.south[slot].width >= 100 and pad.south[slot].height >= 26, true)
    end
    eq(pad.slots[MIDDLE].width >= 100 and pad.slots[MIDDLE].height >= 26, true)
end)

test("a place wears the colour of the faction whose base it is of along its foot, whichever the keys speak of; the middle wears none", function()
    local pad = Screen()
    for slot = 1, 5 do
        eq(Worn(pad.north[slot]), BLUE)
        eq(Worn(pad.south[slot]), RED)
    end
    eq(Worn(pad.slots[MIDDLE]), "none")
    Press(pad.switch)
    eq(Worn(pad.north[1]), BLUE)
    eq(Worn(pad.south[1]), RED)
    eq(Worn(pad.slots[MIDDLE]), "none")
end)

test("a place just pressed wears the colour of the team spoken of, and after a moment that of its base again", function()
    local pad = Screen()
    local ours, theirs = pad.Block("ours"), pad.Block("theirs")
    -- Their carrier, said by a player of the Horde: the Alliance. Of a place in our base
    Press(ours[2])
    eq(Worn(ours[2]), BLUE)
    eq(ours[2].lit.shown, true)
    Pass(1)
    eq(Worn(ours[2]), RED)
    eq(ours[2].lit.shown, false)
    -- And ours, of a place in their base
    Press(theirs[2], "RightButton")
    eq(Worn(theirs[2]), RED)
    Pass(1)
    eq(Worn(theirs[2]), BLUE)
end)

test("a key lights the place it speaks of: that of the base marked, and not the one of the other base", function()
    opt.calloutKey2 = "F2"
    local pad = Screen()
    local ours, theirs = pad.Block("ours"), pad.Block("theirs")
    Key("F2")
    eq(ours[2].lit.shown, true)
    eq(theirs[2].lit.shown, false)
    eq(pad.strip.text, "EFC: our ramp")
    Pass(1)
    Press(pad.switch)
    Key("SHIFT-F2")
    eq(ours[2].lit.shown, false)
    eq(theirs[2].lit.shown, true)
    -- Ours goes there: the colour of the Horde, on a place of the Alliance's base
    eq(Worn(theirs[2]), RED)
    eq(pad.strip.text, "Our FC going their ramp - escort")
end)

test("the middle is of neither base: a click tells that their carrier is there, a right click that ours goes there", function()
    local pad = Screen()
    Press(pad.slots[MIDDLE])
    Press(pad.slots[MIDDLE], "RightButton")
    eq(sent[1][1], "EFC: mid")
    eq(sent[2][1], "Our FC going mid - escort")
end)

test("the middle just pressed is lit as any place, and wears no colour after", function()
    local pad = Screen()
    Press(pad.slots[MIDDLE])
    eq(Worn(pad.slots[MIDDLE]), BLUE)
    Pass(1)
    eq(Worn(pad.slots[MIDDLE]), "none")
end)

test("the name of a button stands beside its key; with no key it stands alone, in all the room", function()
    opt.calloutKey2, opt.calloutKey8 = "F2", "F8"
    local pad = ns.CalloutPad(UIParent)
    pad.Sync()
    local places = pad.Block("ours")
    eq(places[2].label.text, "Ramp")
    eq(places[2].alone.text, "")
    eq(places[3].label.text, "")
    eq(places[3].alone.text, "GY")
    eq(pad.slots[8].label.text, "FC help")
    eq(pad.slots[8].alone.text, "")
    eq(pad.slots[9].label.text, "")
    eq(pad.slots[9].alone.text, "Kill EFC")
end)

test("a key set in a fight is shown at once, by the texts alone: nothing of the game's buttons is touched", function()
    local pad = Screen()
    Fight()
    ns.SetCalloutKey(2, "F2")
    local place = pad.Block("ours")[2]
    eq(place.key.text, "F2")
    eq(place.label.text, "Ramp")
    eq(place.alone.text, "")
    eq(pad.Caption("ours").mark.shown, true)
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

test("pointing at a place shows both things its button says, of the base it is of", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    local pad = ns.CalloutPad(UIParent)
    local lines = Pointed(pad.Block("ours")[2])
    eq(lines[1], "Click, or the key")
    eq(lines[2], "EFC Tunnelrat (Druid): our ramp")
    eq(lines[3], "Right-click, or Shift and the key")
    eq(lines[4], "Our FC going our ramp - escort")
    lines = Pointed(pad.Block("theirs")[2])
    eq(lines[2], "EFC Tunnelrat (Druid): their ramp")
    eq(lines[4], "Our FC going their ramp - escort")
end)

test("pointing at a place of the pad in a fight shows the words as the game will send them", function()
    match.theirs, match.board.tunnelrat = "tunnelrat", { name = "Tunnelrat", class = "DRUID", side = 1 }
    local pad = Screen()
    Fight()
    local lines = Pointed(pad.Block("ours")[2])
    eq(lines[2], "EFC: our ramp")
    eq(lines[4], "Our FC going our ramp - escort")
end)

test("pointing at a phrase shows what it would say, or why it says nothing", function()
    local pad = ns.CalloutPad(UIParent)
    eq(Pointed(pad.slots[7])[1], "No enemy healer is known yet")
    eq(Pointed(pad.slots[10])[1], "Need defense in our flag room")
end)

test("pointing at the name of a base tells what a click on it does, and the key of the switch or where one is set", function()
    local pad = ns.CalloutPad(UIParent)
    local lines = Pointed(pad.Caption("theirs"))
    eq(lines[1], "The keys speak of one base at a time, the one marked. Click to mark this one.")
    eq(lines[#lines], "No key yet. /bgwr options, Callouts")
    opt.calloutKey11 = "F9"
    lines = Pointed(pad.Caption("ours"))
    eq(lines[#lines], "Key: F9")
end)

test("pointing at a button tells its key, or where one is set", function()
    opt.calloutKey2 = "ALT-2"
    local pad = ns.CalloutPad(UIParent)
    local with, without = Pointed(pad.Block("ours")[2]), Pointed(pad.Block("ours")[3])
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
    eq(Named("BGWinRateCallouts").Block("ours")[2].key.text, "A-2")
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

test("what /bgwr say tells a place sends is what its key sends: of the base the keys speak of", function()
    local pad = Screen()
    Press(pad.Caption("theirs"))
    local lines = {}
    local say = ns.Say
    function ns.Say(text, ...) lines[#lines + 1] = text:format(...) end
    local ok, err = pcall(ns.CalloutStatus)
    ns.Say = say
    if not ok then error(err, 0) end
    eq(table.concat(lines, "\n"):find("Ramp sends: /i EFC: their ramp", 1, true) ~= nil, true)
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

test("a key box writes a key too wide for it in short, as the pad does, and one that fits whole", function()
    world.measure = function(text) return #(text.text or "") * 7 end
    local value = "NUMPAD0"
    local narrow = ns.Theme.KeyBox(UIParent, 68, function() return value end, function(key) value = key end)
    local wide = ns.Theme.KeyBox(UIParent, 170, function() return value end, function(key) value = key end)
    narrow.Sync()
    eq(narrow.value.text, "NUMPAD0")
    value = "CTRL-SHIFT-NUMPAD0"
    narrow.Sync()
    wide.Sync()
    eq(narrow.value.text, "C-S-N0")
    eq(wide.value.text, "CTRL-SHIFT-NUMPAD0")
    -- What it says while it listens is not a key
    Click(narrow)
    eq(narrow.value.text, "Press a key")
    world.measure = nil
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
    -- And then the eighteen of the islands: a base, "Inc", "5+", the first of the flag, and
    -- so across; the column of the flag ends with its third
    eq(words[27], "Cove")
    eq(words[28], "Inc")
    eq(words[29], "5+")
    eq(words[30], "EFC")
    eq(words[31], "Tower")
    eq(words[34], "Our FC")
    eq(words[38], "Flag up")
    eq(words[41], "Taken")
    eq(#words, 11 + 15 + 18)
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
    Press(pad.Block("ours")[2])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): our ramp")
    Press(pad.Block("ours")[2], "RightButton")
    eq(pad.strip.text, "Not sent here: FC Bannerman going our ramp - escort")
    Press(pad.slots[7])
    eq(pad.strip.text, "Not sent here: Enemy healers: Holybolt (Priest), Tidecaller (Shaman)")
    eq(#sent, 0)
end)

test("tried outside, a place of their base shows its words, and the keys go to the other base as in a match", function()
    Outside()
    opt.calloutKey4 = "F4"
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    Press(pad.Block("theirs")[4])
    eq(pad.strip.text, "Not sent here: EFC Tunnelrat (Druid): their roof")
    Press(pad.Caption("theirs"))
    Key("SHIFT-F4")
    eq(pad.strip.text, "Not sent here: FC Bannerman going their roof - escort")
    eq(#sent, 0)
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
    Press(pad.Block("ours")[2])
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

test("the texts are looked at when the settings open, and every second while they are open", function()
    local bare = WithoutCallouts()
    local looked = {}
    function bare.Theme.CheckTexts(where) looked[#looked + 1] = where end
    tinsert, UISpecialFrames = table.insert, {}
    -- One page with nothing on it: the pages need the whole addon
    bare.Pages = { { group = "A", name = "Page", icon = "Icon", title = "Page", about = "", Build = function() end } }
    bare.InitOptions({ minimap = false })
    local first = #frames + 1
    bare.ToggleOptions()
    eq(#looked, 0)
    Pass(0.2)
    eq(table.concat(looked, " "), "open")
    local window
    for i = first, #frames do
        if frames[i].name == "BGWinRateOptionsWindow" then window = frames[i] end
    end
    window.scripts.OnUpdate(window, 0.6)
    eq(#looked, 1)
    window.scripts.OnUpdate(window, 0.6)
    eq(table.concat(looked, " "), "open window")
    window.scripts.OnUpdate(window, 1.1)
    eq(table.concat(looked, " "), "open window window")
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
    Press(pad.Block("ours")[2], "LeftButton", "ctrl-")
    eq(sent[1][1], "EFC: our ramp")
    Press(pad.Block("ours")[2], "RightButton", "shift-")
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

test("the chips of the battlegrounds stand one under the other, all as wide as the widest", function()
    world.measure = function(text) return #(text.text or "") * 7 end
    local page = Built()
    -- "Darkspear Islands" is the longest: 17 letters of 7, and 24 around them
    for i = 1, 3 do
        eq(page.chips[i].width, 143)
        eq(page.chips[i].height, 26)
    end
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

test("the keys of the gulch stand four across on the settings page, in three rows: under its pad there is room for no more", function()
    local theme, rows = ns.Theme, {}
    local KeyBox = theme.KeyBox
    theme.KeyBox = function(parent, width, get, set)
        rows[#rows + 1] = parent
        return KeyBox(parent, width, get, set)
    end
    local ok, why = pcall(Built)
    theme.KeyBox = KeyBox
    if not ok then error(why, 0) end
    -- The first four in one row, the fifth under the first, and the last in the third row
    eq(rows[1].point[3], rows[4].point[3])
    eq(rows[4].point[2] > rows[3].point[2], true)
    eq(rows[5].point[2], rows[1].point[2])
    eq(rows[5].point[3] < rows[1].point[3], true)
    eq(rows[11].point[3], rows[9].point[3])
    eq(rows[9].point[3] < rows[5].point[3], true)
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
    eq(#boxes, 11 + 15 + 18)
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
-- Darkspear Islands: four bases and the middle, where a flag stands. Its pad is that of
-- Arathi Basin with one row more, of the flag, which speaks of the node chosen as the
-- other buttons do
--------------------------------------------------------------------------------------

local EFC, OURS, UP = 11, 12, 13       -- of the buttons that speak, the three of the flag

-- A match of Darkspear Islands just begun: its pad on the screen
local function Islands()
    world.map = 2997
    All()
    return Named("BGWinRateDarkspear")
end

test("what is said in the islands: of a node as in Arathi Basin, and of the flag by the node chosen", function()
    eq(ns.Darkspear.Text(2, 4), "Inc Tower: 3")
    eq(ns.Darkspear.Text(1, 1), "Inc Cove")
    eq(ns.Darkspear.Text(5, 8), "Mid needs help")
    eq(ns.Darkspear.Text(4, 9), "Ruins taken")
    eq(ns.Darkspear.Text(2, EFC), "EFC going Tower")
    eq(ns.Darkspear.Text(3, OURS), "Our FC going Camp - escort")
    eq(ns.Darkspear.Text(2, UP), "Flag is up - get it")
    eq(ns.Darkspear.Text(nil, UP), "Flag is up - get it")
end)

test("no flag is carried to the middle, where it stands: a carrier spoken of with the middle is there", function()
    eq(ns.Darkspear.Text(5, EFC), "EFC: Mid")
    eq(ns.Darkspear.Text(5, OURS), "Our FC at Mid - help")
end)

test("a button of the islands has a name for the settings: a node, a number, a phrase, and three of the flag", function()
    eq(ns.Darkspear.slots, 18)
    eq(ns.Darkspear.Name(2), "Tower")
    eq(ns.Darkspear.Name(5), "Mid")
    eq(ns.Darkspear.Name(6), "Inc")
    eq(ns.Darkspear.Name(9), "3")
    eq(ns.Darkspear.Name(15), "Attack")
    eq(ns.Darkspear.Name(16), "EFC")
    eq(ns.Darkspear.Name(17), "Our FC")
    eq(ns.Darkspear.Name(18), "Flag up")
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

test("the buttons of the flag speak of the node chosen: that their carrier goes there, and that ours does", function()
    local pad = Islands()
    Press(pad.tabs[2])
    Press(pad.says[EFC])
    eq(#sent, 1)
    eq(sent[1][1], "EFC going Tower")
    eq(sent[1][2], "INSTANCE_CHAT")
    eq(pad.strip.text, "EFC going Tower")
    Press(pad.tabs[3])
    Press(pad.says[OURS])
    eq(sent[2][1], "Our FC going Camp - escort")
    eq(pad.strip.text, "Our FC going Camp - escort")
    eq(ns.Darkspear.Node(), 3)
end)

test("before a node is chosen a button of a carrier sends nothing, and the pad tells to choose one", function()
    local pad = Islands()
    Press(pad.says[EFC])
    eq(#sent, 0)
    eq(pad.strip.text, "Choose a node first")
    Press(pad.says[OURS])
    eq(#sent, 0)
end)

test("that the flag is up is told with no node chosen, and with any", function()
    local pad = Islands()
    Press(pad.says[UP])
    eq(#sent, 1)
    eq(sent[1][1], "Flag is up - get it")
    eq(pad.strip.text, "Flag is up - get it")
    eq(ns.Darkspear.Node(), nil)
    Press(pad.tabs[4])
    Press(pad.says[UP])
    eq(sent[2][1], "Flag is up - get it")
    eq(ns.Darkspear.Node(), 4)
end)

test("with the middle chosen the buttons of a carrier tell that it is there", function()
    local pad = Islands()
    Press(pad.tabs[5])
    Press(pad.says[EFC])
    eq(sent[1][1], "EFC: Mid")
    Press(pad.says[OURS])
    eq(sent[2][1], "Our FC at Mid - help")
end)

test("in a fight a node is chosen and the buttons of the flag send of it, and nothing is forbidden", function()
    local pad = Islands()
    Fight()
    Press(pad.tabs[4])
    Press(pad.says[EFC])
    Press(pad.says[OURS])
    Press(pad.says[UP])
    eq(#blocked, 0)
    eq(sent[1][1], "EFC going Ruins")
    eq(sent[2][1], "Our FC going Ruins - escort")
    eq(sent[3][1], "Flag is up - get it")
end)

test("a button of the flag sends by either button of the mouse, and with a key held", function()
    local pad = Islands()
    Press(pad.tabs[2])
    Press(pad.says[EFC], "RightButton")
    eq(sent[1][1], "EFC going Tower")
    Press(pad.says[OURS], "LeftButton", "ctrl-")
    eq(sent[2][1], "Our FC going Tower - escort")
    Press(pad.says[UP], "RightButton", "shift-")
    eq(sent[3][1], "Flag is up - get it")
end)

test("outside the group of the battleground a button of the flag sends nothing: the pad shows what would be", function()
    world.group = false
    local pad = Islands()
    Press(pad.says[UP])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: Flag is up - get it")
    Press(pad.tabs[2])
    Press(pad.says[OURS])
    eq(#sent, 0)
    eq(pad.strip.text, "Not sent here: Our FC going Tower - escort")
end)

test("a button of a carrier names the node it speaks of, and none while none is chosen", function()
    local pad = Islands()
    eq(pad.says[EFC].alone.text, "EFC")
    eq(pad.says[OURS].alone.text, "Our FC")
    eq(pad.says[UP].alone.text, "Flag up")
    Press(pad.tabs[2])
    eq(pad.says[EFC].alone.text, "EFC: Tower")
    eq(pad.says[OURS].alone.text, "Our FC: Tower")
    eq(pad.says[UP].alone.text, "Flag up")
    -- A match that begins has none again
    ns.Darkspear.SetNode(nil)
    eq(pad.says[EFC].alone.text, "EFC")
end)

test("in a fight too a button of a carrier names the node the game chose, and nothing is forbidden", function()
    local pad = Islands()
    Fight()
    Press(pad.tabs[4])
    eq(pad.says[EFC].alone.text, "EFC: Ruins")
    eq(pad.says[OURS].alone.text, "Our FC: Ruins")
    eq(#blocked, 0)
end)

test("the name of a button of a carrier is written so small that the longest it comes to has its room", function()
    world.measure = function(text) return #(text.text or "") * 7 end
    local pad = ns.Darkspear.Pad(UIParent)
    -- "Our FC: Tower" and "Our FC: Ruins" are the longest: 13 letters of 7, in a room of 107
    -- alone and of 86 beside a key
    eq(pad.flags[2].alone.fontSize, 13)
    eq(pad.flags[2].label.fontSize, 12)
    -- "EFC: Tower" has its room beside a key too, and "Flag up" never changes
    eq(pad.flags[1].label.fontSize, 13)
    eq(pad.flags[3].label.fontSize, 13)
    -- What it was measured with is not left written on it
    eq(pad.flags[2].alone.text, "Our FC")
    eq(pad.flags[2].label.text, "")
end)

test("a button of the flag just pressed is lit for a moment: in their colour for their carrier, in ours for ours and for a flag that is up", function()
    world.faction = "Horde"
    local pad = Islands()
    Press(pad.tabs[2])
    Press(pad.says[EFC])
    eq(pad.says[EFC].lit.shown, true)
    eq(Hue(pad.says[EFC].lit), BLUE)
    Press(pad.says[OURS])
    eq(Hue(pad.says[OURS].lit), RED)
    Press(pad.says[UP])
    eq(Hue(pad.says[UP].lit), RED)
    Pass(1)
    eq(pad.says[EFC].lit.shown, false)
    eq(pad.says[UP].lit.shown, false)
end)

test("the button of their carrier wears their colour along its foot and that of ours ours; that the flag is up wears none", function()
    world.faction = "Horde"
    local pad = Islands()
    eq(Worn(pad.flags[1]), BLUE)
    eq(Worn(pad.flags[2]), RED)
    eq(Worn(pad.flags[3]), "none")
    world.faction = "Alliance"
    ns.Darkspear.Update()
    eq(Worn(pad.flags[1]), RED)
    eq(Worn(pad.flags[2]), BLUE)
end)

test("the row of the flag stands under the phrases and over the foot: inside the pad, and no button on another", function()
    local pad = ns.Darkspear.Pad(UIParent)
    eq(pad.width, 380)
    eq(#pad.tabs, 5)
    eq(#pad.says, 13)
    eq(#pad.flags, 3)
    eq(#pad.slots, 18)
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
    for n = 1, 5 do eq(pad.slots[n], pad.tabs[n]) end
    eq(pad.slots[6], pad.says[1])
    -- The numbers stand right under the head, as in the basin: no row between them
    eq(boxes[6][2] - boxes[1][4] < 10, true)
    for n = 1, 3 do
        eq(pad.says[10 + n], pad.flags[n])
        eq(pad.slots[15 + n], pad.flags[n])
        -- One row, under the phrases
        eq(boxes[15 + n][2], boxes[16][2])
        eq(boxes[15 + n][2] >= boxes[15][4], true)
    end
    -- From edge to edge, as the rows over it
    eq(boxes[16][1], boxes[6][1])
    eq(boxes[18][3], boxes[11][3])
    -- The foot has its room under it
    eq(pad.height - boxes[18][4] >= 19, true)
end)

test("the pad of the basin has no row of the flag, and is as high as it was", function()
    local basin, islands = ns.Arathi.Pad(UIParent), ns.Darkspear.Pad(UIParent)
    eq(basin.height, 114)
    eq(#basin.slots, 15)
    eq(#basin.says, 10)
    eq(#basin.flags, 0)
    eq(islands.height > basin.height, true)
    eq(ns.Arathi.height, 114)
    eq(ns.Darkspear.height, islands.height)
end)

test("a button of the flag is as large as a phrase, and larger than the cells it stands for were", function()
    local pad = ns.Darkspear.Pad(UIParent)
    for n = 1, 3 do
        eq(pad.flags[n].width >= 88, true)
        eq(pad.flags[n].height, pad.says[7].height)
    end
end)

test("the keys of the islands are bound there only, and Shift with the key of a node alone", function()
    opt.darkspearKey2, opt.darkspearKey9, opt.darkspearKey16, opt.darkspearKey18 = "F2", "N3", "G", "B"
    opt.arathiKey3 = "F3"
    Islands()
    eq(bound.F2, "BGWinRateDarkspearNode2:LeftButton")
    eq(bound["SHIFT-F2"], "BGWinRateDarkspearNode2:RightButton")
    eq(bound.N3, "BGWinRateDarkspearSay4:LeftButton")
    eq(bound["SHIFT-N3"], nil)
    eq(bound.G, "BGWinRateDarkspearSay11:LeftButton")
    eq(bound["SHIFT-G"], nil)
    eq(bound.B, "BGWinRateDarkspearSay13:LeftButton")
    eq(bound["SHIFT-B"], nil)
    eq(bound.F3, nil)
    Basin()
    eq(bound.G, nil)
    eq(bound.F2, nil)
    eq(bound.F3, "BGWinRateArathiNode3:LeftButton")
end)

test("the key of a button of the flag does what a click on it does", function()
    opt.darkspearKey2, opt.darkspearKey16, opt.darkspearKey17, opt.darkspearKey18 = "F2", "G", "H", "B"
    local pad = Islands()
    Key("B")
    eq(sent[1][1], "Flag is up - get it")
    Key("G")
    eq(#sent, 1)
    eq(pad.strip.text, "Choose a node first")
    Key("F2")
    Key("G")
    eq(sent[2][1], "EFC going Tower")
    Key("H")
    eq(sent[3][1], "Our FC going Tower - escort")
end)

test("a key given to a button of the flag is taken from the button of the islands that had it, and from no other pad", function()
    opt.darkspearKey2, opt.arathiKey2 = "F2", "F2"
    ns.Darkspear.SetKey(16, "F2")
    eq(opt.darkspearKey2, "")
    eq(opt.darkspearKey16, "F2")
    eq(opt.arathiKey2, "F2")
end)

test("the keys of the islands are written on its buttons: the name beside the key, or alone", function()
    opt.darkspearKey16, opt.darkspearKey9 = "G", "NUMPAD3"
    local pad = Islands()
    eq(pad.says[EFC].key.text, "G")
    eq(pad.says[EFC].label.text, "EFC")
    eq(pad.says[EFC].alone.text, "")
    eq(pad.says[OURS].key.text, "")
    eq(pad.says[OURS].alone.text, "Our FC")
    eq(pad.says[4].key.text, "N3")
    -- The node it speaks of stands beside the key as the name did
    Press(pad.tabs[2])
    eq(pad.says[EFC].label.text, "EFC: Tower")
    eq(pad.says[EFC].alone.text, "")
    eq(pad.says[OURS].alone.text, "Our FC: Tower")
end)

test("the foot of the islands' pad is that of the basin's: to choose a node, and then which it speaks of", function()
    local pad = Islands()
    eq(pad.strip.text, "Click a node first. Right-click one: enemies come there.")
    Press(pad.tabs[2])
    eq(pad.strip.text, "Speaks of Tower. Right-click a node: enemies come there.")
    opt.darkspearKey2 = "F2"
    ns.Darkspear.Update()
    eq(pad.strip.text, "Speaks of Tower. Shift and the key of a node: enemies come there.")
end)

test("the texts of a pad on the screen are looked at every second, with the settings shut, and of no other", function()
    local real, looked = ns.Theme.CheckTexts, {}
    function ns.Theme.CheckTexts(where, only, under)
        looked[#looked + 1] = { where = where, only = only, under = under, shown = under.shown }
    end
    local ok, why = pcall(function()
        for _, each in ipairs({ { ns.Darkspear.Test, "BGWinRateDarkspear" }, { ns.TestCallouts, "BGWinRateCallouts" } }) do
            Away()
            each[1](true)
            looked = {}
            Tick()
            eq(#looked, 1)
            eq(looked[1].where, "pad")
            eq(looked[1].only, nil)
            eq(looked[1].under, Named(each[2]))
            eq(looked[1].shown, true)
            each[1](false)
            looked = {}
            Tick()
            eq(#looked, 0)
        end
    end)
    ns.Theme.CheckTexts = real
    if not ok then error(why, 0) end
end)

test("a pad's texts are laid out anew once more when it has settled, and after a loading screen, a fight or not", function()
    local real, forgot = ns.Theme.ForgetTexts, {}
    function ns.Theme.ForgetTexts(under) forgot[#forgot + 1] = under end
    local ok, why = pcall(function()
        for _, each in ipairs({ { ns.Darkspear.Test, "BGWinRateDarkspear" }, { ns.TestCallouts, "BGWinRateCallouts" } }) do
            Away()
            forgot = {}
            each[1](true)
            eq(#forgot, 0)                 -- not in the moment it is shown
            for _ = 1, 3 do Pass(1) Tick() end
            eq(#forgot, 1)                 -- once, and no more
            eq(forgot[1], Named(each[2]))
            Fire("LOADING_SCREEN_DISABLED")
            Fight()
            for _ = 1, 3 do Pass(1) Tick() end
            eq(#forgot, 1)                 -- in a fight it waits
            Peace()
            for _ = 1, 3 do Pass(1) Tick() end
            eq(#forgot, 2)
            each[1](false)
        end
    end)
    ns.Theme.ForgetTexts = real
    if not ok then error(why, 0) end
end)

test("a pad has its size before its words are written for it", function()
    Away()
    opt.calloutScale = 100
    ns.TestCallouts(true)
    local pad = Named("BGWinRateCallouts")
    local grow, at = pad.Grow, nil
    pad.Grow = function(by) at = pad.scale return grow(by) end
    opt.calloutScale = 60
    Tick()
    pad.Grow = grow
    opt.calloutScale = 100
    ns.TestCallouts(false)
    eq(at, 0.6)
end)

test("the pad of the islands can be tried outside a battleground: nothing is sent, and one pad is tried at a time", function()
    Away()
    ns.Arathi.Test(true)
    ns.Darkspear.Test(true)
    eq(ns.Arathi.Testing(), false)
    eq(Named("BGWinRateArathi").shown, false)
    local pad = Named("BGWinRateDarkspear")
    eq(pad.shown, true)
    Press(pad.tabs[2])
    Press(pad.says[EFC])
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

test("the sample of the islands in the settings sends nothing: its buttons of the flag show the words", function()
    local sample = ns.Darkspear.Pad(UIParent)
    eq(rawget(sample, "protected"), nil)
    Click(sample.says[UP])
    eq(sample.strip.text, "Not sent here: Flag is up - get it")
    Click(sample.says[EFC])
    eq(sample.strip.text, "Choose a node first")
    Click(sample.tabs[2])
    eq(sample.says[EFC].alone.text, "EFC: Tower")
    Click(sample.says[EFC])
    eq(sample.strip.text, "Not sent here: EFC going Tower")
    Click(sample.says[OURS], "RightButton")
    eq(sample.strip.text, "Not sent here: Our FC going Tower - escort")
    eq(#sent, 0)
end)

test("/bgwr say tells of the islands too: what the game sends for the button of their carrier", function()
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
    eq(all:find("3 sends: /i Inc Camp: 3", 1, true) ~= nil, true)
    eq(all:find("EFC sends: /i EFC going Camp", 1, true) ~= nil, true)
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
    -- That of the gulch is as high as its pad needs too, and that of the basin as it was
    eq(page.views[1].stage.height, 202)
    eq(page.views[2].stage.height, 124)
end)

test("the settings page of the islands ends within the window: its keys, and under them the switches", function()
    local theme, cards = ns.Theme, {}
    local Card = theme.Card
    theme.Card = function(parent, x, y, width, height)
        cards[#cards + 1] = { y = y, height = height }
        return Card(parent, x, y, width, height)
    end
    local ok, why = pcall(Built)
    theme.Card = Card
    if not ok then error(why, 0) end
    -- The lowest card of the page is that of the switches: it ends in the 474 the page has
    local foot = 0
    for _, card in ipairs(cards) do foot = math.max(foot, card.height - card.y) end
    eq(foot <= 474, true)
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

test("the keys of the islands stand in four columns on the settings page: the nodes, the numbers, the phrases, the flag", function()
    local theme, boxes = ns.Theme, {}
    local KeyBox = theme.KeyBox
    theme.KeyBox = function(parent, width, get, set)
        boxes[#boxes + 1] = { get = get, set = set, width = width, row = parent }
        return KeyBox(parent, width, get, set)
    end
    local ok, why = pcall(Built)
    theme.KeyBox = KeyBox
    if not ok then error(why, 0) end
    eq(#boxes, 11 + 15 + 18)
    -- The first row of the islands: their first node, "Inc", "5+", and their carrier
    boxes[27].set("F7")
    eq(opt.darkspearKey1, "F7")
    boxes[28].set("G")
    eq(opt.darkspearKey6, "G")
    boxes[29].set("J")
    eq(opt.darkspearKey11, "J")
    boxes[30].set("H")
    eq(opt.darkspearKey16, "H")
    -- The flag has three buttons: its column ends with the third row, at "Flag up"
    boxes[38].set("B")
    eq(opt.darkspearKey18, "B")
    boxes[41].set("N")
    eq(opt.darkspearKey14, "N")
    boxes[44].set("M")
    eq(opt.darkspearKey15, "M")
    -- The rows under it keep their columns: "Attack" stands under "Taken", in the third column
    eq(boxes[44].row.point[2], boxes[37].row.point[2])
    eq(boxes[44].row.point[3] < boxes[41].row.point[3], true)
    -- Four boxes and their names in the width of the page
    eq(boxes[27].width, 80)
    eq(boxes[12].width, 130)
    -- Those of the gulch too: under its pad, which has both bases on it, there is room for three
    -- rows. Their boxes are narrower: "Switch base" is 74 wide and "Curandeiros" 75, of a
    -- column's 180 less 16 at either edge
    eq(boxes[1].width, 68)
    eq(boxes[11].width, 68)
end)

--------------------------------------------------------------------------------------
-- How large the pad is
--------------------------------------------------------------------------------------

-- Near enough: a size is a share, and a share is no whole number
local function about(got, want)
    if type(got) ~= "number" or math.abs(got - want) > 0.001 then
        error(("got %s, wanted %s"):format(tostring(got), tostring(want)), 2)
    end
end

-- A team line on the screen: its middle 400 across, from 250 to 300 up
local function Line()
    local line = Widget()
    line.x, line.top, line.bottom = 400, 300, 250
    function ns.TeamLine() return line end
    return line
end

-- The page of the settings built, and all of it that is brought up to date
local function Synced()
    local page, widgets = Widget(), {}
    local kit = { width = 720, opt = opt, changed = 0 }
    function kit.Changed() kit.changed = kit.changed + 1 end
    function kit.Add(widget) widgets[#widgets + 1] = widget return widget end
    kit.Live = kit.Add
    CalloutsPage().Build(page, kit)
    local function Sync()
        for _, widget in ipairs(widgets) do widget.Sync() end
    end
    Sync()
    return page, kit, Sync
end

test("the pad is of its whole size until the settings say otherwise", function()
    eq(ns.CalloutScale(), 1)
    about(Screen().scale, 1)
end)

test("the pad is as large as the settings say", function()
    opt.calloutScale = 80
    about(Screen().scale, 0.8)
end)

test("a smaller pad stands where the whole one stood: under the middle of the team line, 4 under its foot", function()
    Line()
    opt.calloutScale = 80
    local point = Screen().point
    eq(point[1], "TOP")
    eq(point[2], UIParent)
    eq(point[3], "BOTTOMLEFT")
    -- The game counts the way to a frame in the frame's own measure: 400 across and 246 up
    -- of the screen's are more of a smaller frame's
    about(point[4], 500)
    about(point[5], 307.5)
end)

test("with no team line a smaller pad keeps the place of its own", function()
    opt.calloutScale = 80
    local point = Screen().point
    eq(point[3], "TOP")
    about(point[5], -232.5)
end)

test("a size changed while the pad stands is taken at once, and the pad stays where it was", function()
    Line()
    local pad = Screen()
    about(pad.scale, 1)
    opt.calloutScale = 70
    ns.UpdateCallouts()
    about(pad.scale, 0.7)
    about(pad.point[4], 400 / 0.7)
end)

test("a size changed in a fight is taken after it: the game lets a frame of its kind be sized only out of one", function()
    local pad = Screen()
    Fight()
    opt.calloutScale = 70
    ns.UpdateCallouts()
    Tick()
    about(pad.scale, 1)
    eq(#blocked, 0)
    Peace()
    about(pad.scale, 0.7)
    eq(#blocked, 0)
end)

test("the size is held between 60 and 100 of a hundred, whatever the settings hold", function()
    opt.calloutScale = 20
    eq(ns.CalloutScale(), 0.6)
    opt.calloutScale = 250
    eq(ns.CalloutScale(), 1)
    opt.calloutScale = "large"
    eq(ns.CalloutScale(), 1)
    opt.calloutScale = nil
    eq(ns.CalloutScale(), 1)
end)

test("the pads of the basin and of the islands are as large as that of the gulch", function()
    opt.calloutScale = 80
    about(Basin().scale, 0.8)
    about(Islands().scale, 0.8)
end)

test("the pad of the basin takes a size changed in a fight after it", function()
    local pad = Basin()
    about(pad.scale, 1)
    Fight()
    opt.calloutScale = 70
    All()
    about(pad.scale, 1)
    eq(#blocked, 0)
    Peace()
    about(pad.scale, 0.7)
    eq(#blocked, 0)
end)

test("the settings page has the size under the button that tries the pad: from 60 to 100, by fives", function()
    local page = Synced()
    local slider = page.size.slider
    eq(slider.low, 60)
    eq(slider.high, 100)
    eq(slider.step, 5)
    eq(slider.value, 100)
    eq(page.size.value.text, "100%")
end)

test("the size moved is written down, by fives, and the pads are told", function()
    local page, kit = Synced()
    local slider = page.size.slider
    slider.scripts.OnValueChanged(slider, 80)
    eq(opt.calloutScale, 80)
    eq(kit.changed, 1)
    slider.scripts.OnValueChanged(slider, 73.4)
    eq(opt.calloutScale, 75)
    eq(kit.changed, 2)
    -- Put where it stands, it changes nothing
    slider.scripts.OnValueChanged(slider, 75)
    eq(kit.changed, 2)
end)

test("the size shows what the settings hold", function()
    opt.calloutScale = 85
    local page = Synced()
    eq(page.size.value.text, "85%")
    eq(page.size.slider.value, 85)
end)

test("the size stands under the button that tries the pad, as wide as it, and within the lowest stage", function()
    local page = Synced()
    local try, size = page.try, page.size
    eq(size.point[1], "TOPRIGHT")
    eq(size.point[4], try.point[4])
    eq(size.width, try.width)
    -- Down the page: the button's foot, then the size
    local foot = -try.point[5] + try.height / 2
    eq(-size.point[5] >= foot + 6, true)
    -- The stage begins 20 down the page, and the lowest is 124 high
    eq(-try.point[5] - try.height / 2 >= 20 + 8, true)
    eq(-size.point[5] + size.height <= 20 + 124 - 8, true)
end)

test("the samples of the settings are as large as the pad on the screen", function()
    opt.calloutScale = 80
    local page, _, Sync = Synced()
    for i = 1, 3 do about(page.views[i].sample.scale, 0.8) end
    opt.calloutScale = 100
    Sync()
    for i = 1, 3 do about(page.views[i].sample.scale, 1) end
end)

test("the samples follow the size in a fight too: they are of the addon's own making", function()
    local page, _, Sync = Synced()
    Fight()
    opt.calloutScale = 70
    Sync()
    eq(#blocked, 0)
    for i = 1, 3 do about(page.views[i].sample.scale, 0.7) end
end)

--------------------------------------------------------------------------------------
-- Where the pad stands: under the team line, until it is dragged elsewhere
--------------------------------------------------------------------------------------

-- The pad taken by its foot, carried to where its middle is `x` across and its top `top`
-- up, both in its own measure, and let go
local function Drag(pad, x, top)
    local grip = pad.grip
    grip.scripts.OnDragStart(grip)
    pad.x, pad.top = x, top
    grip.scripts.OnDragStop(grip)
end

test("the pad on the screen has a grip over its foot, taken with the left button", function()
    local pad = Screen()
    eq(pad.grip ~= nil, true)
    eq(pad.grip.drag, "LeftButton")
    eq(pad.grip.mouse, true)
    eq(pad.grip.height, pad.footHeight)
    eq(pad.footHeight > 0, true)
end)

test("the pad stands under the team line until it is dragged: its place is written down as none", function()
    Line()
    eq(opt.calloutAt, nil)
    eq(Screen().point[4], 400)
end)

test("dragged by its foot, the pad stays where it is let go, tied to the screen", function()
    Line()
    local pad = Screen()
    Drag(pad, 640, 512)
    eq(opt.calloutAt, "640.0 512.0")
    eq(pad.moving, false)
    eq(pad.point[1], "TOP")
    eq(pad.point[2], UIParent)
    eq(pad.point[3], "BOTTOMLEFT")
    about(pad.point[4], 640)
    about(pad.point[5], 512)
    -- The place is the addon's own, not the game's memory of frames moved
    eq(pad.userPlaced, false)
end)

test("a pad with a place of its own does not follow the team line", function()
    local line = Line()
    local pad = Screen()
    Drag(pad, 640, 512)
    line.x = 900
    ns.UpdateCallouts()
    about(pad.point[4], 640)
    line.shown = false
    ns.UpdateCallouts()
    about(pad.point[5], 512)
end)

test("a smaller pad dragged: its place is written in the screen's measure, and it stays there at any size", function()
    opt.calloutScale = 80
    local pad = Screen()
    -- 500 across and 400 up of its own are 400 and 320 of the screen's
    Drag(pad, 500, 400)
    eq(opt.calloutAt, "400.0 320.0")
    about(pad.point[4], 500)
    about(pad.point[5], 400)
    opt.calloutScale = 100
    ns.UpdateCallouts()
    about(pad.point[4], 400)
    about(pad.point[5], 320)
end)

test("a right click on the foot brings the pad back under the team line", function()
    Line()
    local pad = Screen()
    Drag(pad, 640, 512)
    pad.grip.scripts.OnMouseUp(pad.grip, "RightButton")
    eq(opt.calloutAt, "")
    about(pad.point[4], 400)
    about(pad.point[5], 246)
end)

test("a left click on the foot moves nothing", function()
    Line()
    local pad = Screen()
    Drag(pad, 640, 512)
    pad.grip.scripts.OnMouseUp(pad.grip, "LeftButton")
    eq(opt.calloutAt, "640.0 512.0")
end)

test("in a fight the pad is not moved: the game would not let it, and the foot says so", function()
    local pad = Screen()
    Fight()
    local grip = pad.grip
    grip.scripts.OnDragStart(grip)
    eq(rawget(pad, "moving") == true, false)
    eq(#blocked, 0)
    eq(pad.strip.text, "It cannot be moved in a fight")
    grip.scripts.OnDragStop(grip)
    eq(opt.calloutAt, nil)
    eq(#blocked, 0)
end)

test("in a fight a right click on the foot is taken after it", function()
    Line()
    local pad = Screen()
    Drag(pad, 640, 512)
    Fight()
    pad.grip.scripts.OnMouseUp(pad.grip, "RightButton")
    eq(#blocked, 0)
    about(pad.point[4], 640)
    Peace()
    about(pad.point[4], 400)
end)

test("a fight that begins while the pad is carried lets it go where it is", function()
    local pad = Screen()
    local grip = pad.grip
    grip.scripts.OnDragStart(grip)
    eq(pad.moving, true)
    pad.x, pad.top = 640, 512
    Fight()
    eq(pad.moving, false)
    eq(opt.calloutAt, "640.0 512.0")
    eq(#blocked, 0)
    -- The mouse let go in the fight does nothing more
    grip.scripts.OnDragStop(grip)
    eq(#blocked, 0)
    eq(opt.calloutAt, "640.0 512.0")
end)

test("the pads of the basin and of the islands stand where that of the gulch was let go", function()
    Drag(Screen(), 640, 512)
    about(Basin().point[4], 640)
    about(Islands().point[5], 512)
end)

test("the pad of the basin is dragged by its foot too, and the others follow", function()
    local pad = Basin()
    eq(pad.grip ~= nil, true)
    Drag(pad, 300, 700)
    eq(opt.calloutAt, "300.0 700.0")
    world.map = 489
    about(Screen().point[4], 300)
end)

test("a place that is none is no place: the pad stands under the team line", function()
    Line()
    opt.calloutAt = "somewhere"
    about(Screen().point[4], 400)
    opt.calloutAt = 12
    ns.UpdateCallouts()
    about(Screen().point[4], 400)
end)

test("the samples of the settings have no grip: they stand on their stage", function()
    local page = Synced()
    for i = 1, 3 do eq(rawget(page.views[i].sample, "grip"), nil) end
end)

test("pointing at the foot tells how the pad is moved, and how it comes back", function()
    local pad = Screen()
    local lines = {}
    local AddLine, SetText = GameTooltip.AddLine, GameTooltip.SetText
    function GameTooltip:SetText(text) lines[#lines + 1] = text end
    function GameTooltip:AddLine(text) lines[#lines + 1] = text end
    local ok, why = pcall(pad.grip.scripts.OnEnter, pad.grip)
    GameTooltip.AddLine, GameTooltip.SetText = AddLine, SetText
    if not ok then error(why, 0) end
    eq(lines[1], "Drag to move")
    eq(lines[2], "Right-click: back under the team line")
end)

--------------------------------------------------------------------------------------
-- The corner of the pad: pulled, it makes the pad smaller or larger
--------------------------------------------------------------------------------------

-- A pad of the size the settings say, the middle of its top 400 across and 300 up of the
-- screen's measure
local function Stood(pad)
    pad.x, pad.top = 400 / pad.scale, 300 / pad.scale
    return pad
end

-- The mouse where the corner of the pad is when the pad is `share` of its size, and as
-- far beside it as `dx` and `dy` say
local function Corner(pad, share, dx, dy)
    mouse = { 400 + pad.width / 2 * share + (dx or 0), 300 - pad.height * share + (dy or 0) }
end

local function Take(pad, which) pad.corner.scripts.OnMouseDown(pad.corner, which or "LeftButton") end
local function Leave(pad, which) pad.corner.scripts.OnMouseUp(pad.corner, which or "LeftButton") end
-- The game draws again, and asks whoever wants to know
local function Draw(pad)
    if pad.corner.scripts.OnUpdate then pad.corner.scripts.OnUpdate(pad.corner, 0.02) end
end

test("the pad on the screen has the game's own corner for a size, at the right end of its foot", function()
    local pad = Screen()
    local corner = rawget(pad, "corner")
    eq(corner ~= nil, true)
    eq(corner.point[1], "BOTTOMRIGHT")
    eq(corner.normal, "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    eq(corner.height <= pad.footHeight, true)
end)

test("the corner pulled in makes the pad smaller, and pulled out larger again, while it is pulled", function()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.8)
    Draw(pad)
    eq(opt.calloutScale, 80)
    about(pad.scale, 0.8)
    Corner(pad, 0.9)
    Draw(pad)
    eq(opt.calloutScale, 90)
    about(pad.scale, 0.9)
    Leave(pad)
    about(pad.scale, 0.9)
end)

test("a pad already small is pulled to its whole size", function()
    opt.calloutScale = 60
    local pad = Stood(Screen())
    Corner(pad, 0.6)
    Take(pad)
    Corner(pad, 1)
    Draw(pad)
    eq(opt.calloutScale, 100)
    about(pad.scale, 1)
    Leave(pad)
end)

test("pulled, the pad stays where it stands: under the middle of the team line", function()
    Line()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.7)
    Draw(pad)
    Leave(pad)
    about(pad.point[4], 400 / 0.7)
    about(pad.point[5], 246 / 0.7)
    eq(opt.calloutAt, nil)
end)

test("the corner taken anywhere on it and not pulled changes nothing", function()
    local pad = Stood(Screen())
    Corner(pad, 1, -14, 14)
    Take(pad)
    Draw(pad)
    Leave(pad)
    eq(opt.calloutScale, nil)
    about(pad.scale, 1)
end)

test("the size goes by fives, as the slider of the settings does, and stays between 60 and 100", function()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.737)
    Draw(pad)
    eq(opt.calloutScale, 75)
    Corner(pad, 0.1)
    Draw(pad)
    eq(opt.calloutScale, 60)
    Corner(pad, 3)
    Draw(pad)
    eq(opt.calloutScale, 100)
    Leave(pad)
end)

test("the corner let go, the mouse changes nothing more; hidden while it is pulled, the pad lets go too", function()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Leave(pad)
    Corner(pad, 0.6)
    Draw(pad)
    eq(opt.calloutScale, nil)
    Corner(pad, 1)
    Take(pad)
    pad.corner.scripts.OnHide(pad.corner)
    Corner(pad, 0.6)
    Draw(pad)
    eq(opt.calloutScale, nil)
end)

test("the foot tells the size while the corner is pulled", function()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.85)
    Draw(pad)
    eq(pad.strip.text, "Size: 85%")
    Leave(pad)
end)

test("the settings are told of a size pulled, once for each", function()
    local told = 0
    function ns.SyncOptions() told = told + 1 end
    local ok, why = pcall(function()
        local pad = Stood(Screen())
        Corner(pad, 1)
        Take(pad)
        Corner(pad, 0.8)
        Draw(pad)
        Draw(pad)
        Leave(pad)
    end)
    ns.SyncOptions = nil
    if not ok then error(why, 0) end
    eq(told, 1)
end)

test("a right click on the corner brings the whole size back", function()
    opt.calloutScale = 70
    local pad = Stood(Screen())
    Take(pad, "RightButton")
    Leave(pad, "RightButton")
    eq(opt.calloutScale, 100)
    about(pad.scale, 1)
end)

test("in a fight the corner does nothing, and the foot says so", function()
    opt.calloutScale = 80
    local pad = Stood(Screen())
    Fight()
    Corner(pad, 0.8)
    Take(pad)
    eq(pad.strip.text, "It cannot be resized in a fight")
    Corner(pad, 0.6)
    Draw(pad)
    Leave(pad)
    Take(pad, "RightButton")
    Leave(pad, "RightButton")
    eq(opt.calloutScale, 80)
    about(pad.scale, 0.8)
    eq(#blocked, 0)
end)

test("a fight that begins while the corner is pulled leaves the pad as large as it is", function()
    local pad = Stood(Screen())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.8)
    Draw(pad)
    Fight()
    Corner(pad, 0.6)
    Draw(pad)
    Leave(pad)
    eq(opt.calloutScale, 80)
    about(pad.scale, 0.8)
    eq(#blocked, 0)
end)

test("the pads of the basin and of the islands have the corner too, and one size is that of all three", function()
    local pad = Stood(Basin())
    Corner(pad, 1)
    Take(pad)
    Corner(pad, 0.7)
    Draw(pad)
    Leave(pad)
    about(pad.scale, 0.7)
    eq(rawget(Islands(), "corner") ~= nil, true)
    about(Islands().scale, 0.7)
    world.map = 489
    about(Screen().scale, 0.7)
end)

test("the samples of the settings have no corner: their size is the slider's", function()
    local page = Synced()
    for i = 1, 3 do eq(rawget(page.views[i].sample, "corner"), nil) end
end)

test("pointing at the corner tells what it does, and how the whole size comes back", function()
    local pad = Screen()
    local lines = {}
    local AddLine, SetText = GameTooltip.AddLine, GameTooltip.SetText
    function GameTooltip:SetText(text) lines[#lines + 1] = text end
    function GameTooltip:AddLine(text) lines[#lines + 1] = text end
    local ok, why = pcall(function() pad.corner.scripts.OnEnter(pad.corner) end)
    GameTooltip.AddLine, GameTooltip.SetText = AddLine, SetText
    if not ok then error(why, 0) end
    eq(lines[1], "Drag to resize")
    eq(lines[2], "Right-click: full size")
end)

--------------------------------------------------------------------------------------
-- A pad made smaller: its words keep more of their size than it does
--------------------------------------------------------------------------------------

-- Texts as wide as their letters and their size make them
local function Measured()
    world.measure = function(text) return #(text.text or "") * (text.fontSize or 0) * 0.55 end
end

test("of its whole size a pad writes nothing larger; at the smallest, by 36 of a hundred", function()
    eq(ns.CalloutGrow(), 1)
    opt.calloutScale = 60
    about(ns.CalloutGrow(), 1.36)
    opt.calloutScale = 80
    about(ns.CalloutGrow(), 1.18)
end)

test("grown, the places and the names of both bases are written larger than they were made, all by as much", function()
    Measured()
    local pad = ns.CalloutPad(Widget())
    local place, caption = pad.north[1], pad.captions.north
    local made, name = place.alone.fontSize, caption.label.fontSize
    pad.Grow(1.3)
    eq(place.alone.fontSize, math.floor(made * 1.3))
    eq(place.label.fontSize, math.floor(made * 1.3))
    eq(pad.south[5].alone.fontSize, math.floor(made * 1.3))
    eq(pad.slots[6].alone.fontSize, math.floor(made * 1.3))
    eq(caption.label.fontSize, math.floor(name * 1.3))
    eq(pad.captions.south.label.fontSize, math.floor(name * 1.3))
    -- And whole again, as they were made
    pad.Grow(1)
    eq(place.alone.fontSize, made)
    eq(place.label.fontSize, made)
    eq(caption.label.fontSize, name)
end)

test("no place is written larger than its button is high", function()
    Measured()
    local pad = ns.CalloutPad(Widget())
    local made = pad.north[1].alone.fontSize
    pad.Grow(3)
    -- A button 26 high: a name of 21 at the most
    eq(pad.north[1].alone.fontSize, 21)
    eq(made < 21, true)
end)

test("the phrases grow together, and no more than the longest of them has room for", function()
    Measured()
    local pad = ns.CalloutPad(Widget())
    local made = pad.slots[7].alone.fontSize
    pad.Grow(1.3)
    for slot = 7, 10 do eq(pad.slots[slot].alone.fontSize, math.floor(made * 1.3)) end
    -- "Kill EFC" has 75 across and is 57.2 wide as made
    pad.Grow(2)
    for slot = 7, 10 do eq(pad.slots[slot].alone.fontSize, math.floor(made * 75 / 57.2)) end
end)

test("beside a key a phrase has less room: with one key in the row, none of the four grows past that", function()
    Measured()
    local pad = ns.CalloutPad(Widget())
    local made = pad.slots[7].alone.fontSize
    opt.calloutKey9 = "F9"
    pad.Sync()
    pad.Grow(1.3)
    for _, slot in ipairs({ 7, 8, 10 }) do eq(pad.slots[slot].alone.fontSize, made) end
    eq(pad.slots[9].label.fontSize <= made, true)
end)

test("a name never comes out smaller than it was made, however little room it has", function()
    world.measure = function(text) return #(text.text or "") * (text.fontSize or 0) * 3 end
    local pad = ns.CalloutPad(Widget())
    local place, phrase = pad.north[1].alone.fontSize, pad.slots[9].alone.fontSize
    pad.Grow(1.3)
    eq(pad.north[1].alone.fontSize, place)
    eq(pad.slots[9].alone.fontSize, phrase)
end)

test("grown, the name of a place and its key stand as one in the middle still", function()
    Measured()
    local pad = ns.CalloutPad(Widget())
    local place = pad.north[1]
    local made = place.label.fontSize
    local width = #place.alone.text * made * 0.55
    about(place.label.point[4], (width - 17) / 2)
    pad.Grow(1.3)
    local to = math.floor(made * 1.3)
    eq(place.label.point[1], "RIGHT")
    eq(place.label.point[3], "CENTER")
    about(place.label.point[4], (width * to / made - 17) / 2)
    eq(place.key.point[1], "LEFT")
    about(place.key.point[4], (width * to / made - 17) / 2 + 5)
end)

test("grown, the pad of the islands writes each of its rows larger: nodes, numbers, phrases, and the flag as far as its longest name goes", function()
    Measured()
    local pad = ns.Darkspear.Pad(Widget())
    local tab, count, phrase, flag = pad.tabs[1], pad.says[2], pad.says[7], pad.flags[3]
    local made = { tab.alone.fontSize, count.alone.fontSize, phrase.alone.fontSize, flag.alone.fontSize }
    pad.Grow(1.2)
    eq(tab.alone.fontSize, math.floor(made[1] * 1.2))
    eq(pad.tabs[5].alone.fontSize, math.floor(made[1] * 1.2))
    eq(count.alone.fontSize, math.floor(made[2] * 1.2))
    eq(pad.says[6].alone.fontSize, math.floor(made[2] * 1.2))
    eq(phrase.alone.fontSize, math.floor(made[3] * 1.2))
    -- "Our FC: Tower" is 92.95 wide as made and has 107 across
    eq(flag.alone.fontSize, math.floor(made[4] * 107 / 92.95))
    eq(pad.flags[1].alone.fontSize, flag.alone.fontSize)
    pad.Grow(1)
    eq(tab.alone.fontSize, made[1])
    eq(flag.alone.fontSize, made[4])
end)

test("a number with its key under it grows little, and the other numbers with it", function()
    Measured()
    opt.arathiKey7 = "F7"
    local pad = ns.Arathi.Pad(Widget())
    pad.Sync()
    local made = pad.says[1].alone.fontSize
    pad.Grow(1.36)
    eq(pad.says[1].alone.fontSize, math.floor(made * 1.15))
    eq(pad.says[2].label.fontSize, math.floor(made * 1.15))
end)

test("the pad on the screen writes its words larger when it is made smaller, and as made when whole again", function()
    Measured()
    local pad = Screen()
    local place = pad.Block("ours")[2]
    local made = place.alone.fontSize
    opt.calloutScale = 60
    ns.UpdateCallouts()
    eq(place.alone.fontSize > made, true)
    opt.calloutScale = 100
    ns.UpdateCallouts()
    eq(place.alone.fontSize, made)
end)

test("in a fight the words stay as they are, as the size does: both follow after it", function()
    Measured()
    local pad = Screen()
    local place = pad.Block("ours")[2]
    local made = place.alone.fontSize
    Fight()
    opt.calloutScale = 60
    ns.UpdateCallouts()
    Tick()
    eq(place.alone.fontSize, made)
    Peace()
    eq(place.alone.fontSize > made, true)
    eq(#blocked, 0)
end)

-- The pad of the basin on the screen was made with names too wide to grow: what it is
-- asked for is looked at
test("the pad of the basin on the screen is asked for larger words when it is made smaller, and for words as made when whole", function()
    local pad = Basin()
    local Grow, asked = pad.Grow, nil
    pad.Grow = function(by)
        asked = by
        return Grow(by)
    end
    opt.calloutScale = 60
    All()
    about(asked, 1.36)
    opt.calloutScale = 100
    All()
    about(asked, 1)
    pad.Grow = Grow
end)

test("the samples of the settings write their words as the pad on the screen does", function()
    Measured()
    opt.calloutScale = 60
    local page, _, Sync = Synced()
    local place, tab = page.views[1].sample.north[1], page.views[2].sample.tabs[1]
    local grown, node = place.alone.fontSize, tab.alone.fontSize
    opt.calloutScale = 100
    Sync()
    eq(place.alone.fontSize < grown, true)
    eq(tab.alone.fontSize < node, true)
end)

--------------------------------------------------------------------------------------
-- The grip is seen
--------------------------------------------------------------------------------------

test("the grip is seen: six dots at the left end of the foot; the right end is the corner's", function()
    local grip = Screen().grip
    eq(#grip.dots, 6)
    for _, dot in ipairs(grip.dots) do
        eq(dot.width, 3)
        eq(dot.height, 3)
    end
    for _, dot in ipairs(grip.dots) do
        eq(dot.point[2], grip)
        eq(dot.point[3], "LEFT")
    end
end)

test("under the mouse the grip is lit and its dots are gold; left, it is as before", function()
    local grip = Screen().grip
    local gold, dim = ns.Theme.color.gold, ns.Theme.color.dim
    grip.scripts.OnLeave(grip)
    eq(grip.lit.shown, false)
    eq(grip.dots[1].color[1], dim[1])
    grip.scripts.OnEnter(grip)
    eq(grip.lit.shown, true)
    for _, dot in ipairs(grip.dots) do
        eq(dot.color[1], gold[1])
        eq(dot.color[2], gold[2])
    end
    grip.scripts.OnLeave(grip)
    eq(grip.lit.shown, false)
    eq(grip.dots[6].color[1], dim[1])
end)

test("while the pad is carried its grip stays lit, wherever the mouse is", function()
    local pad = Screen()
    local grip = pad.grip
    grip.scripts.OnEnter(grip)
    grip.scripts.OnDragStart(grip)
    grip.scripts.OnLeave(grip)
    eq(grip.lit.shown, true)
    pad.x, pad.top = 640, 512
    grip.scripts.OnDragStop(grip)
    eq(grip.lit.shown, false)
end)

--------------------------------------------------------------------------------------
-- A small pad is drawn plain: colours in the grounds, no lines along the feet
--------------------------------------------------------------------------------------

-- Is the ground of a button the colour `field` with a fifth of `shade` in it?
local function Tinted(button, field, shade)
    for i = 1, 3 do about(button.ground.color[i], field[i] + (shade[i] - field[i]) * 0.2) end
end
local function Plainly(button, field)
    for i = 1, 3 do about(button.ground.color[i], field[i]) end
end

test("a pad of 80 of a hundred or smaller is drawn plain, a larger one is not", function()
    eq(ns.CalloutPlain(), false)
    opt.calloutScale = 85
    eq(ns.CalloutPlain(), false)
    opt.calloutScale = 80
    eq(ns.CalloutPlain(), true)
    opt.calloutScale = 60
    eq(ns.CalloutPlain(), true)
end)

test("drawn plain, a place wears the colour of its base in its ground and no line along its foot; and back", function()
    local c = ns.Theme.color
    local pad = ns.CalloutPad(Widget())
    local north, south = pad.north[1], pad.south[3]
    eq(north.band.shown, true)
    Plainly(north, c.cardTop)
    pad.Plain(true)
    eq(north.band.shown, false)
    eq(south.band.shown, false)
    Tinted(north, c.cardTop, c.blue)
    Tinted(south, c.cardTop, c.red)
    -- The middle is of neither base
    Plainly(pad.slots[6], c.cardTop)
    pad.Plain(false)
    eq(north.band.shown, true)
    eq(Hue(north.band), BLUE)
    Plainly(north, c.cardTop)
end)

test("drawn plain, a place under the mouse is raised as any other, and tinted again when the mouse has left", function()
    local c = ns.Theme.color
    local pad = ns.CalloutPad(Widget())
    local place = pad.north[2]
    pad.Plain(true)
    place.Over(true)
    Plainly(place, c.raised)
    place.Over(false)
    Tinted(place, c.cardTop, c.blue)
end)

test("drawn plain, a place still flashes along its foot in the colour of the team spoken of", function()
    local pad = ns.CalloutPad(Widget())
    local place = pad.south[1]
    pad.Plain(true)
    place.Flash(ns.Theme.color.blue)
    eq(place.band.shown, true)
    eq(Hue(place.band), BLUE)
    Pass(1)
    eq(place.band.shown, false)
end)

test("drawn plain, the numbers and the carriers of the islands wear their team in the ground; the node chosen keeps its gold line", function()
    local c = ns.Theme.color
    local pad = ns.Darkspear.Pad(Widget())
    ns.Darkspear.SetNode(2)
    pad.Sync()
    local theirs, ours = pad.says[1].band.color, pad.says[12].band.color
    pad.Plain(true)
    for what = 1, 6 do
        eq(pad.says[what].band.shown, false)
        Tinted(pad.says[what], c.cardTop, theirs)
    end
    eq(pad.says[11].band.shown, false)
    Tinted(pad.says[11], c.card, theirs)
    Tinted(pad.says[12], c.card, ours)
    eq(pad.tabs[2].band.shown, true)
    eq(Hue(pad.tabs[2].band), "e8b04a")
    pad.Plain(false)
    eq(pad.says[1].band.shown, true)
    eq(pad.says[11].band.shown, true)
end)

test("the pad on the screen is drawn plain when it is made small, and with its lines when it is larger again", function()
    local pad = Screen()
    local place = pad.Block("ours")[2]
    eq(place.band.shown, true)
    opt.calloutScale = 70
    ns.UpdateCallouts()
    eq(place.band.shown, false)
    opt.calloutScale = 90
    ns.UpdateCallouts()
    eq(place.band.shown, true)
end)

test("in a fight the pad is drawn as it was: plain only after it, with its size", function()
    local pad = Screen()
    local place = pad.Block("ours")[2]
    Fight()
    opt.calloutScale = 60
    ns.UpdateCallouts()
    Tick()
    eq(place.band.shown, true)
    Peace()
    eq(place.band.shown, false)
    eq(#blocked, 0)
end)

test("the pad of the basin on the screen is drawn plain when it is made small", function()
    local pad = Basin()
    eq(pad.says[1].band.shown, true)
    opt.calloutScale = 60
    All()
    eq(pad.says[1].band.shown, false)
    opt.calloutScale = 100
    All()
    eq(pad.says[1].band.shown, true)
end)

test("the samples of the settings are drawn as the pad on the screen is", function()
    opt.calloutScale = 60
    local page, _, Sync = Synced()
    local place, count = page.views[1].sample.north[1], page.views[2].sample.says[1]
    eq(place.band.shown, false)
    eq(count.band.shown, false)
    opt.calloutScale = 100
    Sync()
    eq(place.band.shown, true)
    eq(count.band.shown, true)
end)

--------------------------------------------------------------------------------------
-- The language of the callouts: what goes to the chat can be in another than the client's
--------------------------------------------------------------------------------------

-- The addon as it is on a client of another language, with the files of every language
local function Client(code)
    local copy = {}
    for _, name in ipairs(OTHERS) do copy[name] = ns[name] end
    local was, classes = GetLocale, LOCALIZED_CLASS_NAMES_MALE
    function GetLocale() return code end
    local firstFrame, firstTicker = #frames + 1, #tickers + 1
    assert(loadfile("Locales/Locales.lua"))("BGWinRate", copy)
    for _, each in ipairs(CODES) do assert(loadfile("Locales/" .. each .. ".lua"))("BGWinRate", copy) end
    for _, file in ipairs({ "Theme.lua", "Callouts.lua", "Nodes.lua" }) do assert(loadfile(file))("BGWinRate", copy) end
    copy.InitCallouts(opt)
    for _, kind in ipairs(copy.NodePads) do kind.Init(opt) end
    return copy, function()
        GetLocale, LOCALIZED_CLASS_NAMES_MALE = was, classes
        for i = #frames, firstFrame, -1 do frames[i].events = {} end
        for i = #tickers, firstTicker, -1 do tickers[i] = nil end
    end
end

test("the callouts can speak every language the addon has, and each is offered by its own name", function()
    eq(table.concat(ns.TONGUES, " "), "enUS deDE frFR esES ptBR itIT ruRU zhCN zhTW koKR")
    local names = {}
    for i, code in ipairs(ns.TONGUES) do names[i] = ns.TONGUE_NAMES[code] or "?" end
    eq(table.concat(names, " "), "English Deutsch Français Español Português Italiano Русский 简体中文 繁體中文 한국어")
end)

test("they speak the language of the client until another is chosen", function()
    eq(ns.CalloutTongue(), "enUS")
    eq(ns.CalloutText(1, false, nil, "theirs"), "EFC: their tunnel")
    opt.calloutTongue = ""
    eq(ns.CalloutTongue(), "enUS")
    opt.calloutTongue = "xxXX"
    eq(ns.CalloutTongue(), "enUS")
    local copy, Gone = Client("zhCN")
    opt.calloutTongue = ""
    local tongue, text = copy.CalloutTongue(), copy.CalloutText(1, false, nil, "theirs")
    Gone()
    eq(tongue, "zhCN")
    eq(text, "敌方旗手在对面地道")
end)

-- 1 the Americas and Oceania, 2 Korea, 3 Europe, 4 Taiwan, 5 China
test("on a server of the Americas or Europe they speak English, until another is chosen", function()
    local copy, Gone = Client("zhCN")
    local region
    function GetCurrentRegion() return region end
    local told = {}
    for i = 1, 5 do
        region, opt.calloutTongue = i, ""
        told[i] = copy.CalloutTongue()
    end
    region = 1
    local text, name = copy.CalloutText(1, false, nil, "theirs"), copy.CalloutName(1)
    copy.SetCalloutTongue("zhCN")
    local chosen = copy.CalloutTongue()
    Gone()
    GetCurrentRegion = nil
    eq(table.concat(told, " "), "enUS zhCN enUS zhCN zhCN")
    eq(text, "EFC: their tunnel")
    eq(name, "地道")
    eq(chosen, "zhCN")
end)

-- Texts of a language whose file ends before the last of the callouts are of no use here
test("a language the callouts have not all their words of is not offered, and its client speaks English", function()
    local copy = {}
    for _, name in ipairs(OTHERS) do copy[name] = ns[name] end
    local was = GetLocale
    function GetLocale() return "xxXX" end
    assert(loadfile("Locales/Locales.lua"))("BGWinRate", copy)
    local some = {}
    for i = 1, #copy.LOCALE_KEYS - 60 do some[i] = "x" end
    copy.AddLocale({ "xxXX" }, some)
    GetLocale = was
    eq(table.concat(copy.TONGUES, " "), "enUS")
    eq(copy.HomeTongue(), "enUS")
end)

-- The two kinds of Spanish have one file, and so have those of Portuguese
test("a client of a language that shares its file speaks what the file has", function()
    local copy, Gone = Client("esMX")
    opt.calloutTongue = ""
    local tongue, text, name = copy.CalloutTongue(), copy.CalloutText(1, false, nil, "theirs"), copy.CalloutName(1)
    Gone()
    eq(tongue, "esES")
    eq(text, "Portador enemigo en el túnel de su base")
    eq(name, "Túnel")
end)

-- A button has little room, a line of the chat has much
test("what is short on a button is written out in the chat, as on the map of that language", function()
    local full = { deDE = "Inc Sägewerk: 2", frFR = "Inc Scierie : 2", esES = "Inc Aserradero: 2", ptBR = "Inc Serraria: 2",
        itIT = "Inc Segheria: 2", ruRU = "Инк Лесопилка: 2", koKR = "제재소 적 2명", zhCN = "伐木场来了 2 个" }
    for code, text in pairs(full) do
        ns.SetCalloutTongue(code)
        eq(ns.Arathi.Text(2, 3), text)
    end
    local copy, Gone = Client("esES")
    local name = copy.Arathi.Name(2)
    Gone()
    eq(#name < #"Aserradero", true)
end)

-- Every sentence the callouts come to say now, by both teams and of every node
local function Sentences()
    local said = {}
    local function Say(text) if text then said[#said + 1] = text end end
    for _, named in ipairs({ false, true }) do
        match.board, match.healers, match.theirs, match.ours = {}, {}, nil, nil
        if named then
            match.board = { rat = { name = "Tunnelrat", class = "DRUID", side = 1 }, man = { name = "Bannerman", class = "WARRIOR", side = 0 },
                bolt = { name = "Holybolt", class = "PRIEST", side = 1 }, tide = { name = "Tidecaller", class = "SHAMAN", side = 1 } }
            match.healers, match.theirs, match.ours = { bolt = true, tide = true }, "rat", "man"
        end
        for slot = 1, 10 do
            for _, own in ipairs({ false, true }) do
                for _, base in ipairs({ "ours", "theirs" }) do Say((ns.CalloutText(slot, own, nil, base))) end
            end
        end
    end
    for _, kind in ipairs(ns.NodePads) do
        -- Five nodes each, and after them the buttons that speak
        for n = 1, 5 do
            for what = 1, kind.slots - 5 do Say(kind.Text(n, what)) end
        end
    end
    match.ours = "mark"
    Say(ns.CalloutText(1, true, nil, "ours"))
    Say(ns.CalloutText(8))
    return said
end

test("in every language each sentence is one of its own, whole, and no longer than a macro takes", function()
    ns.SetCalloutTongue("enUS")
    local english = Sentences()
    for _, code in ipairs(CODES) do
        ns.SetCalloutTongue(code)
        local said = Sentences()
        eq(#said, #english)
        for i, text in ipairs(said) do
            if text == english[i] and text ~= "Inc Camp" or text:find("[{}]") or #text > 250 then error(code .. ": " .. text, 2) end
        end
    end
end)

test("on an English client they send Chinese, and the buttons stay English", function()
    ns.SetCalloutTongue("zhCN")
    eq(opt.calloutTongue, "zhCN")
    local pad = Screen()
    eq(ns.CalloutName(1), "Tunnel")
    Press(pad.Block("theirs")[1])
    eq(sent[1][1], "敌方旗手在对面地道")
    eq(sent[1][2], "INSTANCE_CHAT")
    Press(pad.slots[6], "RightButton")
    eq(sent[2][1], "我方旗手往中场走，来接应")
    ns.SetCalloutTongue("zhTW")
    Press(pad.Block("theirs")[1])
    eq(sent[3][1], "敵方旗手在對面地道")
    ns.SetCalloutTongue("enUS")
    Press(pad.Block("theirs")[1])
    eq(sent[4][1], "EFC: their tunnel")
end)

test("on a Chinese client they send English, and the buttons stay Chinese", function()
    local copy, Gone = Client("zhCN")
    LOCALIZED_CLASS_NAMES_MALE = { DRUID = "德鲁伊", PRIEST = "牧师", SHAMAN = "萨满祭司" }
    match.board = { rat = { name = "Tunnelrat", class = "DRUID", side = 1 } }
    match.theirs = "rat"
    copy.SetCalloutTongue("enUS")
    local name, text = copy.CalloutName(1), copy.CalloutText(1, false, nil, "theirs")
    local node, count = copy.Arathi.Name(1), copy.Arathi.Text(1, 3)
    copy.SetCalloutTongue("zhCN")
    local own = copy.CalloutText(1, false, nil, "theirs")
    Gone()
    eq(name, "地道")
    eq(text, "EFC Tunnelrat (Druid): their tunnel")
    eq(node, "兽栏")
    eq(count, "Inc ST: 2")
    eq(own, "敌方旗手 Tunnelrat (德鲁伊) 在对面地道")
end)

-- Nothing of one language is left in a sentence of another: names aside, no Latin letter
test("in a language with letters of its own every sentence is in these, with the class of the carrier", function()
    for _, tongue in ipairs({ "zhCN", "zhTW", "ruRU", "koKR" }) do
        ns.SetCalloutTongue(tongue)
        for _, text in ipairs(Sentences()) do
            local rest = text:gsub("Tunnelrat", ""):gsub("Bannerman", ""):gsub("Holybolt", ""):gsub("Tidecaller", "")
            if rest:find("[A-Za-z]") then error("not all its own: " .. text, 2) end
        end
    end
end)

test("the pads of nodes speak it too, and their buttons stay as they were", function()
    world.map = 529
    ns.SetCalloutTongue("zhCN")
    ns.Arathi.Update()
    local pad = Named("BGWinRateArathi")
    eq(ns.Arathi.Name(1), "ST")
    ns.Arathi.SetNode(1)
    Press(pad.says[3])
    eq(sent[1][1], "兽栏来了 2 个")
    Press(pad.tabs[5], "RightButton")
    eq(sent[2][1], "农场来人了")
end)

test("why there is nothing to say is told in the language of the client", function()
    ns.SetCalloutTongue("zhCN")
    local text, why = ns.CalloutText(7)
    eq(text, nil)
    eq(why, "No enemy healer is known yet")
end)

test("chosen in a fight, the language is that of the buttons after it", function()
    local pad = Screen()
    Fight()
    ns.SetCalloutTongue("zhCN")
    Press(pad.Block("theirs")[1])
    eq(sent[1][1], "EFC: their tunnel")
    eq(#blocked, 0)
    Peace()
    Press(pad.Block("theirs")[1])
    eq(sent[2][1], "敌方旗手在对面地道")
    eq(#blocked, 0)
end)

test("the settings page has the language under the size, within the lowest stage", function()
    local page, kit = Synced()
    local tongue, size, try = page.tongue, page.size, page.try
    eq(tongue.value.text, "English")
    eq(#tongue.items, #ns.TONGUES)
    -- The list has room on the page, which is 474 high
    eq(-tongue.point[5] + tongue.height + 3 + #tongue.items * 26 + 2 <= 474, true)
    eq(tongue.width, try.width)
    eq(tongue.point[4], try.point[4])
    local foot = -size.point[5] + size.height
    eq(-tongue.point[5] >= foot + 6, true)
    eq(-tongue.point[5] + tongue.height <= 20 + 124 - 8, true)
    Click(tongue.items[8])
    eq(opt.calloutTongue, "zhCN")
    eq(kit.changed, 1)
    -- The sample that is shown tells at once how it sounds
    eq(page.views[1].sample.strip.text, "Not sent here: 敌方旗手在对面地道")
    Click(page.chips[2])
    Click(tongue.items[1])
    eq(page.views[2].sample.strip.text, "Not sent here: Inc ST: 2")
end)

test("what may have letters of any language is drawn with a font for each alphabet", function()
    local made = {}
    function CreateFontFamily(name, members)
        made[#made + 1] = { name = name, members = members }
        return made[#made]
    end
    local ok, why = pcall(function()
        local page = Synced()
        -- The languages by their own names, and what is sent, at the foot of the pads
        local texts = { page.tongue.value, page.views[1].sample.strip, page.views[2].sample.strip }
        for _, item in ipairs(page.tongue.items) do texts[#texts + 1] = item.text end
        eq(#texts, 3 + #ns.TONGUES)
        for _, text in ipairs(texts) do
            local family = rawget(text, "family")
            eq(family ~= nil, true)
            local files = {}
            for _, member in ipairs(family.members) do files[member.alphabet] = member.file end
            eq(files.simplifiedchinese, "Fonts\\ARKai_T.ttf")
            eq(files.traditionalchinese, "Fonts\\blei00d.TTF")
            eq(type(files.roman), "string")
        end
        eq(rawget(page.tongue.value, "family"), rawget(page.tongue.items[2].text, "family"))
        eq(#made, 2)                       -- one for each size and file
    end)
    CreateFontFamily = nil
    if not ok then error(why, 0) end
end)

print(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
