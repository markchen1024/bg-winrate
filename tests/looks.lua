-- The looks of the win rate on a nameplate: what each is drawn of, and where it stands, on
-- the game's own nameplates and on those of the addons that draw them in its place.
-- From the addon's folder, with Lua 5.1:  lua tests/looks.lua

--------------------------------------------------------------------------------------
-- A game: frames that remember where they are and what they look like, and one nameplate
--------------------------------------------------------------------------------------

local now, timers, frames
local plate                    -- the nameplate on the screen
local installed                -- [name] = true: the other addons that run

function print() end           -- what the addon writes to the chat is not looked at here
local say = io and io.write and function(text) io.write(text, "\n") end or function() end

local Widget
do
    local methods = {}
    function methods.SetScript(self, name, fn) self.scripts[name] = fn end
    function methods.RegisterEvent(self, event) self.events[event] = true end
    function methods.UnregisterEvent(self, event) self.events[event] = nil end
    function methods.Show(self) self.shown = true end
    function methods.Hide(self) self.shown = false end
    function methods.SetShown(self, on) self.shown = on and true or false end
    function methods.IsShown(self) return self.shown end
    function methods.IsVisible(self) return self.shown end
    function methods.SetText(self, text) self.text = text end
    function methods.GetText(self) return self.text end
    function methods.SetFont(self, file, size, flags) self.font, self.size, self.flags = file, size, flags return true end
    function methods.SetTextColor(self, r, g, b) self.ink = { r, g, b } end
    -- Ten wide for every letter
    function methods.GetStringWidth(self) return 10 * #(rawget(self, "text") or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    function methods.SetTexture(self, file) self.texture = file end
    function methods.SetColorTexture(self, r, g, b, a) self.texture = ("%s %s %s %s"):format(r, g, b, a or 1) end
    function methods.SetVertexColor(self, r, g, b, a) self.tint = { r, g, b, a or 1 } end
    function methods.SetGradient(self, way) self.gradient = way end
    function methods.SetTexCoord(self, ...) self.coord = table.concat({ ... }, " ") end
    function methods.SetWidth(self, width) self.width = width end
    function methods.SetHeight(self, height) self.height = height end
    function methods.SetSize(self, width, height) self.width, self.height = width, height end
    function methods.ClearAllPoints(self) self.points = {} end
    function methods.SetPoint(self, point, to, there, x, y) self.points[point] = { to = to, there = there, x = x, y = y } end
    function methods.GetFrameLevel() return 1 end
    function methods.CreateTexture(self)
        local texture = Widget()
        self.made[#self.made + 1] = texture
        return texture
    end
    methods.CreateFontString, methods.GetThumbTexture = methods.CreateTexture, methods.CreateTexture
    local function Nothing() end
    -- What addons write on their frames: not there unless one of them wrote it
    local written = {}
    for _, key in ipairs({ "Health", "Name", "healthBar", "unitName", "ActorNameSpecial", "health", "name", "nameplate",
        "widgets", "details", "unitFrame", "items", "PlayerLevelDiffFrame" }) do written[key] = true end
    local meta = { __index = function(_, key) return methods[key] or not written[key] and Nothing or nil end }
    function Widget()
        return setmetatable({ scripts = {}, events = {}, points = {}, made = {}, shown = true }, meta)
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

-- What was to be done at once, after the game's own handlers
local function Settle()
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
end

UIParent, GameTooltip = Widget(), Widget()
STANDARD_TEXT_FONT = "font"
SlashCmdList = {}
function wipe(t) for key in pairs(t) do t[key] = nil end return t end
function GetLocale() return "enUS" end
function GetTime() return now end
function time() return now end
function CreateColor(...) return { ... } end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() end }
C_AddOns = { IsAddOnLoaded = function(name) return installed[name] or false end }
function IsInInstance() return false, nil end
function InCombatLockdown() return false end
function UnitName(unit) return unit == "player" and "Mark" or "Thandrel" end
function UnitExists() return true end
function UnitIsPlayer() return true end
function UnitIsUnit(a, b) return a == b end
function UnitGUID(unit) return unit end
function UnitLevel() return 60 end
function UnitClass() return "Mage", "MAGE" end
function UnitCanAttack() return true end
function UnitFactionGroup(unit) return unit == "player" and "Horde" or "Alliance" end
C_NamePlate = { GetNamePlateForUnit = function() return plate end }

