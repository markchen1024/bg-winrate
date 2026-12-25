-- Quick callouts in Warsong Gulch: one key tells the team where a flag carrier is.
--
-- A pad under the team line has both bases on it, laid out as the map is: the Alliance's
-- at the top, the Horde's at the bottom, the middle between them. Both have a tunnel, a
-- ramp, a graveyard, a roof and a flag room, and each of these is a button that wears the
-- colour of its faction. A click tells where their carrier is, a right click where ours
-- goes, and the words say whose the place is. Four more buttons say a whole phrase. Who
-- carries is known from Marks.lua, so the words name them.
--
-- A place can have a key, the same for both bases: the key tells where their carrier is,
-- the key with Shift where ours goes. The keys speak of one base at a time. That base is
-- marked at its name, and the keys are written on its places; a click on the name of the
-- other base, or the key of the switch, goes to it.
--
-- From the start of a match to its end the game takes no chat message from an addon. So
-- the addon sends none. Every button of the pad is one of the game's own kind that runs
-- a macro, "/i" and the words, and the game sends them as it does for a macro of the
-- player's. What such a button does can be changed only out of a fight. So the words are
-- laid on the buttons beforehand. The key of a place clicks a button that is not seen,
-- which has the words of both bases; a snippet the game runs itself gives it those of the
-- other base. Out of a fight the words are laid on again every second, with the names of
-- who carries. As a fight begins the names are taken off: the carrier may be another
-- before it ends.
--
-- For the same reason nothing of the pad is made, moved, shown or hidden in a fight: it
-- waits for the end. And the pad is tied to the screen, not to the team line, which
-- could not be moved in a fight either if the pad hung on it.
--
-- The keys are set in the settings and are bound while we are in Warsong Gulch only,
-- over whatever they do elsewhere.
--
-- What goes to the chat has a language of its own, set there too: on an American server
-- the team reads English, whatever the client is written in. The buttons keep the
-- client's. So a text that is sent is taken from S, and any other from L.
--
-- Outside a battleground the pad can be tried: a button on the Callouts page of the
-- settings, or /bgwr say test, puts it on the screen with its keys and with the names
-- of a sample match. Nothing is sent then; the pad shows what would be. The sample on
-- the settings page is of the addon's own buttons and never sends.
--
-- /bgwr say        what the callouts find here, to look at
-- /bgwr say test   the pad on the screen wherever we are, or off it again

local _, ns = ...
local L = ns.L
local T = ns.Theme
local C = T.color

local SHOWN = 3                -- seconds the pad shows what was said
local LINE = 255               -- bytes the game takes in one line of a macro
local SLASH = SLASH_INSTANCE_CHAT1 or "/i"     -- how a macro writes to the battleground

local PLACES = { L["Tunnel"], L["Ramp"], L["GY"], L["Roof"], L["FR"], L["Mid"] }
local WHERE = { "tunnel", "ramp", "GY", "roof", "FR", "mid" }      -- as they stand in a sentence, to be taken from S
local MID = 6                  -- the one place that is of neither base
local PHRASES = { L["Healers"], L["FC help"], L["Kill EFC"], L["Need D"] }
local BUTTONS = #PLACES + #PHRASES        -- a button and a key each: the places, then the phrases
local SWITCH = BUTTONS + 1                -- and a key that goes from one base to the other
local SLOTS = SWITCH
ns.CALLOUT_SLOTS, ns.CALLOUT_SWITCH = SLOTS, SWITCH

local opt
local pads = {}                -- the pad on the screen and the one in the settings
local pad                      -- of them, the one on the screen: its buttons are the game's
local broken = false           -- the game did not let that pad be made: said once
local trying = false           -- the settings show the keys: they work there, to be tried
local testing = false          -- the pad is tried on the screen, wherever we are
local side = "ours"            -- the base the keys of the places speak of now: "ours" or "theirs"
local seen = 0                 -- clicks and keys on the pad the game told of, for /bgwr say
local doing                    -- what the game was asked for last: "pad" or "keys"
local binder = CreateFrame("Frame")
local boundAs = ""             -- the keys bound now, as one text; nil when not known
local refused = false          -- the game lets this addon set nothing of the pad: said once

-- Who carries and who heals while the pad is tried, for words as long as those of a match
local SAMPLE = {
    theirs = { name = "Tunnelrat", class = "DRUID" }, ours = { name = "Bannerman", class = "WARRIOR" },
    healers = { { name = "Holybolt", class = "PRIEST" }, { name = "Tidecaller", class = "SHAMAN" } },
}

-- The language of what is sent: the one chosen, or the one that fits the server
function ns.CalloutTongue()
    local chosen = opt and opt.calloutTongue
    for _, code in ipairs(ns.TONGUES) do
        if code == chosen then return code end
    end
    return ns.HomeTongue()
end

-- S["English text"] is the text in that language
local S = setmetatable({}, { __index = function(_, key) return ns.Speech(ns.CalloutTongue(), key) end })

