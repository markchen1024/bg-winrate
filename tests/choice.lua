-- The list one of several is chosen from: when it opens, when it goes, and what it sets.
-- From the addon's folder, with Lua 5.1:  lua tests/choice.lua

--------------------------------------------------------------------------------------
-- A game of frames that are shown, hidden, pointed at and clicked
--------------------------------------------------------------------------------------

local fight = false            -- are we in a fight?
local frames = {}

-- Stands for a frame, a texture or a text: takes any call
local Widget
do
    local methods = {}
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.UnregisterAllEvents(self) self.events = {} end
    function methods.SetText(self, text) self.text = text end
    function methods.GetText(self) return self.text end
    function methods.SetShown(self, on)
        on = on and true or false
        if self.shown == on then return end
        self.shown = on
        local tell = self.scripts[on and "OnShow" or "OnHide"]
        if tell then tell(self) end
    end
    function methods.Show(self) self:SetShown(true) end
    function methods.Hide(self) self:SetShown(false) end
    function methods.IsShown(self) return self.shown end
    function methods.IsMouseOver(self) return rawget(self, "over") or false end
    function methods.SetFont() return true end
    function methods.EnableKeyboard(self, on) self.keyboard = on end
    -- In a fight the game lets no addon say where the keys go
    function methods.SetPropagateKeyboardInput(self, on)
        if fight then error("SetPropagateKeyboardInput in a fight", 2) end
        self.lets = on
    end
    for _, name in ipairs({ "CreateTexture", "CreateFontString", "GetThumbTexture" }) do
        methods[name] = function() return Widget() end
    end
    for _, name in ipairs({ "GetWidth", "GetHeight", "GetStringWidth", "GetLeft", "GetTop" }) do
        methods[name] = function() return 100 end
    end
    local function Nothing() end
    local meta = { __index = function(_, key) return methods[key] or Nothing end }
    function Widget()
        return setmetatable({ scripts = {}, events = {}, shown = true }, meta)
    end
end