--------------------------------------------------------------------------------------
-- Nameplates, built as each addon builds them
--------------------------------------------------------------------------------------

-- The game's own: its bar, and over it the name
local function Own()
    local own = Widget()
    own.UnitFrame = Widget()
    own.UnitFrame.showOnlyName = false
    own.UnitFrame.HealthBarsContainer, own.UnitFrame.name = Widget(), Widget()
    own.UnitFrame.name.text = "Thandrel"
    own.children = { own.UnitFrame }
    function own.GetChildren(self) return unpack(self.children) end
    return own
end

-- What another addon puts in its place, with the bar and the name of it
local ADDONS = {}
function ADDONS.ElvUI(own)
    own.unitFrame = Widget()
    own.unitFrame.Health, own.unitFrame.Name = Widget(), Widget()
    table.insert(own.children, own.unitFrame)
    return own.unitFrame.Health, own.unitFrame.Name, own.unitFrame
end
function ADDONS.Plater(own)
    own.unitFrame = Widget()
    own.unitFrame.healthBar, own.unitFrame.unitName, own.unitFrame.ActorNameSpecial = Widget(), Widget(), Widget()
    own.unitFrame.ActorNameSpecial.shown = false
    table.insert(own.children, own.unitFrame)
    return own.unitFrame.healthBar, own.unitFrame.unitName, own.unitFrame
end
function ADDONS.EllesmereUI(own)
    local theirs = Widget()
    theirs.health, theirs.name, theirs.nameplate = Widget(), Widget(), own
    table.insert(own.children, theirs)
    return theirs.health, theirs.name, theirs
end
function ADDONS.Platynator(own)
    local theirs, cast, bar, name = Widget(), Widget(), Widget(), Widget()
    cast.kind, cast.details = "bars", { kind = "cast" }
    bar.kind, bar.details = "bars", { kind = "health" }
    name.kind, name.details, name.text = "texts", { kind = "creatureName" }, Widget()
    theirs.widgets = { cast, bar, name }
    table.insert(own.children, theirs)
    return bar, name.text, theirs
end

--------------------------------------------------------------------------------------
-- The addon
--------------------------------------------------------------------------------------

local ns, opt
local ROW                      -- the games of the player on the screen: { played, won }

-- The addon as after a /reload, with this style set and the player known. The place is the
-- one the style had when both were one setting: it is not among what was saved.
local function Start(style, ...)
    now, timers, frames, installed, plate = 1000, {}, {}, {}, nil
    for _, name in ipairs({ ... }) do installed[name] = true end
    ROW = { 57, 38 }
    BGWinRateDB = { platesDone = true, options = { style = style },
        players = { thandrel = { at = now, total = ROW, maps = {} } } }
    ns = {}
    for _, file in ipairs({ "Locales/Locales.lua", "BGWinRate.lua" }) do assert(loadfile(file))("BGWinRate", ns) end
    Fire("ADDON_LOADED", "BGWinRate")
    opt = BGWinRateDB.options
end

-- The player's nameplate comes to the screen. Returns the rate and the games on it.
local function Show(own)
    plate = own
    Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    Settle()
    local rate = ns.Visible.nameplate1.text
    return rate, ns.TagGames(rate)
end

-- A sample drawn as the settings draw it: the frame it is on, the rate and the games
local function Sample(style, pair)
    opt.style = style
    local on = Widget()
    local rate = ns.Tag(on)
    ns.DrawTag(rate, pair or { 57, 38 })
    return on, rate, ns.TagGames(rate)
end