function ns.CalloutName(slot)
    return PLACES[slot] or PHRASES[slot - #PLACES] or slot == SWITCH and L["Switch base"] or nil
end

local function Key(slot)
    return opt["calloutKey" .. slot] or ""
end

local function InGulch()
    return ns.InBattleground() and ns.Plain((select(8, GetInstanceInfo()))) == ns.MapID("Warsong Gulch")
end

-- Are words sent now? Elsewhere they are only shown
local function Live()
    return opt ~= nil and opt.callouts and ns.IsEnabled() and InGulch() or false
end

-- Is the pad tried where there is no match to speak of? Then the sample stands for one
local function Sample()
    return testing and not InGulch()
end

local SIDE = { Horde = C.red, Alliance = C.blue }
local BANNER = { [C.red] = "Interface\\Icons\\INV_BannerPVP_01", [C.blue] = "Interface\\Icons\\INV_BannerPVP_02" }

-- The colours of the other team and of ours
local function Colours()
    local mine = SIDE[ns.Call(UnitFactionGroup, "player") or ""] or C.blue
    return mine == C.red and C.blue or C.red, mine
end

-- The two bases as they lie: the Alliance's in the north, the Horde's in the south
local BLOCKS = { "north", "south" }

-- Whose base lies there: "ours" or "theirs"
local function Base(block)
    local _, mine = Colours()
    return (mine == C.blue) == (block == "north") and "ours" or "theirs"
end

--------------------------------------------------------------------------------------
-- What is said
--------------------------------------------------------------------------------------

local function Fill(text, values)
    return (text:gsub("{(%a+)}", values))
end

-- A player as the scoreboard writes them; with the class, to find one of the other team.
-- By their key, or one of the sample as they stand in it.
local function Who(key, withClass)
    local info = type(key) == "table" and key or ns.BoardInfo(key)
    local name = info and info.name or (key:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
    local class = withClass and info and info.class and ns.ClassIn(ns.CalloutTongue(), info.class)
    return class and ("%s (%s)"):format(name, class) or name
end

-- As many of them as one line of a macro takes
local function Healers()
    local names = {}
    if Sample() then
        for _, healer in ipairs(SAMPLE.healers) do names[#names + 1] = Who(healer, true) end
    else
        for key in pairs(ns.Roster()) do
            if ns.Opponent(key) == true and ns.IsHealer(key) then names[#names + 1] = Who(key, true) end
        end
    end
    if #names == 0 then return nil, L["No enemy healer is known yet"] end
    table.sort(names)
    local text = S["Enemy healers: {list}"]
    local room = LINE - #SLASH - 1 - #Fill(text, { list = "" })
    local list = names[1]
    for i = 2, #names do
        if #list + 2 + #names[i] > room then break end
        list = list .. ", " .. names[i]
    end
    return Fill(text, { list = list })
end

-- A place as it stands in a sentence: with the base it is of, but for the middle. With no
-- base named: of the one the keys speak of.
local function Where(slot, base)
    if slot == MID then return S[WHERE[slot]] end
    return Fill((base or side) == "theirs" and S["their {place}"] or S["our {place}"], { place = S[WHERE[slot]] })
end

-- What a button says. Of a place: where their carrier is, or with `own` where ours goes.
-- Else its phrase. `plain`: nobody who carries is named. `base`: of that base, not of the
-- one chosen. nil and the reason when there is nothing to say.
function ns.CalloutText(slot, own, plain, base)
    local theirs, ours
    if plain then
        theirs, ours = nil, nil
    elseif Sample() then
        theirs, ours = SAMPLE.theirs, SAMPLE.ours
    else
        theirs, ours = ns.FlagCarriers()
    end
    local me = ours ~= nil and ours == ns.UnitKey("player")
    local place = PLACES[slot] and Where(slot, base)
    if place and own then
        if me then return Fill(S["I have the flag, going {place} - escort me"], { place = place }) end
        if ours then return Fill(S["FC {who} going {place} - escort"], { who = Who(ours), place = place }) end
        return Fill(S["Our FC going {place} - escort"], { place = place })
    elseif place then
        if theirs then return Fill(S["EFC {who}: {place}"], { who = Who(theirs, true), place = place }) end
        return Fill(S["EFC: {place}"], { place = place })
    end
    local phrase = slot - #PLACES
    if phrase == 1 then
        return Healers()
    elseif phrase == 2 then
        if me then return S["I have the flag - need help!"] end
        return ours and Fill(S["FC {who} needs help!"], { who = Who(ours) }) or S["Our FC needs help!"]
    elseif phrase == 3 then
        return theirs and Fill(S["We can cap - kill EFC {who}!"], { who = Who(theirs, true) }) or S["We can cap - kill the EFC!"]
    elseif phrase == 4 then
        return S["Need defense in our flag room"]
    end
end

--------------------------------------------------------------------------------------
-- What the pads show of it
--------------------------------------------------------------------------------------

-- `slot` and, for a place of a base, `base`: the button that said it
local function Tell(text, kind, slot, base)
    local shown = false
    for _, each in ipairs(pads) do
        each.Tell(text, kind, slot, base)
        shown = shown or each:IsVisible()
    end
    -- With no pad to read it on, what went wrong is told in chat
    if kind == "no" and not shown then ns.Say("%s", text) end
end

-- A button where nothing is sent, as on the sample of the settings: the words are shown.
-- `base`: of a place, the base it is of.
function ns.Callout(slot, own, base)
    local text, why = ns.CalloutText(slot, own, nil, base)
    if not text then return Tell(why, "no") end
    Tell((L["Not sent here: %s"]):format(text), "shown", slot, base)
end

-- The game told our addon off right after the pad or its keys were set
function ns.CalloutBlocked(what)
    -- A fight began under our hands: all of it is set again after
    if InCombatLockdown() then
        boundAs = nil
        for _, kind in ipairs(ns.NodePads or {}) do kind.Blocked() end
        return
    end
    -- Refused outside of one: said once
    if not refused then
        refused = true
        ns.Say("the game lets this addon set no callout buttons or keys (%s)", tostring(what))
    end
end

--------------------------------------------------------------------------------------
-- The words on the buttons of the pad, for the game to send
--------------------------------------------------------------------------------------

-- Written only when it changes: the game is asked for as little as can be
local function Set(frame, name, value)
    if frame:GetAttribute(name) == value then return end
    doing, ns.callingAt = "pad", GetTime()
    frame:SetAttribute(name, value)
end

-- A place of a base gets the words of that base: 1 for the left button, 2 for the right.
-- The button a key clicks gets those of both bases, and of them those of the base the keys
-- speak of are what it sends. A phrase has one line.
-- `plain` as a fight begins: nobody who carries is named then.
-- The words of a button are laid on it under these names: for the left button of the
-- mouse and for the right one. The star stands for the keys held at the click, whichever:
-- under the bare "macrotext1" the game finds nothing while Shift is held, and our keys
-- with Shift are a click of the right button with Shift held.
local LEFT, RIGHT = "*macrotext1", "*macrotext2"

local function Bake(plain)
    if not pad or InCombatLockdown() then return end
    local armed = Live() and ns.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) == true
    local function Line(slot, own, base)
        local text = armed and ns.CalloutText(slot, own, plain, base)
        return text and SLASH .. " " .. text or nil
    end
    Set(pad.switch, "side", side)
    for slot = 1, MID - 1 do
        local relay = pad.relays[slot]
        for _, base in ipairs({ "ours", "theirs" }) do
            Set(relay, base .. "1", Line(slot, false, base))
            Set(relay, base .. "2", Line(slot, true, base))
        end
        Set(relay, LEFT, relay:GetAttribute(side .. "1"))
        Set(relay, RIGHT, relay:GetAttribute(side .. "2"))
        for _, block in ipairs(BLOCKS) do
            local base = Base(block)
            Set(pad[block][slot], LEFT, relay:GetAttribute(base .. "1"))
            Set(pad[block][slot], RIGHT, relay:GetAttribute(base .. "2"))
        end
    end
    Set(pad.slots[MID], LEFT, Line(MID, false))
    Set(pad.slots[MID], RIGHT, Line(MID, true))
    for slot = MID + 1, BUTTONS do Set(pad.slots[slot], "macrotext", Line(slot)) end
    -- Whose base a name stands for, to be read by the game at a click on it
    for _, block in ipairs(BLOCKS) do Set(pad.captions[block], "base", Base(block)) end
end

-- Run by the game itself, in a fight too: the buttons the keys of the places click take
-- the words of a base. `pick`: which, as the snippet finds it.
local function Swap(pick)
    return ([[
        if down then return end
        local switch = self:GetFrameRef("switch")
        local side = %s
        if not side or side == switch:GetAttribute("side") then return end
        switch:SetAttribute("side", side)
        for slot = 1, %d do
            local place = self:GetFrameRef("place" .. slot)
            place:SetAttribute("%s", place:GetAttribute(side .. "1"))
            place:SetAttribute("%s", place:GetAttribute(side .. "2"))
        end
    ]]):format(pick, MID - 1, LEFT, RIGHT)
end
-- At the key of the switch: the other base. At a click on the name of a base: that one.
local OTHER = Swap([[switch:GetAttribute("side") == "theirs" and "ours" or "theirs"]])
local THIS = Swap([[self:GetAttribute("base")]])

--------------------------------------------------------------------------------------
-- The base the keys of the places speak of
--------------------------------------------------------------------------------------

function ns.CalloutSide() return side end

-- Every pad shows it
local function Sided(which)
    side = which == "theirs" and "theirs" or "ours"
    for _, each in ipairs(pads) do each.Side() end
end

-- From the addon: the name of a base on the settings' sample, or a match that begins. In a
-- fight only a name on the pad itself changes the base, and the key of the switch: the
-- game's own doing.
function ns.SetCalloutSide(which)
    if pad and InCombatLockdown() then return end
    Sided(which)
    Bake()
end

--------------------------------------------------------------------------------------
-- The keys
--------------------------------------------------------------------------------------

-- The same key with Shift, as the game writes it: after Alt and Ctrl. None for a key that
-- has Shift in it already.
local function Shifted(key)
    if key:find("SHIFT-", 1, true) then return nil end
    local held, last = key:match("^(.-)([^%-]+)$")
    if not last then held, last = key:match("^(.-)(%-)$") end
    return last and held .. "SHIFT-" .. last or nil
end

-- Our keys over the game's, while the callouts are of use; the game's own again after.
-- A key clicks its button of the pad: with the left button, and for a place with Shift
-- held with the right one. The key of a place of a base clicks a button that is not seen.
local function Bind()
    local want = {}
    if pad and (Live() or trying or testing) then
        for slot = 1, SLOTS do
            if Key(slot) ~= "" then want[#want + 1] = slot .. "=" .. Key(slot) end
        end
    end
    want = table.concat(want, " ")
    -- The game lets nobody touch the keys in a fight
    if want == boundAs or InCombatLockdown() then return end
    -- Written down first: should the game refuse, CalloutBlocked takes it back
    boundAs = want
    doing, ns.callingAt = "keys", GetTime()
    ClearOverrideBindings(binder)
    if want == "" then return end
    local set = {}
    for slot = 1, SLOTS do set[Key(slot)] = true end
    for slot = 1, SLOTS do
        local key = Key(slot)
        if key ~= "" then
            local name = slot == SWITCH and "BGWinRateCalloutSwitch" or "BGWinRateCallout" .. slot
            SetOverrideBindingClick(binder, true, key, name, "LeftButton")
            -- Not a key the player set for another button
            local shifted = slot <= #PLACES and Shifted(key)
            if shifted and not set[shifted] then SetOverrideBindingClick(binder, true, shifted, name, "RightButton") end
        end
    end
end

-- A key is one button's: who had it before loses it
function ns.SetCalloutKey(slot, key)
    for other = 1, SLOTS do
        if key ~= "" and Key(other) == key then opt["calloutKey" .. other] = "" end
    end
    opt["calloutKey" .. slot] = key
    ns.UpdateCallouts()
end

-- While the settings show the keys they work anywhere, to be tried
function ns.TryCallouts(on)
    trying = on and true or false
    ns.UpdateCallouts()
end

-- The pad on the screen wherever we are, with its keys, to be tried: nothing is sent
-- outside Warsong Gulch, and inside it everything is as it always is. One pad is tried at
-- a time: that of another battleground gives way.
function ns.TestCallouts(on)
    testing = on and true or false
    if testing then
        for _, kind in ipairs(ns.NodePads or {}) do
            if kind.Testing() then kind.Test(false) end
        end
    end
    ns.UpdateCallouts()
end

function ns.TestingCallouts() return testing end

-- From the settings: the words are laid on every pad anew, in a fight after it
function ns.SetCalloutTongue(code)
    opt.calloutTongue = code
    ns.UpdateCallouts()
    for _, kind in ipairs(ns.NodePads or {}) do kind.Update() end
end

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

-- From the top: the Alliance's base, the middle, the Horde's base, the phrases in one row,
-- and a foot that tells how the buttons are used or, for a moment, what was just said. As
-- wide as the team line it stands under. It has no boxes: its parts are told apart by their
-- ground, and what matters most is written largest.
local WIDTH, HEIGHT, EDGE = 380, 192, 8
local CELL_TOP, CELL_WIDTH, CELL_HEIGHT, CELL_GAP = 5, 120, 26, 2
local PHRASE_TOP, PHRASE_WIDTH, PHRASE_HEIGHT, PHRASE_GAP = 146, 88, 24, 4
local PHRASE_ROOM = PHRASE_WIDTH - 13          -- for the name of a phrase, between the edges
local KEY_ROOM = 20                            -- less this where the key stands beside it
local FOOT = 173               -- where the foot begins
local GLOW = 0.22              -- how strong the colour of a faction is behind its base
local CAPTION_ROOM = CELL_WIDTH - 59           -- for the name of a base, between its banner and the key
local OVER = 1.15              -- how many times as large a name can be written over its key
local KEPT = 0.9               -- of what a pad made smaller loses, so much its words keep
local PLAIN = 80               -- of a hundred: a pad so large or smaller is drawn plain
local TINT = 0.2               -- how much of its colour a button drawn plain has in its ground
ns.CALLOUT_HEIGHT = HEIGHT

-- Where a button stands: its column and its row, from the top left. The Alliance's base
-- lies in the north: before it, from the west, its graveyard, its tunnel and its ramp;
-- behind the tunnel the flag room, and the roof on the side of the ramp. The Horde's is the
-- same turned round. The name of a base stands in the corner its places leave.
local AT = {
    --        tunnel,   ramp,     graveyard, roof,     flag room
    north = { { 1, 1 }, { 2, 1 }, { 0, 1 }, { 2, 0 }, { 1, 0 }, name = { 0, 0 }, top = 0 },
    south = { { 1, 3 }, { 0, 3 }, { 2, 3 }, { 0, 4 }, { 1, 4 }, name = { 2, 4 }, top = 3 },
    middle = { 1, 2 },
}

-- "ALT-CTRL-F" as "A-C-F": a button has little room
local Short = T.ShortKey

-- A text wider than its room is written smaller, down to 10, and has that room and no
-- more: what is still too long ends in dots. `names`: all it comes to say, where that
-- changes: the widest of them has its room, so that only the words change after
local function Fit(text, size, room, names)
    local widest = 0
    local function Measure()
        local width = text:GetStringWidth()
        if type(width) == "number" and width > widest then widest = width end
    end
    Measure()
    for _, name in ipairs(names or {}) do
        text:SetText(name)
        Measure()
    end
    local fitted = size
    if widest > room then
        fitted = math.max(10, math.floor(size * room / widest))
        T.Font(text, fitted, true)
    end
    text:SetWidth(room)
    text:SetWordWrap(false)
    -- How large it is written, and how wide the widest of its names is so
    return fitted, widest * fitted / size
end

-- The buttons of a row written `by` times as large as they were made, or as near to it
-- as the one of them with the least room can be, and never smaller than made: a row is
-- written alike
local function Grown(row, by)
    for _, button in ipairs(row) do by = math.min(by, button.Room()) end
    by = math.max(1, by)
    for _, button in ipairs(row) do button.Grow(by) end
end

-- The look of a button of a pad, which has no box: a flat field, a band along its foot
-- where it wears a colour, a bright line there under the mouse, and for a moment after a
-- press the colour of the team that was spoken of. `shape`: where the name stands by the
-- key, "over" it, "left" of it, "lined" as left of it and over a band, or "beside" it in
-- the middle. `field`: the ground, or nil for none. `room`: what a name left of its key
-- has between the edges. `large`: how large a name beside its key is written, where not as
-- the nodes are. `names`: all the names a button comes to have, where its name left of
-- the key changes.
local function Face(button, name, shape, field, room, large, names)
    local ground = T.Solid(button, field or C.raised, "BACKGROUND", 1)
    ground:SetAllPoints(button)
    button.ground = ground
    local lit = T.Solid(button, C.gold, "BACKGROUND", 2, 0.4)
    lit:SetAllPoints(button)
    lit:Hide()
    button.lit = lit
    -- The band: of a colour from the first where the name is over the key, and a name left
    -- of its key has none
    local shade, band = shape == "over" and C.raised or nil, nil
    if shape ~= "left" then
        band = T.Solid(button, C.raised, "ARTWORK")
        band:SetHeight(2)
        band:SetPoint("BOTTOMLEFT")
        band:SetPoint("BOTTOMRIGHT")
        button.band = band
    end
    -- Under the mouse: a bright line along the foot
    local under = T.Solid(button, C.text, "ARTWORK", 1)
    under:SetHeight(1)
    under:SetPoint("BOTTOMLEFT")
    under:SetPoint("BOTTOMRIGHT")
    under:Hide()
    -- Of each text of the name: how large it was made and is written now, how wide the
    -- widest name is as made, and what it has across
    local high, across = button:GetHeight(), button:GetWidth()
    high, across = type(high) == "number" and high or 0, type(across) == "number" and across or 0
    local written, Stand = {}, nil
    local function Written(text, size, wide, room)
        written[text] = { size = size, now = size, wide = type(wide) == "number" and wide or 0, room = room }
    end

    -- The name stands by the key, and with no key alone, in all the room. These are two
    -- texts, of which one is written: what a text says can be changed in a fight, and
    -- nothing on a button of the game's kind is moved in one.
    if shape == "over" then
        local size = ns.latin and 16 or 14
        button.label = T.Text(button, size, C.text, true, "CENTER")
        button.label:SetPoint("CENTER", 0, 4)
        button.alone = T.Text(button, size, C.text, true, "CENTER")
        button.alone:SetPoint("CENTER", 0, 1)
        button.key = T.Text(button, 10, C.dim, false, "CENTER")
        button.key:SetPoint("CENTER", 0, -10)
        button.alone:SetText(name)
        local wide = button.alone:GetStringWidth()
        Written(button.label, size, wide, across - 8)
        Written(button.alone, size, wide, across - 8)
    elseif shape == "left" or shape == "lined" then
        local size = ns.latin and 13 or 12
        button.label = T.Text(button, size, C.text, true, "LEFT")
        button.alone = T.Text(button, size, C.text, true, "LEFT")
        for _, text in ipairs({ button.label, button.alone }) do
            text:SetPoint("LEFT", 7, 0)
            text:SetText(name)
            local has = text == button.label and room - KEY_ROOM or room
            local fitted, wide = Fit(text, size, has, names)
            Written(text, fitted, wide, has)
        end
        button.key = T.Text(button, 9, C.dim, false, "RIGHT")
        button.key:SetPoint("RIGHT", -6, 0)
    else
        -- Name and key as one in the middle, for a key of two letters. Where they stand is
        -- settled here, by how wide the name is
        local size = large or ns.latin and 14 or 13
        button.label = T.Text(button, size, C.text, true, "RIGHT")
        button.label:SetText(name)
        local width = button.label:GetStringWidth()
        width = type(width) == "number" and width or 0
        button.alone = T.Text(button, size, C.text, true, "CENTER")
        button.alone:SetPoint("CENTER")
        button.key = T.Text(button, 10, C.dim, false, "LEFT")
        -- `to`: how large the name is written
        function Stand(to)
            local split = (width * to / size - 17) / 2
            button.label:SetPoint("RIGHT", button, "CENTER", split, 0)
            button.key:SetPoint("LEFT", button, "CENTER", split + 5, 0)
        end
        Stand(size)
        Written(button.label, size, width, across - 8 - 17)
        Written(button.alone, size, width, across - 8)
    end
    -- The key as the pad writes it, or "" for none
    local key = ""
    function button.Key(new)
        key = new
        button.key:SetText(key)
        button.label:SetText(key ~= "" and name or "")
        button.alone:SetText(key == "" and name or "")
    end
    -- Another name, where it changes with what the button speaks of
    function button.Name(new)
        name = new
        button.Key(key)
    end
    button.Key("")
    -- How many times as large as made the name can be written at the most: by what the
    -- text that is written has across, and by how high the button is. Over a key, little
    function button.Room()
        local of = written[key ~= "" and button.label or button.alone]
        local most = shape == "over" and key ~= "" and OVER or (high - 5) / of.size
        if of.wide > 0 then most = math.min(most, of.room / of.wide) end
        return most
    end
    -- The name `by` times as large as it was made
    function button.Grow(by)
        for text, of in pairs(written) do
            local to = math.floor(of.size * by + 0.001)
            if to ~= of.now then
                of.now = to
                T.Font(text, to, true)
                if Stand and text == button.label then Stand(to) end
            end
        end
    end

    local over, flash, flashes, plain = false, nil, 0, false
    local function Paint()
        local c = over and C.raised or field
        if c and not over and plain and shade then
            -- Drawn plain, it wears its colour in its ground
            ground:SetColorTexture(c[1] + (shade[1] - c[1]) * TINT, c[2] + (shade[2] - c[2]) * TINT, c[3] + (shade[3] - c[3]) * TINT, 1)
        elseif c then
            ground:SetColorTexture(c[1], c[2], c[3], 1)
        end
        ground:SetShown(c ~= nil)
        under:SetShown(over)
        if flash then lit:SetColorTexture(flash[1], flash[2], flash[3], 0.4) end
        lit:SetShown(flash ~= nil)
        if band then
            -- And has no line along its foot, but for the moment after a press
            c = flash or not plain and shade or nil
            if c then band:SetColorTexture(c[1], c[2], c[3], 1) end
            band:SetShown(c ~= nil)
        end
    end
    -- Drawn plain or not: on a small pad the lines along the feet are too many
    function button.Plain(on)
        on = on and true or false
        if on == plain then return end
        plain = on
        Paint()
    end
    -- The colour it wears along its foot, or nil for none
    function button.Tint(color)
        shade = color
        Paint()
    end
    -- Its ground, or nil for none
    function button.Field(color)
        field = color
        Paint()
    end
    -- Is the mouse over it?
    function button.Over(on)
        over = on
        Paint()
    end
    -- Lit for a moment in the colour of the team that was spoken of
    function button.Flash(color)
        flashes = flashes + 1
        local mine = flashes
        flash = color
        Paint()
        C_Timer.After(0.4, function()
            if flashes ~= mine then return end
            flash = nil
            Paint()
        end)
    end
    Paint()
end

-- `secure`: a button of the game's own kind, which sends what Bake laid on it. Else one of
-- the addon's, which shows the words. `block`: of a place of a base, where that base lies.
local function PadButton(parent, slot, secure, block)
    local place = slot <= #PLACES
    local named = secure and "BGWinRateCallout" .. (block == "north" and "North" or block == "south" and "South" or "") .. slot
    local button = CreateFrame("Button", named or nil, parent, secure and "SecureActionButtonTemplate" or nil)
    button:SetSize(place and CELL_WIDTH or PHRASE_WIDTH, place and CELL_HEIGHT or PHRASE_HEIGHT)
    if secure then
        -- As the key or the mouse button comes up, whatever the player chose for the action bars
        button:RegisterForClicks("AnyUp")
        button:SetAttribute("useOnKeyDown", false)
        button:SetAttribute("type", "macro")
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    -- A flat field, lighter for a place than for a phrase. A place wears a colour along its
    -- foot: that of the base it is of, the middle none
    if place then
        Face(button, ns.CalloutName(slot), "beside", C.cardTop, nil, ns.latin and 15 or 14)
    else
        Face(button, ns.CalloutName(slot), "left", C.card, PHRASE_ROOM)
    end
    -- The base it is of, "ours" or "theirs": none for the middle and for a phrase
    local function Of()
        return block and Base(block) or nil
    end
    -- What the game sends for a click on it now, if it sends at all
    local function Sends(own)
        local line = secure and button:GetAttribute(place and (own and RIGHT or LEFT) or "macrotext")
        return type(line) == "string" and line:sub(#SLASH + 2) or nil
    end

    button:SetScript("OnEnter", function()
        button.Over(true)
        local theirs, ours = Colours()
        -- Under the pad, not over its other buttons
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(ns.CalloutName(slot), 1, 1, 1)
        if place then
            GameTooltip:AddLine(L["Click, or the key"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(Sends(false) or ns.CalloutText(slot, false, nil, Of()), theirs[1], theirs[2], theirs[3])
            GameTooltip:AddLine(L["Right-click, or Shift and the key"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(Sends(true) or ns.CalloutText(slot, true, nil, Of()), ours[1], ours[2], ours[3])
        else
            local text, why = ns.CalloutText(slot)
            GameTooltip:AddLine(Sends() or text or why, 1, 0.82, 0, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Key(slot) ~= "" and (L["Key: %s"]):format(Key(slot)) or L["No key yet. /bgwr options, Callouts"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        button.Over(false)
        GameTooltip:Hide()
    end)
    if secure then
        -- The click itself is the game's. After it: what was sent, or what would have been.
        button:SetScript("PostClick", function(_, which, down)
            if down then return end
            -- A place has words for the left button and for the right, and for no other
            if place and which ~= "LeftButton" and which ~= "RightButton" then return end
            seen = seen + 1
            local own = place and which == "RightButton"
            local text = Sends(own)
            if not text then return ns.Callout(slot, own, Of()) end
            Tell(text, own and "own" or "their", slot, Of())
        end)
    else
        button:SetScript("OnClick", function(_, which)
            ns.Callout(slot, place and which == "RightButton", Of())
        end)
    end
    return button
end

-- What the key of a place of a base clicks: a button of the game's kind that is not seen
-- and lies nowhere. It has the words of both bases, and sends those of the base the keys
-- speak of.
local function Relay(parent, slot)
    local button = CreateFrame("Button", "BGWinRateCallout" .. slot, parent, "SecureActionButtonTemplate")
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type", "macro")
    -- The click itself is the game's. After it: what was sent, or what would have been.
    button:SetScript("PostClick", function(_, which, down)
        if down or which ~= "LeftButton" and which ~= "RightButton" then return end
        seen = seen + 1
        local own = which == "RightButton"
        local line = button:GetAttribute(own and RIGHT or LEFT)
        if type(line) ~= "string" then return ns.Callout(slot, own, side) end
        Tell(line:sub(#SLASH + 2), own and "own" or "their", slot, side)
    end)
    return button
end

-- What the key of the switch clicks: not seen either. The game itself gives the buttons of
-- the keys the words of the other base, and tells of the base it wrote on the switch.
local function Switch(parent)
    local button = CreateFrame("Button", "BGWinRateCalloutSwitch", parent, "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    button:SetFrameRef("switch", button)
    -- The game runs OTHER before the click, which of itself does nothing
    SecureHandlerWrapScript(button, "OnClick", button, OTHER)
    button:HookScript("OnAttributeChanged", function(_, name, value)
        if name == "side" and value ~= side then Sided(value) end
    end)
    return button
end

-- The name of a base, in the corner its places leave: the banner of its faction, and whose
-- it is, "Ours" or "Theirs". The keys of the places speak of one base at a time: while a
-- key could, that base is marked as a node chosen is, with gold along its foot and the key
-- of the switch by its name. A click on the name of a base makes the keys speak of it.
-- `secure`: on the pad, where the game itself changes the buttons with it.
local function CaptionButton(parent, block, secure)
    local north = block == "north"
    local color = north and C.blue or C.red
    local button = CreateFrame("Button", secure and "BGWinRateCallout" .. (north and "North" or "South") or nil, parent,
        secure and "SecureActionButtonTemplate,SecureHandlerBaseTemplate" or nil)
    button:SetSize(CELL_WIDTH, CELL_HEIGHT)
    if secure then
        button:RegisterForClicks("AnyUp")
        button:SetAttribute("useOnKeyDown", false)
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    local ground = T.Solid(button, C.lift, "BACKGROUND", 1)
    ground:SetAllPoints(button)
    ground:Hide()
    button.mark = T.Solid(button, C.gold, "ARTWORK")
    button.mark:SetHeight(2)
    button.mark:SetPoint("BOTTOMLEFT")
    button.mark:SetPoint("BOTTOMRIGHT")
    button.mark:Hide()
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(16, 16)
    button.icon:SetTexture(BANNER[color])
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.label = T.Text(button, 13, C.text, true, north and "LEFT" or "RIGHT")
    button.key = T.Text(button, 10, C.dim, false, north and "LEFT" or "RIGHT")
    -- From the edge of the pad inwards: the banner, the name, the key
    if north then
        button.icon:SetPoint("LEFT", 7, 0)
        button.label:SetPoint("LEFT", button.icon, "RIGHT", 6, 0)
        button.key:SetPoint("LEFT", button.label, "RIGHT", 6, -1)
    else
        button.icon:SetPoint("RIGHT", -7, 0)
        button.label:SetPoint("RIGHT", button.icon, "LEFT", -6, 0)
        button.key:SetPoint("RIGHT", button.label, "LEFT", -6, -1)
    end
    -- How wide the longer of its two names is as made; and the name written larger, as
    -- that of a place is
    local wide, now = 0, 13
    for _, name in ipairs({ L["Theirs"], L["Ours"] }) do
        button.label:SetText(name)
        local width = button.label:GetStringWidth()
        if type(width) == "number" and width > wide then wide = width end
    end
    button.label:SetText("")
    function button.Room()
        local most = (CELL_HEIGHT - 5) / 13
        if wide > 0 then most = math.min(most, CAPTION_ROOM / wide) end
        return most
    end
    function button.Grow(by)
        local to = math.floor(13 * by + 0.001)
        if to == now then return end
        now = to
        T.Font(button.label, to, true)
    end

    local over, marked, whose = false, false, "ours"
    local function Paint()
        local c = over and C.raised or marked and C.lift or nil
        if c then ground:SetColorTexture(c[1], c[2], c[3], 1) end
        ground:SetShown(c ~= nil)
    end
    local function Tip()
        -- Under the pad, as that of the other buttons
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(whose == "theirs" and L["Their base"] or L["Our base"], color[1], color[2], color[3])
        GameTooltip:AddLine(L["The keys speak of one base at a time, the one marked. Click to mark this one."], 1, 0.82, 0, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Key(SWITCH) ~= "" and (L["Key: %s"]):format(Key(SWITCH)) or L["No key yet. /bgwr options, Callouts"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end
    -- base: whose the base here is. chosen: the keys speak of it, and there is a key that
    -- could. faint: they speak of the other. key: that of the switch, as the pad writes it.
    function button.Mark(base, chosen, faint, key)
        whose, marked = base, chosen
        button.label:SetText(base == "theirs" and L["Theirs"] or L["Ours"])
        button.label:SetTextColor(unpack(faint and C.dim or C.text))
        button.key:SetText(chosen and key or "")
        button.mark:SetShown(chosen)
        Paint()
    end
    button:SetScript("OnEnter", function()
        over = true
        Paint()
        Tip()
    end)
    button:SetScript("OnLeave", function()
        over = false
        Paint()
        GameTooltip:Hide()
    end)
    if secure then
        -- The game runs THIS before the click, which of itself does nothing
        SecureHandlerWrapScript(button, "OnClick", button, THIS)
    else
        button:SetScript("OnClick", function()
            ns.SetCalloutSide(whose)
        end)
    end
    return button
end

-- The foot of a pad, under a hairline `top` down from its head: how the buttons are used,
-- as `Hint` tells, and for a moment what was just said
local function Foot(pad, top, height, Hint)
    local rule = T.Solid(pad, C.line, "BORDER", 1)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 1, -top)
    rule:SetPoint("TOPRIGHT", -1, -top)
    -- A name may have any letter, and what is sent be in any language
    local strip = T.Text(pad, 11, C.dim, false, "CENTER", STANDARD_TEXT_FONT)
    strip:SetPoint("CENTER", pad, "BOTTOM", 0, (height - top) / 2)
    strip:SetWidth(WIDTH - 12)
    strip:SetWordWrap(false)
    strip:SetText(Hint())
    local foot = { strip = strip }
    pad.footHeight = height - top
    local quiet, told = true, 0    -- quiet: the strip shows the hint, not what was said
    function foot.Tell(text, color)
        told = told + 1
        local mine = told
        quiet = false
        strip:SetText(text)
        strip:SetTextColor(unpack(color))
        C_Timer.After(SHOWN, function()
            if told ~= mine then return end
            quiet = true
            strip:SetText(Hint())
            strip:SetTextColor(unpack(C.dim))
        end)
    end
    function foot.Sync()
        if quiet then strip:SetText(Hint()) end
    end
    return foot
end

-- A pad of its own each time: the one on the screen, of the game's buttons (`secure`), and
-- a sample for the settings
function ns.CalloutPad(parent, name, secure)
    local new = T.Panel(parent, name, WIDTH, HEIGHT)
    -- slots: the middle and the phrases, by their number. north, south: the five places of
    -- the base that lies there. captions: the names of the two bases.
    new.slots, new.captions = {}, {}
    local step = CELL_HEIGHT + CELL_GAP
    local function Stand(button, at)
        button:SetPoint("TOPLEFT", EDGE + at[1] * (CELL_WIDTH + CELL_GAP), -(CELL_TOP + at[2] * step))
    end
    for _, block in ipairs(BLOCKS) do
        local north = block == "north"
        local color = north and C.blue or C.red
        -- Behind a base the colour of its faction, from the side its name stands at
        local glow = T.Gradient(new, "BACKGROUND", -4, "HORIZONTAL", color, north and GLOW or 0, color, north and 0 or GLOW)
        glow:SetSize(WIDTH - 2, 2 * step + 4)
        glow:SetPoint("TOPLEFT", 1, -(CELL_TOP + AT[block].top * step - 3))
        new[block] = {}
        for slot = 1, MID - 1 do
            local button = PadButton(new, slot, secure, block)
            Stand(button, AT[block][slot])
            button.Tint(color)
            new[block][slot] = button
        end
        new.captions[block] = CaptionButton(new, block, secure)
        Stand(new.captions[block], AT[block].name)
    end
    new.slots[MID] = PadButton(new, MID, secure)
    Stand(new.slots[MID], AT.middle)
    for slot = MID + 1, BUTTONS do
        local button = PadButton(new, slot, secure)
        button:SetPoint("TOPLEFT", EDGE + (slot - MID - 1) * (PHRASE_WIDTH + PHRASE_GAP), -PHRASE_TOP)
        new.slots[slot] = button
    end
    if secure then
        -- What the keys click, and what the game is to find at a click on a name: the switch,
        -- and the buttons of the keys of the places
        new.switch, new.relays = Switch(new), {}
        for slot = 1, MID - 1 do new.relays[slot] = Relay(new, slot) end
        for _, button in ipairs({ new.switch, new.captions.north, new.captions.south }) do
            if button ~= new.switch then button:SetFrameRef("switch", new.switch) end
            for slot = 1, MID - 1 do button:SetFrameRef("place" .. slot, new.relays[slot]) end
        end
    end
    -- The places of our base or of theirs, and its name
    function new.Block(base)
        return new[Base("north") == base and "north" or "south"]
    end
    function new.Caption(base)
        return new.captions[Base("north") == base and "north" or "south"]
    end
    -- The keys of the places speak of one base. While there is a key that could, that base
    -- is marked; and the keys are written on its places, and on none of the other.
    function new.Side()
        local keyed = Key(SWITCH) ~= ""
        for slot = 1, MID - 1 do keyed = keyed or Key(slot) ~= "" end
        for _, block in ipairs(BLOCKS) do
            local base = Base(block)
            local chosen = base == side
            new.captions[block].Mark(base, keyed and chosen, keyed and not chosen, Short(Key(SWITCH)))
            for slot = 1, MID - 1 do new[block][slot].Key(chosen and Short(Key(slot)) or "") end
        end
    end

    -- Of the mouse, until a place has a key: then of the key
    local foot = Foot(new, FOOT, HEIGHT, function()
        for slot = 1, #PLACES do
            if Key(slot) ~= "" then return L["Key: their carrier is there. Shift and the key: ours goes there."] end
        end
        return L["Click: their carrier is there. Right-click: ours goes there."]
    end)
    new.strip = foot.strip
    -- kind: "their" or "own" for words sent, "shown" for words only shown, "no" for why not.
    -- slot, and of a place of a base its base: the button that said it, lit for a moment.
    function new.Tell(text, kind, slot, base)
        local theirs, ours = Colours()
        foot.Tell(text, kind == "no" and C.gold or kind == "shown" and C.dim or C.text)
        local button = slot and (slot < MID and new.Block(base or side)[slot] or new.slots[slot])
        if button and kind ~= "no" then button.Flash(kind == "own" and ours or kind == "their" and theirs or C.dim) end
    end
    function new.Sync()
        for slot = MID, BUTTONS do new.slots[slot].Key(Short(Key(slot))) end
        new.Side()
        foot.Sync()
    end
    -- Its words `by` times as large as made, where there is room: the places of both bases
    -- and the middle alike, the names of the bases, the phrases
    function new.Grow(by)
        local places, phrases = { new.slots[MID] }, {}
        for _, block in ipairs(BLOCKS) do
            for slot = 1, MID - 1 do places[#places + 1] = new[block][slot] end
        end
        for slot = MID + 1, BUTTONS do phrases[#phrases + 1] = new.slots[slot] end
        Grown(places, by)
        Grown({ new.captions.north, new.captions.south }, by)
        Grown(phrases, by)
    end
    -- Drawn plain or not: the places of both bases
    function new.Plain(on)
        for _, block in ipairs(BLOCKS) do
            for slot = 1, MID - 1 do new[block][slot].Plain(on) end
        end
    end
    new.Side()
    pads[#pads + 1] = new
    return new
end

-- How large a pad is, as a share of the size it was made in: as the settings say, and not
-- so small that it cannot be read. Never larger: whole, it is as wide as the team line.
local SMALLEST = 60
ns.CALLOUT_SMALLEST = SMALLEST
function ns.CalloutScale()
    local percent = opt and tonumber(opt.calloutScale) or 100
    return math.max(SMALLEST, math.min(100, percent)) / 100
end

-- A pad made smaller keeps more of its words than of itself: they are written larger, by
-- the most of what the pad lost, as far as its buttons have room
function ns.CalloutGrow()
    return 1 + (1 - ns.CalloutScale()) * KEPT
end

-- A small pad is drawn plain: a button wears its colour in its ground, not as a line
-- along its foot. Small, the lines are too many
function ns.CalloutPlain()
    return ns.CalloutScale() * 100 < PLAIN + 0.5
end

-- The place of its own a pad was dragged to: the middle of its top, across and up in the
-- screen's measure. None until it is dragged, and none again when it is sent back.
local function Own()
    local at = opt and opt.calloutAt
    if type(at) ~= "string" then return end
    local x, y = at:match("^(%-?[%d.]+) (%-?[%d.]+)$")
    x, y = tonumber(x), tonumber(y)
    if x and y then return x, y end
end

-- The game draws nothing of some texts of a pad, a whole row of them: they are laid out
-- anew as the pad comes to the screen, and as its words are written in another size. As a
-- battleground is entered that is behind the loading screen, and what is drawn there may
-- be missing as well. So they are laid out anew once more when the pad has stood as it is
-- for a moment: after it is shown, moved or sized, and after a loading screen.
local SETTLED = 0.5            -- seconds
local stale = setmetatable({}, { __mode = "k" })       -- of each pad that waits for it: since when

local function Stale(frame)
    stale[frame] = GetTime()
end

-- Every second while a pad is on the screen, and never in a fight
local function Look(frame)
    local since = stale[frame]
    if since and GetTime() - since >= SETTLED then
        stale[frame] = nil
        T.ForgetTexts(frame)
    end
    T.CheckTexts("pad", nil, frame)
end

-- Where it was dragged to; else under the team line, or in its place while that is not
-- shown: worked out from where the line is on the screen. The pad is tied to the screen
-- there, as large as the settings say.
local function Place(frame)
    local line = ns.TeamLine and ns.TeamLine()
    local scale = ns.CalloutScale()
    local x, y = Own()
    if not x and line then
        local whole = UIParent:GetEffectiveScale()
        local ratio = (line:GetEffectiveScale() or 1) / (whole and whole > 0 and whole or 1)
        local centre, top, bottom = line:GetCenter(), line:GetTop(), line:GetBottom()
        if centre and top and bottom then
            x, y = centre * ratio, line:IsShown() and bottom * ratio - 4 or top * ratio
        end
    end
    -- Where it stands and how large it is, as one text
    local at = (x and ("%.1f %.1f"):format(x, y) or "its own") .. (" of %.2f"):format(scale)
    local moved = at ~= frame.placed
    if moved then
        frame.placed = at
        Stale(frame)
        doing, ns.callingAt = "pad", GetTime()
        -- Before its words are written: they are drawn for the size they are seen in
        frame:SetScale(scale)
    end
    -- Its words, for how large it is and for the keys its buttons have now; and its look
    frame.Grow(ns.CalloutGrow())
    frame.Plain(ns.CalloutPlain())
    if not moved then return end
    frame:ClearAllPoints()
    -- The game counts the way to a frame in the frame's own measure: of a smaller frame
    -- more of it leads to the same place
    if x then
        frame:SetPoint("TOP", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -186 / scale)
    end
end

-- The pad that is carried by the mouse now, if one is
local carried

-- Let go: where it is, is its place from now on, and that of the other pads
local function Drop()
    local frame = carried
    if not frame then return end
    carried = nil
    doing, ns.callingAt = "pad", GetTime()
    frame:StopMovingOrSizing()
    -- Our own saved place, not the game's layout cache
    frame:SetUserPlaced(false)
    local whole = UIParent:GetEffectiveScale()
    local ratio = (frame:GetEffectiveScale() or 1) / (whole and whole > 0 and whole or 1)
    local x, top = frame:GetCenter(), frame:GetTop()
    if x and top then opt.calloutAt = ("%.1f %.1f"):format(x * ratio, top * ratio) end
    frame.placed = nil
    Place(frame)
    if frame.grip then frame.grip.Paint() end
end

-- A pad on the screen is carried by its foot, the one part of it that is no button, and a
-- right click there sends it back under the team line. Not in a fight: the game holds a
-- frame of its kind then.
local function Movable(frame)
    local grip = CreateFrame("Frame", nil, frame)
    grip:SetPoint("BOTTOMLEFT")
    grip:SetPoint("BOTTOMRIGHT")
    grip:SetHeight(frame.footHeight)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    frame:SetMovable(true)
    -- Seen as a grip: six dots at the left end of the foot; at its right end is the corner
    -- that sizes the pad. Under the mouse, and while the pad is carried, they are gold and
    -- the foot is lit
    local lit = T.Solid(grip, C.gold, "BACKGROUND", 0, 0.14)
    lit:SetPoint("TOPLEFT", 1, 0)
    lit:SetPoint("BOTTOMRIGHT", -1, 1)
    grip.lit, grip.dots = lit, {}
    for column = 0, 1 do
        for row = -1, 1 do
            local dot = T.Solid(grip, C.dim, "ARTWORK")
            dot:SetSize(3, 3)
            dot:SetPoint("LEFT", grip, "LEFT", 8 + column * 5, row * 5)
            grip.dots[#grip.dots + 1] = dot
        end
    end
    local over = false
    function grip.Paint()
        local on = over or carried == frame
        lit:SetShown(on)
        local c = on and C.gold or C.dim
        for _, dot in ipairs(grip.dots) do dot:SetColorTexture(c[1], c[2], c[3], 1) end
    end
    grip.Paint()
    grip:SetScript("OnDragStart", function()
        if InCombatLockdown() then return frame.Tell(L["It cannot be moved in a fight"], "no") end
        carried = frame
        doing, ns.callingAt = "pad", GetTime()
        frame:StartMoving()
        grip.Paint()
    end)
    grip:SetScript("OnDragStop", Drop)
    grip:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" then return end
        opt.calloutAt = ""
        -- In a fight it goes back when the fight is over
        if not InCombatLockdown() then Place(frame) end
    end)
    grip:SetScript("OnEnter", function()
        over = true
        grip.Paint()
        GameTooltip:SetOwner(grip, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(L["Drag to move"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: back under the team line"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        over = false
        grip.Paint()
        GameTooltip:Hide()
    end)
    frame.grip = grip
end

-- The pad whose corner is pulled now, if one is
local pulled

-- The corner let go: the pad is as large as it came to be
local function Release()
    if not pulled then return end
    pulled.corner:SetScript("OnUpdate", nil)
    pulled = nil
end

-- So large, of a hundred, is every pad from now on: by fives, as the slider of the
-- settings has it. The foot tells it, and the settings show it when they are open.
local function Resize(frame, percent)
    percent = math.max(SMALLEST, math.min(100, math.floor(percent / 5 + 0.5) * 5))
    if percent == math.floor(ns.CalloutScale() * 100 + 0.5) then return end
    opt.calloutScale = percent
    Place(frame)
    frame.Tell(("%s: %d%%"):format(L["Size"], percent))
    if ns.SyncOptions then ns.SyncOptions() end
end

-- A pad on the screen is made smaller or larger by its corner, with the corner the game's
-- own chat windows have; a right click there makes it whole again. The middle of its top
-- stays where it is. Not in a fight, as it is not moved in one.
local function Sizable(frame)
    local corner = CreateFrame("Button", nil, frame.grip)       -- over the grip, which is as wide as the pad
    corner:SetSize(frame.footHeight - 1, frame.footHeight - 1)
    corner:SetPoint("BOTTOMRIGHT", -1, 1)
    -- On a small pad it is small too: taken from a little outside it as well
    corner:SetHitRectInsets(-4, -6, 0, -6)
    corner:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    corner:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    corner:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    local function Pull()
        local whole = UIParent:GetEffectiveScale()
        local ratio = (frame:GetEffectiveScale() or 1) / (whole and whole > 0 and whole or 1)
        local middle, top = frame:GetCenter(), frame:GetTop()
        if not (middle and top and whole and whole > 0) then return end
        middle, top = middle * ratio, top * ratio
        -- Of the whole pad, the way from the middle of its top to its corner
        local across, down = frame:GetWidth() / 2, frame:GetHeight()
        -- How large the pad is whose corner is nearest to the mouse, as a share
        local function Reach()
            local x, y = GetCursorPosition()
            return ((x / whole - middle) * across + (top - y / whole) * down) / (across * across + down * down)
        end
        -- The corner is taken somewhere on it, not at its very tip
        local beside = ns.CalloutScale() - Reach()
        pulled = frame
        corner:SetScript("OnUpdate", function() Resize(frame, (Reach() + beside) * 100) end)
    end
    corner:SetScript("OnMouseDown", function(_, button)
        if InCombatLockdown() then return frame.Tell(L["It cannot be resized in a fight"], "no") end
        if button == "LeftButton" then Pull() end
    end)
    corner:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then return Release() end
        if button == "RightButton" and not InCombatLockdown() then Resize(frame, 100) end
    end)
    corner:SetScript("OnHide", Release)
    corner:SetScript("OnEnter", function()
        GameTooltip:SetOwner(corner, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(L["Drag to resize"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: full size"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    corner:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.corner = corner
end

-- What the pad of another battleground takes from this one
ns.PadKit = { S = S, Fill = Fill, Set = Set, Short = Short, Shifted = Shifted, Colours = Colours, Face = Face, Foot = Foot,
    Grown = Grown, Place = Place, Stale = Stale, Look = Look, Movable = Movable, Sizable = Sizable, WIDTH = WIDTH, EDGE = EDGE, SLASH = SLASH, LEFT = LEFT, RIGHT = RIGHT }

function ns.UpdateCallouts()
    if not opt then return end
    local live, fight = Live(), InCombatLockdown()
    local show = (live and opt.calloutPad or testing) and true or false
    -- Its buttons are what the keys press: the pad is made as soon as either is wanted
    if not pad and not broken and not fight and (live or testing or trying) then
        local ok, made = pcall(ns.CalloutPad, UIParent, "BGWinRateCallouts", true)
        if not ok then
            broken = true
            return ns.Say("the callout pad could not be made: %s", tostring(made))
        end
        pad = made
        pad:Hide()
        pad:SetFrameStrata("MEDIUM")
        pad:SetClampedToScreen(true)
        -- Beside it while it is tried: ends the test
        pad.close = T.IconButton(pad, "Close", 22, function() ns.TestCallouts(false) end)
        pad.close:SetPoint("TOPLEFT", pad, "TOPRIGHT", 4, 0)
        Movable(pad)
        Sizable(pad)
    end
    if not pad then return end
    -- Its texts and colours are the addon's own
    pad.Sync()
    -- All else of it waits for the end of a fight
    if fight then return end
    Bake()
    Bind()
    if show then
        Place(pad)
        pad.close:SetShown(Sample())
    end
    if show ~= pad:IsShown() then
        doing, ns.callingAt = "pad", GetTime()
        pad:SetShown(show)
        if show then Stale(pad) end
    end
    if show then Look(pad) end
end

--------------------------------------------------------------------------------------
-- Used by BGWinRate.lua
--------------------------------------------------------------------------------------

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- What a function of the game gives here: a value, nothing, or one kept secret
local function Read(fn, ...)
    if type(fn) ~= "function" then return "no such function" end
    local ok, value = pcall(fn, ...)
    if not ok then return "error" end
    if Secret(value) then return "secret" end
    return value
end

-- Where the player stands on a map, as text
local function Position(map)
    if type(map) ~= "number" then return "no map" end
    local at = Read(C_Map.GetPlayerMapPosition, map, "player")
    if type(at) ~= "table" then return tostring(at) end
    local ok, x, y = pcall(at.GetXY, at)
    if not ok then return "error" end
    if Secret(x) or Secret(y) then return "secret" end
    return ("%.3f, %.3f"):format(x, y)
end

-- /bgwr say
function ns.CalloutStatus()
    local keys = {}
    for slot = 1, SLOTS do
        if Key(slot) ~= "" then keys[#keys + 1] = ("%s %s"):format(ns.CalloutName(slot), Key(slot)) end
    end
    local theirs, ours = ns.FlagCarriers()
    -- The game's own word on whether addons may write to chat now, asked two ways
    local chat = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Chat
    ns.Say("callouts %s, they speak %s, in Warsong Gulch %s, group of the battleground %s, in a fight %s, chat of addons held back %s, restriction %s",
        opt.callouts and "on" or "off", ns.CalloutTongue(), tostring(InGulch()), tostring(Read(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)),
        tostring(Read(InCombatLockdown)), tostring(Read(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)),
        tostring(Read(C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState, chat)))
    ns.Say("  keys: %s; bound now: %s; clicks and keys on the pad %d%s",
        #keys > 0 and table.concat(keys, ", ") or "none set", boundAs ~= "" and tostring(boundAs) or "none", seen,
        testing and "; the pad is being tried" or "")
    -- What the game runs for the key of one place, as a sample of them all
    ns.Say("  pad %s; %s sends: %s", pad and "made" or broken and "could not be made" or "not made yet", ns.CalloutName(2),
        tostring(pad and pad.relays[2]:GetAttribute(LEFT) or "nothing"))
    ns.Say("  carriers: theirs %s, ours %s", tostring(theirs), tostring(ours))
    -- For the battlegrounds to come: can the place we stand in be read?
    local map = Read(C_Map and C_Map.GetBestMapForUnit, "player")
    ns.Say("  here: subzone %s, minimap %s, map %s, position %s",
        tostring(Read(GetSubZoneText)), tostring(Read(GetMinimapZoneText)), tostring(map), Position(map))
end

binder:RegisterEvent("PLAYER_ENTERING_WORLD")
binder:RegisterEvent("PLAYER_REGEN_DISABLED")
binder:RegisterEvent("PLAYER_REGEN_ENABLED")
binder:RegisterEvent("LOADING_SCREEN_DISABLED")
binder:SetScript("OnEvent", function(_, event)
    if event == "LOADING_SCREEN_DISABLED" then
        if pad then Stale(pad) end
        return
    end
    -- A fight begins, and the game tells of it before it closes the buttons: the last
    -- moment to change them. The words lose their names until the fight is over.
    -- And a pad carried by the mouse, or pulled by its corner, is let go: in the fight the
    -- game would hold it
    if event == "PLAYER_REGEN_DISABLED" then
        Drop()
        Release()
        return Bake(true)
    end
    -- A test of the pad ends with the place it was begun in, and a match begins at home
    if event == "PLAYER_ENTERING_WORLD" then
        testing = false
        ns.SetCalloutSide("ours")
    end
    ns.UpdateCallouts()
end)

function ns.InitCallouts(options)
    opt = options
    -- Who carries changes, the team line comes and goes, and with it the place of the pad.
    -- And keys of ours still bound are looked at until they are given back.
    C_Timer.NewTicker(1, function()
        if ns.InBattleground() or pad and pad:IsShown() or boundAs ~= "" then ns.UpdateCallouts() end
    end)
    ns.UpdateCallouts()
end