function CreateFrame()
    local frame = Widget()
    frames[#frames + 1] = frame
    return frame
end

local function Fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
    end
end

STANDARD_TEXT_FONT = "font"
function GetLocale() return "enUS" end
function GetTime() return 1000 end
function InCombatLockdown() return fight end
function CreateColor(...) return { ... } end

--------------------------------------------------------------------------------------
-- The addon: its look and its pages, and in place of the other files what they tell
--------------------------------------------------------------------------------------

local ns = {}
for _, file in ipairs({ "Locales/Locales.lua", "Theme.lua" }) do assert(loadfile(file))("BGWinRate", ns) end

local NAMES = { slab = "Joined", tag = "Flat", plain = "Text" }
local chosen, sets             -- what is chosen, and how often the list set it

-- A choice of three, the second chosen, brought up to date at every change as the window does
local function Choice()
    fight, frames, chosen, sets = false, {}, "tag", 0
    local row
    row = ns.Theme.Choice(Widget(), 360, 50, "Style", { "slab", "tag", "plain" }, NAMES, function() return chosen end, function(value)
        chosen, sets = value, sets + 1
        row.Sync()
    end)
    row.Sync()
    return row
end

-- A press of the mouse on a frame, or on nothing of ours: told to all, then the click
local function Press(frame, row)
    for _, other in ipairs(frames) do other.over = false end
    if frame then frame.over = true end
    -- One of the list lies on the list
    for _, item in ipairs(row.items) do
        if item == frame then row.list.over = true end
    end
    Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    if frame and frame.scripts.OnClick then frame.scripts.OnClick(frame, "LeftButton") end
end

local function Opened()
    local row = Choice()
    Press(row, row)
    return row
end

-- Which of the list are marked as chosen, by their place
local function Marked(row)
    local at = {}
    for i, item in ipairs(row.items) do
        if item.dot.shown then at[#at + 1] = i end
    end
    return table.concat(at, " ")
end

local failed, ran = 0, 0
local function test(name, fn)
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
-- Opened and chosen from
--------------------------------------------------------------------------------------

test("the box tells what is chosen, and the list is not open", function()
    local row = Choice()
    eq(row.value.text, "Flat")
    eq(row.list.shown, false)
end)

test("a click opens the list, with all there is in its order and the chosen one marked", function()
    local row = Opened()
    eq(row.list.shown, true)
    eq(#row.items, 3)
    eq(row.items[1].text.text, "Joined")
    eq(row.items[2].text.text, "Flat")
    eq(row.items[3].text.text, "Text")
    eq(Marked(row), "2")
    eq(sets, 0)
end)

test("a click on one of the list chooses it and puts the list away", function()
    local row = Opened()
    Press(row.items[3], row)
    eq(chosen, "plain")
    eq(sets, 1)
    eq(row.list.shown, false)
    eq(row.value.text, "Text")
    eq(Marked(row), "3")
end)

test("a click on the one already chosen puts the list away and sets nothing", function()
    local row = Opened()
    Press(row.items[2], row)
    eq(sets, 0)
    eq(row.list.shown, false)
end)

test("what is chosen by something else, as by the default settings, is shown too", function()
    local row = Opened()
    chosen = "slab"
    row.Sync()
    eq(row.value.text, "Joined")
    eq(Marked(row), "1")
end)

--------------------------------------------------------------------------------------
-- Put away
--------------------------------------------------------------------------------------

test("a second click on the box puts the list away", function()
    local row = Opened()
    Press(row, row)
    eq(row.list.shown, false)
    eq(sets, 0)
end)

test("a press of the mouse elsewhere puts the list away", function()
    local row = Opened()
    Press(nil, row)
    eq(row.list.shown, false)
    eq(sets, 0)
end)

test("a press on the edge of the list leaves it", function()
    local row = Opened()
    Press(row.list, row)
    eq(row.list.shown, true)
end)

test("the mouse is listened for only while the list is open", function()
    local row = Choice()
    eq(next(row.list.events), nil)
    Press(row, row)
    eq(row.list.events.GLOBAL_MOUSE_DOWN, true)
    Press(row, row)
    eq(next(row.list.events), nil)
end)

-- The page hides and the list with it, though nobody hid the list: the game tells it so,
-- and would show it again with the page
test("the list does not come back with its page", function()
    local row = Opened()
    row.list.scripts.OnHide(row.list)
    eq(row.list.shown, false)
    eq(next(row.list.events), nil)
end)

--------------------------------------------------------------------------------------
-- Keys
--------------------------------------------------------------------------------------

test("Escape puts the list away and goes no further: the window stays", function()
    local row = Opened()
    eq(row.list.keyboard, true)
    row.list.scripts.OnKeyDown(row.list, "ESCAPE")
    eq(row.list.lets, false)
    eq(row.list.shown, false)
end)

test("every other key goes on to the game, after an Escape too", function()
    local row = Opened()
    row.list.scripts.OnKeyDown(row.list, "ESCAPE")
    Press(row, row)
    row.list.scripts.OnKeyDown(row.list, "W")
    eq(row.list.lets, true)
    eq(row.list.shown, true)
end)

test("in a fight the list opens and takes no key", function()
    local row = Choice()
    fight = true
    Press(row, row)
    eq(row.list.shown, true)
    eq(row.list.keyboard, false)
    Press(row.items[1], row)
    eq(chosen, "slab")
end)

test("a fight that begins while the list is open frees the keys", function()
    local row = Opened()
    Fire("PLAYER_REGEN_DISABLED")
    eq(row.list.keyboard, false)
    eq(row.list.shown, true)
end)

--------------------------------------------------------------------------------------
-- The style of the win rate, on the Nameplate page
--------------------------------------------------------------------------------------

test("the style and the place of the win rate are chosen from a list each, and neither sets the other", function()
    Choice()
    ns.STYLES, ns.PLACES, ns.LOW_GAMES = { "slab", "tag", "plain", "capsule" }, { "barLeft", "barRight", "nameLeft", "nameRight" }, 10
    function ns.Tag() return Widget() end
    function ns.TagGames() return Widget() end
    function ns.PlaceTag() end
    function ns.IsEnabled() return false end
    function ns.HideTag() end
    assert(loadfile("Pages.lua"))("BGWinRate", ns)
    local widgets, changes = {}, 0
    local kit = { width = 720, opt = { style = "slab", place = "barLeft", size = 10, x = 0, y = 0 } }
    function kit.Add(widget)
        widgets[#widgets + 1] = widget
        return widget
    end
    function kit.Changed()
        changes = changes + 1
        for _, widget in ipairs(widgets) do widget.Sync() end
    end
    for _, page in ipairs(ns.Pages) do
        if page.name == "Nameplate" then page.Build(Widget(), kit) end
    end
    local lists = {}
    for _, widget in ipairs(widgets) do
        if rawget(widget, "items") then lists[#lists + 1] = widget end
    end
    eq(#lists, 2)
    local style, place = lists[1], lists[2]
    kit.Changed()
    eq(style.value.text, "Slanted tag")
    eq(place.value.text, "Left of the health bar")
    eq(#style.items, 4)
    eq(#place.items, 4)
    Press(style, style)
    Press(style.items[4], style)
    eq(kit.opt.style, "capsule")
    eq(kit.opt.place, "barLeft")
    eq(changes, 2)
    Press(place, place)
    Press(place.items[4], place)
    eq(kit.opt.place, "nameRight")
    eq(kit.opt.style, "capsule")
    eq(changes, 3)
    eq(style.value.text, "Capsule")
    eq(place.value.text, "Right of the name")
end)

print(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