-- The pictures of a sample that are seen, its two texts left out
local function Pictures(on)
    local seen = {}
    for _, piece in ipairs(on.made) do
        if piece.shown and not rawget(piece, "font") then seen[#seen + 1] = piece end
    end
    return seen
end

-- How a picture looks and where it is, in one line. A width between two points is no more
-- than a leftover, and so is a height.
local function Told(on, piece)
    local names = {}
    for i, other in ipairs(on.made) do names[other] = "#" .. i end
    local points, sides = {}, {}
    for point, p in pairs(piece.points) do
        points[#points + 1] = ("%s>%s.%s %s %s"):format(point, names[p.to] or "?", tostring(p.there), tostring(p.x), tostring(p.y))
        for _, side in ipairs({ "LEFT", "RIGHT", "TOP", "BOTTOM" }) do
            if point:find(side) then sides[side] = true end
        end
    end
    table.sort(points)
    local tint = rawget(piece, "tint")
    return ("%s tint %s %sx%s %s"):format(tostring(piece.texture), tint and table.concat(tint, " ") or "-",
        sides.LEFT and sides.RIGHT and "*" or tostring(piece.width), sides.TOP and sides.BOTTOM and "*" or tostring(piece.height),
        table.concat(points, ", "))
end

local function Look(on)
    local lines = {}
    for i, piece in ipairs(on.made) do
        if piece.shown and not rawget(piece, "font") then lines[#lines + 1] = i .. " " .. Told(on, piece) end
    end
    return table.concat(lines, "\n")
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

local NEW = { "elvui", "ellesmere", "plater", "platynator" }

--------------------------------------------------------------------------------------
-- Where it stands
--------------------------------------------------------------------------------------

test("on the game's own nameplate a look of an addon stands at the left end of the health bar", function()
    for _, style in ipairs(NEW) do
        Start(style)
        local own = Own()
        local rate, games = Show(own)
        eq(games.points.RIGHT.to, own.UnitFrame.HealthBarsContainer)
        eq(games.points.RIGHT.there, "LEFT")
        eq(games.points.RIGHT.x < 0, true)
        eq(rate.points.RIGHT.to, games)
    end
end)

test("where an addon draws the nameplate it stands at the health bar of that", function()
    for name, build in pairs(ADDONS) do
        for _, style in ipairs({ "slab", "elvui", "ellesmere", "plater", "platynator" }) do
            Start(style)
            local own = Own()
            local bar = build(own)
            local _, games = Show(own)
            if games.points.RIGHT == nil or games.points.RIGHT.to ~= bar then error(name .. ", " .. style .. ": not at its bar") end
        end
    end
end)

test("and a style that stands beside the name is beside the name of that", function()
    for name, build in pairs(ADDONS) do
        for _, style in ipairs({ "tag", "plain", "capsule" }) do
            Start(style)
            local own = Own()
            local _, theirs = build(own)
            local rate = Show(own)
            if rate.points.LEFT == nil or rate.points.LEFT.to ~= theirs then error(name .. ", " .. style .. ": not beside its name") end
        end
    end
end)

-- A friend by name alone, as ElvUI and Plater show them when told to
test("without a health bar it stands beside the name", function()
    for _, style in ipairs({ "slab", "elvui", "ellesmere", "plater", "platynator" }) do
        Start(style)
        local own = Own()
        local bar, name = ADDONS.ElvUI(own)
        bar.shown = false
        eq((Show(own)).points.LEFT.to, name)

        Start(style)
        own = Own()
        own.UnitFrame.showOnlyName = true
        eq((Show(own)).points.LEFT.to, own.UnitFrame.name)
    end
end)

test("Plater's name without a bar is another text of its", function()
    Start("plater")
    local own = Own()
    local bar, name, theirs = ADDONS.Plater(own)
    bar.shown, name.shown, theirs.ActorNameSpecial.shown = false, false, true
    eq((Show(own)).points.LEFT.to, theirs.ActorNameSpecial)
end)

-- A nameplate the addon leaves to the game: its frame is there from before, and is hidden
test("a hidden nameplate of an addon does not count", function()
    for name, build in pairs(ADDONS) do
        Start("elvui")
        local own = Own()
        local _, _, theirs = build(own)
        theirs.shown = false
        local _, games = Show(own)
        if games.points.RIGHT.to ~= own.UnitFrame.HealthBarsContainer then error(name .. ": not at the game's own bar") end
    end
end)

test("a nameplate that does not let itself be looked into is taken as the game's own", function()
    Start("elvui")
    local own = Own()
    function own.GetChildren() error("forbidden") end
    local _, games = Show(own)
    eq(games.points.RIGHT.to, own.UnitFrame.HealthBarsContainer)
end)

test("the place set in the settings moves it", function()
    Start("elvui")
    local _, games = Show(Own())
    local x = games.points.RIGHT.x
    opt.x, opt.y = 7, -3
    ns.RefreshAll()
    eq(games.points.RIGHT.x, x + 7)
    eq(games.points.RIGHT.y, -3)
end)

-- How far the pictures reach out at one side ("LEFT" or "RIGHT") of a text: those laid to it,
-- and those laid to that end of another
local function Holder(text)
    for _, frame in ipairs(frames) do
        for _, piece in ipairs(frame.made) do
            if piece == text then return frame end
        end
    end
end

local function Reach(text, side)
    local holder = Holder(text)
    local other = side == "LEFT" and "RIGHT" or "LEFT"
    local function Of(piece)
        local p = piece.points[side]
        if p and p.there == side then return p.to == text and (side == "LEFT" and -p.x or p.x) or nil end
        for _, at in ipairs({ "", "TOP" }) do
            p = piece.points[at .. other]
            if p and p.there == at .. side then
                local from = Of(p.to)
                return from and from + piece.width
            end
        end
    end
    local most = 0
    for _, piece in ipairs(Pictures(holder)) do most = math.max(most, Of(piece) or 0) end
    return most
end

-- A nameplate with the level beside the bar, as the game has it
local function WithLevel()
    local own = Own()
    own.UnitFrame.PlayerLevelDiffFrame = Widget()
    return own
end

test("every look stands at every place, with room beside it, however large it is", function()
    Start("slab")
    local own = WithLevel()
    local unit = own.UnitFrame
    local rate, games = Show(own)
    local half = unit.name:GetStringWidth() / 2
    for _, style in ipairs(ns.STYLES) do
        for place, at in pairs({
            barLeft = { "LEFT", unit.HealthBarsContainer, "LEFT", 4 },
            barRight = { "RIGHT", unit.PlayerLevelDiffFrame, "RIGHT", 4 },
            nameLeft = { "LEFT", unit.name, "CENTER", half + 5 },
            nameRight = { "RIGHT", unit.name, "CENTER", half + 5 },
        }) do
            opt.style, opt.place = style, place
            for size = 7, 20 do
                opt.size = size
                ns.RefreshAll()
                local why = ("%s, %s at %d: "):format(style, place, size)
                -- The end that is turned to the bar or the name, and the text there
                local near, text = "LEFT", rate
                if at[1] == "LEFT" then near, text = "RIGHT", games end
                local p = text.points[near]
                if not p or p.to ~= at[2] or p.there ~= at[3] then error(why .. "not there") end
                local room = math.abs(p.x) - Reach(text, near)
                -- A text alone has its outline
                local want = at[4] + (style == "plain" and 1 or 0)
                if math.abs(room - want) > 0.01 then error(why .. ("%.1f, wanted %.1f"):format(room, want)) end
                if (p.x < 0) ~= (at[1] == "LEFT") then error(why .. "on the other side") end
            end
        end
    end
end)

test("beside the name a shape stands no lower than the name does, however large it is", function()
    Start("slab")
    local own = WithLevel()
    function own.UnitFrame.name.GetStringHeight() return 14 end
    local rate = Show(own)
    opt.place = "nameRight"
    for _, style in ipairs(ns.STYLES) do
        opt.style = style
        for size = 7, 20 do
            opt.size = size
            ns.RefreshAll()
            -- The ground, and the edge over and under it
            local ground, edge = 0, 0
            for _, piece in ipairs(Pictures(Holder(rate))) do
                if piece.points.BOTTOMLEFT and piece.points.BOTTOMLEFT.there == "TOPLEFT" then
                    edge = piece.height
                elseif piece.points.LEFT then
                    ground = math.max(ground, piece.height)
                end
            end
            local y, foot = rate.points.LEFT.y, (ground + 2 * edge) / 2
            if style == "plain" then
                -- The digits, seven tenths of the letters' size; on the line of the name while they fit
                if size <= 10 then eq(y, 0) end
                if 0.7 * (size + 2) / 2 - y > 14 / 2 then error(("plain at %d: lifted by %.1f"):format(size, y)) end
            elseif y < 2 or foot - y > 14 / 2 - 1 + 0.01 then
                error(("%s at %d: %.1f high, lifted by %.1f"):format(style, size, 2 * foot, y))
            end
        end
    end
end)

test("there are four places, and another look does not change the place", function()
    Start("slab")
    eq(table.concat(ns.PLACES, " "), "barLeft barRight nameLeft nameRight")
    Show(Own())
    for _, place in ipairs(ns.PLACES) do
        opt.place = place
        for _, style in ipairs(ns.STYLES) do
            opt.style = style
            ns.RefreshAll()
            eq(opt.place, place)
        end
    end
end)

test("who had the look before keeps the place it had", function()
    for style, place in pairs({ slab = "barLeft", elvui = "barLeft", ellesmere = "barLeft", plater = "barLeft",
        platynator = "barLeft", tag = "nameRight", plain = "nameRight", capsule = "nameRight" }) do
        Start(style)
        eq(opt.place, place)
    end
    Start(nil)
    eq(opt.style, "slab")
    eq(opt.place, "barLeft")
end)

test("a place that was chosen is kept", function()
    Start("tag")
    opt.place = "barRight"
    ns, frames = {}, {}
    for _, file in ipairs({ "Locales/Locales.lua", "BGWinRate.lua" }) do assert(loadfile(file))("BGWinRate", ns) end
    Fire("ADDON_LOADED", "BGWinRate")
    eq(BGWinRateDB.options.place, "barRight")
end)

test("to the right of the bar it stands past the level, where one is shown", function()
    Start("elvui")
    local own = WithLevel()
    local rate = Show(own)
    opt.place = "barRight"
    ns.RefreshAll()
    eq(rate.points.LEFT.to, own.UnitFrame.PlayerLevelDiffFrame)
    own.UnitFrame.PlayerLevelDiffFrame.shown = false
    ns.RefreshAll()
    eq(rate.points.LEFT.to, own.UnitFrame.HealthBarsContainer)
    for name, build in pairs(ADDONS) do
        Start("elvui")
        opt.place = "barRight"
        own = WithLevel()
        local bar = build(own)
        if (Show(own)).points.LEFT.to ~= bar then error(name .. ": not at its bar") end
    end
end)

test("without a bar a place at the bar is the one to the right of the name", function()
    for place, side in pairs({ barLeft = "LEFT", barRight = "LEFT", nameLeft = "RIGHT", nameRight = "LEFT" }) do
        Start("tag")
        opt.place = place
        local own = Own()
        own.UnitFrame.showOnlyName = true
        local rate, games = Show(own)
        local p = (side == "LEFT" and rate or games).points[side]
        eq(p and p.to, own.UnitFrame.name)
        eq(p.y, 0)          -- lifted only where a bar is under it
    end
end)

test("without a name, or with the name in the bar, it stands at that side of the bar", function()
    for _, inside in ipairs({ false, true }) do
        for place, side in pairs({ nameLeft = "LEFT", nameRight = "RIGHT" }) do
            Start("tag")
            opt.place = place
            local own = Own()
            if inside then
                NamePlateConstants = { NAME_ANCHOR_STYLES = { InsideHealthBar = 1 } }
                NamePlateSetupOptions = { unitNameAnchorStyle = 1 }
            else
                own.UnitFrame.name = nil
                own.UnitFrame = { HealthBarsContainer = own.UnitFrame.HealthBarsContainer, showOnlyName = false }
            end
            local rate, games = Show(own)
            NamePlateConstants, NamePlateSetupOptions = nil, nil
            local p = side == "LEFT" and games.points.RIGHT or rate.points.LEFT
            eq(p and p.to, own.UnitFrame.HealthBarsContainer)
            eq(p.there, side)
        end
    end
end)

test("without the number of games no room is left for it", function()
    Start("elvui")
    local rate, games = Show(Own())
    eq(rate.points.RIGHT.x, -4)
    opt.games = false
    ns.RefreshAll()
    eq(rate.points.RIGHT.x, 0)
end)

--------------------------------------------------------------------------------------
-- What it looks like
--------------------------------------------------------------------------------------

test("ElvUI: a dark ground let through a little, a black edge, and the number in the colour", function()
    Start("elvui")
    local on, rate = Sample("elvui")
    eq(#Pictures(on), 5)
    eq(rate.text, "|cff5fe36a67%|r")
    eq(rate.flags, "OUTLINE")
end)

test("EllesmereUI: a white number over a line as long as the rate is high", function()
    Start("ellesmere")
    local function Line(pair)
        local on, rate, games = Sample("ellesmere", pair)
        eq(rate.text:find("|c", 1, true), nil)
        eq(rate.flags, "")
        eq(#Pictures(on), 6)
        for _, piece in ipairs(Pictures(on)) do
            if piece.height == 2 then return piece.width / (rate:GetStringWidth() + games:GetStringWidth() + 14) end
        end
    end
    eq(Line({ 100, 50 }), 0.5)
    eq(Line({ 100, 75 }), 0.75)
    eq(Line({ 100, 0 }) > 0, true)          -- a width of nothing the game takes for none set
end)

test("Plater: a white number beside a strip in the colour", function()
    Start("plater")
    local on, rate = Sample("plater")
    eq(rate.text, "67%")
    eq(rate.flags, "OUTLINE")
    local strips = 0
    for _, piece in ipairs(Pictures(on)) do
        if piece.width == 3 and math.abs(piece.tint[2] - 0xe3 / 255) < 0.001 then strips = strips + 1 end
    end
    eq(strips, 1)
end)

test("Platynator: the whole ground in the colour, darker below, in a thick edge", function()
    Start("platynator")
    local on, rate = Sample("platynator")
    eq(rate.text, "67%")
    local thick, shades = 0, 0
    for _, piece in ipairs(Pictures(on)) do
        if piece.width == 2 or piece.height == 2 then thick = thick + 1 end
        if rawget(piece, "gradient") then shades = shades + 1 end
    end
    eq(thick, 4)
    eq(shades, 1)
end)

test("a text without a rate has no ground in any look", function()
    Start("slab")
    for _, style in ipairs(ns.STYLES) do
        opt.style = style
        BGWinRateDB.players.thandrel = nil
        local own = Own()
        local rate = Show(own)
        eq(rate.text, "|cff808080...|r")
        for _, frame in ipairs(frames) do eq(#Pictures(frame), 0) end
    end
end)

test("from any look to any other nothing of the first is left", function()
    Start("slab")
    for _, first in ipairs(ns.STYLES) do
        for _, second in ipairs(ns.STYLES) do
            local fresh = Sample(second)
            local on, rate = Sample(first)
            opt.style = second
            ns.DrawTag(rate, { 57, 38 })
            if Look(on) ~= Look(fresh) then error(("%s, then %s:\n%s\nwanted\n%s"):format(first, second, Look(on), Look(fresh))) end
        end
    end
end)

--------------------------------------------------------------------------------------
-- Letters
--------------------------------------------------------------------------------------

test("the number is in the addon's own letters where the addon runs", function()
    for style, addon in pairs({ elvui = "ElvUI", ellesmere = "EllesmereUI", platynator = "Platynator" }) do
        Start(style, addon)
        local _, rate, games = Sample(style)
        eq(rate.font:find("Interface\\AddOns\\" .. addon .. "\\", 1, true), 1)
        eq(games.font, rate.font)
        Start(style)
        _, rate = Sample(style)
        eq(rate.font:find(addon, 1, true), nil)
    end
end)

test("letters that are not found are replaced by the game's own", function()
    Start("elvui", "ElvUI")
    local on = Widget()
    local rate = ns.Tag(on)
    function rate.SetFont(self, file)
        if file ~= STANDARD_TEXT_FONT then return false end
        self.font = file
        return true
    end
    opt.style = "elvui"
    ns.DrawTag(rate, { 57, 38 })
    eq(rate.font, STANDARD_TEXT_FONT)
end)

--------------------------------------------------------------------------------------
-- In the settings
--------------------------------------------------------------------------------------

test("every look has a name in the settings, and the sample there stands as on a nameplate", function()
    Start("slab")
    eq(#ns.STYLES, 8)
    for _, file in ipairs({ "Theme.lua", "Pages.lua" }) do assert(loadfile(file))("BGWinRate", ns) end
    local widgets, page = {}, Widget()
    local kit = { width = 720, opt = opt, Changed = function() end }
    function kit.Add(widget)
        widgets[#widgets + 1] = widget
        return widget
    end
    for _, p in ipairs(ns.Pages) do
        if p.name == "Nameplate" then p.Build(page, kit) end
    end
    for _, style in ipairs(ns.STYLES) do
        for _, place in ipairs(ns.PLACES) do
            opt.style, opt.place = style, place
            for _, widget in ipairs(widgets) do widget.Sync() end
        end
    end
    local seen = {}
    for _, widget in ipairs(widgets) do
        for _, item in ipairs(rawget(widget, "items") or {}) do
            eq(type(item.text.text), "string")
            eq(seen[item.text.text], nil)
            seen[item.text.text] = true
        end
    end
    for _, name in ipairs({ "ElvUI", "EllesmereUI", "Plater", "Platynator" }) do eq(seen[name], true) end
end)

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
