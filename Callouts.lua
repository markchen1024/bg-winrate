-- Quick callouts in Warsong Gulch: one key tells the team where a flag carrier is.
--
-- A pad under the team line has a button for each of six places, and each can have a
-- key. A click, or the key, tells where their carrier is; a right click, or the key with
-- Shift, tells where ours goes. Four more buttons say a whole phrase. Who carries is
-- known from Marks.lua, so the words name them.
--
-- Both bases have a tunnel, a ramp, a graveyard, a roof and a flag room. Over the places
-- the pad has a head with the banner of the faction whose base they are of: a click on
-- it, or its key, goes to the other base. The places wear that colour, and the words say
-- whose the place is.
--
-- From the start of a match to its end the game takes no chat message from an addon. So
-- the addon sends none. Every button of the pad is one of the game's own kind that runs
-- a macro, "/i" and the words, and the game sends them as it does for a macro of the
-- player's; a key clicks its button. What such a button does can be changed only out of
-- a fight. So the words are laid on the buttons beforehand, for both bases, and the
-- head goes from one to the other by a snippet the game runs itself. Out of a fight
-- they are laid on again every second, with the names of who carries. As a fight begins
-- the names are taken off: the carrier may be another before it ends.
--
-- For the same reason nothing of the pad is made, moved, shown or hidden in a fight: it
-- waits for the end. And the pad is tied to the screen, not to the team line, which
-- could not be moved in a fight either if the pad hung on it.
--
-- The keys are set in the settings and are bound while we are in Warsong Gulch only,
-- over whatever they do elsewhere.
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
local WHERE = { L["tunnel"], L["ramp"], L["GY"], L["roof"], L["FR"], L["mid"] }     -- as they stand in a sentence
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
local side = "ours"            -- the base the places are of now: "ours" or "theirs"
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
    local class = withClass and info and info.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[info.class]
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
    local text = L["Enemy healers: {list}"]
    local room = LINE - #SLASH - 1 - #Fill(text, { list = "" })
    local list = names[1]
    for i = 2, #names do
        if #list + 2 + #names[i] > room then break end
        list = list .. ", " .. names[i]
    end
    return Fill(text, { list = list })
end

-- A place as it stands in a sentence: with the base it is of, but for the middle
local function Where(slot, base)
    if slot == MID then return WHERE[slot] end
    return Fill((base or side) == "theirs" and L["their {place}"] or L["our {place}"], { place = WHERE[slot] })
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
        if me then return Fill(L["I have the flag, going {place} - escort me"], { place = place }) end
        if ours then return Fill(L["FC {who} going {place} - escort"], { who = Who(ours), place = place }) end
        return Fill(L["Our FC going {place} - escort"], { place = place })
    elseif place then
        if theirs then return Fill(L["EFC {who}: {place}"], { who = Who(theirs, true), place = place }) end
        return Fill(L["EFC: {place}"], { place = place })
    end
    local phrase = slot - #PLACES
    if phrase == 1 then
        return Healers()
    elseif phrase == 2 then
        if me then return L["I have the flag - need help!"] end
        return ours and Fill(L["FC {who} needs help!"], { who = Who(ours) }) or L["Our FC needs help!"]
    elseif phrase == 3 then
        return theirs and Fill(L["We can cap - kill EFC {who}!"], { who = Who(theirs, true) }) or L["We can cap - kill the EFC!"]
    elseif phrase == 4 then
        return L["Need defense in our flag room"]
    end
end

--------------------------------------------------------------------------------------
-- What the pads show of it
--------------------------------------------------------------------------------------

local function Tell(text, kind, slot)
    local shown = false
    for _, each in ipairs(pads) do
        each.Tell(text, kind, slot)
        shown = shown or each:IsVisible()
    end
    -- With no pad to read it on, what went wrong is told in chat
    if kind == "no" and not shown then ns.Say("%s", text) end
end

-- A button where nothing is sent, as on the sample of the settings: the words are shown
function ns.Callout(slot, own)
    local text, why = ns.CalloutText(slot, own)
    if not text then return Tell(why, "no") end
    Tell((L["Not sent here: %s"]):format(text), "shown", slot)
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

-- Every place gets its words for both bases, and of them those of the base chosen are
-- what a click sends: 1 for the left button, 2 for the right. A phrase has one line.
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
    for slot = 1, BUTTONS do
        local button = pad.slots[slot]
        if slot > #PLACES then
            Set(button, "macrotext", Line(slot))
        else
            for _, base in ipairs({ "ours", "theirs" }) do
                Set(button, base .. "1", Line(slot, false, base))
                Set(button, base .. "2", Line(slot, true, base))
            end
            Set(button, LEFT, button:GetAttribute(side .. "1"))
            Set(button, RIGHT, button:GetAttribute(side .. "2"))
        end
    end
end

-- Run by the game itself at a click on the head of the pad, or at its key, in a fight
-- too: the places take the words of the other base
local SWAP = ([[
    if down then return end
    local side = self:GetAttribute("side") == "theirs" and "ours" or "theirs"
    self:SetAttribute("side", side)
    for slot = 1, %d do
        local place = self:GetFrameRef("place" .. slot)
        place:SetAttribute("%s", place:GetAttribute(side .. "1"))
        place:SetAttribute("%s", place:GetAttribute(side .. "2"))
    end
]]):format(MID - 1, LEFT, RIGHT)

--------------------------------------------------------------------------------------
-- The base the places are of
--------------------------------------------------------------------------------------

function ns.CalloutSide() return side end

-- Every pad shows it
local function Sided(which)
    side = which == "theirs" and "theirs" or "ours"
    for _, each in ipairs(pads) do each.Side() end
end

-- From the addon: the head of the settings' sample, or a match that begins. In a fight
-- only the head of the pad itself changes the base, and its key: the game's own doing.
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
-- held with the right one.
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

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

-- From the top: a head that names the base and is clicked for the other, the places in
-- one row, the phrases in one row, and a foot that tells how the buttons are used or, for
-- a moment, what was just said. As wide as the team line it stands under. It has no boxes:
-- its parts are told apart by their ground, and what matters most is written largest.
local WIDTH, HEIGHT, EDGE = 380, 110, 8
local HEAD = 25
local PLACE_TOP, PLACE_WIDTH, PLACE_HEIGHT, PLACE_GAP = 28, 59, 34, 2
local PHRASE_TOP, PHRASE_WIDTH, PHRASE_HEIGHT, PHRASE_GAP = 65, 88, 24, 4
local PHRASE_ROOM = PHRASE_WIDTH - 13          -- for the name of a phrase, between the edges
local KEY_ROOM = 21                            -- less this where the key stands beside it
local FOOT = 92                -- where the foot begins
local SIDE = { Horde = C.red, Alliance = C.blue }
local BANNER = { [C.red] = "Interface\\Icons\\INV_BannerPVP_01", [C.blue] = "Interface\\Icons\\INV_BannerPVP_02" }

-- The colours of the other team and of ours
local function Colours()
    local mine = SIDE[ns.Call(UnitFactionGroup, "player") or ""] or C.blue
    return mine == C.red and C.blue or C.red, mine
end

-- "ALT-CTRL-F" as "A-C-F": a button has little room
local function Short(key)
    key = key:gsub("ALT%-", "A-"):gsub("CTRL%-", "C-"):gsub("SHIFT%-", "S-")
    key = key:gsub("BUTTON(%d+)$", "M%1"):gsub("NUMPAD", "N")
    return key
end

-- A text wider than its room is written smaller, down to 10, and has that room and no
-- more: what is still too long ends in dots
local function Fit(text, size, room)
    local width = text:GetStringWidth()
    if type(width) == "number" and width > room then T.Font(text, math.max(10, math.floor(size * room / width)), true) end
    text:SetWidth(room)
    text:SetWordWrap(false)
end

-- The look of a button of a pad, which has no box: a flat field, a band along its foot
-- where it wears a colour, a bright line there under the mouse, and for a moment after a
-- press the colour of the team that was spoken of. `shape`: where the name stands by the
-- key, "over" it, "left" of it, or "beside" it in the middle. `field`: the ground, or nil
-- for none. `room`: what a name left of its key has between the edges.
local function Face(button, name, shape, field, room)
    local ground = T.Solid(button, field or C.raised, "BACKGROUND", 1)
    ground:SetAllPoints(button)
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
    elseif shape == "left" then
        local size = ns.latin and 13 or 12
        button.label = T.Text(button, size, C.text, true, "LEFT")
        button.alone = T.Text(button, size, C.text, true, "LEFT")
        for _, text in ipairs({ button.label, button.alone }) do
            text:SetPoint("LEFT", 7, 0)
            text:SetText(name)
            Fit(text, size, text == button.label and room - KEY_ROOM or room)
        end
        button.key = T.Text(button, 9, C.dim, false, "RIGHT")
        button.key:SetPoint("RIGHT", -6, 0)
    else
        -- Name and key as one in the middle, for a key of two letters. Where they stand is
        -- settled here, by how wide the name is
        local size = ns.latin and 14 or 13
        button.label = T.Text(button, size, C.text, true, "RIGHT")
        button.label:SetText(name)
        local width = button.label:GetStringWidth()
        local split = ((type(width) == "number" and width or 0) - 17) / 2
        button.label:SetPoint("RIGHT", button, "CENTER", split, 0)
        button.alone = T.Text(button, size, C.text, true, "CENTER")
        button.alone:SetPoint("CENTER")
        button.key = T.Text(button, 10, C.dim, false, "LEFT")
        button.key:SetPoint("LEFT", button, "CENTER", split + 5, 0)
    end
    -- The key as the pad writes it, or "" for none
    function button.Key(key)
        button.key:SetText(key)
        button.label:SetText(key ~= "" and name or "")
        button.alone:SetText(key == "" and name or "")
    end
    button.Key("")

    local over, flash, flashes = false, nil, 0
    local function Paint()
        local c = over and C.raised or field
        if c then ground:SetColorTexture(c[1], c[2], c[3], 1) end
        ground:SetShown(c ~= nil)
        under:SetShown(over)
        if flash then lit:SetColorTexture(flash[1], flash[2], flash[3], 0.4) end
        lit:SetShown(flash ~= nil)
        if band then
            c = flash or shade
            if c then band:SetColorTexture(c[1], c[2], c[3], 1) end
            band:SetShown(c ~= nil)
        end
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
-- the addon's, which shows the words.
local function PadButton(parent, slot, secure)
    local place = slot <= #PLACES
    local button = CreateFrame("Button", secure and "BGWinRateCallout" .. slot or nil, parent, secure and "SecureActionButtonTemplate" or nil)
    button:SetSize(place and PLACE_WIDTH or PHRASE_WIDTH, place and PLACE_HEIGHT or PHRASE_HEIGHT)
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
    Face(button, ns.CalloutName(slot), place and "over" or "left", place and C.cardTop or C.card, PHRASE_ROOM)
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
            GameTooltip:AddLine(Sends(false) or ns.CalloutText(slot), theirs[1], theirs[2], theirs[3])
            GameTooltip:AddLine(L["Right-click, or Shift and the key"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(Sends(true) or ns.CalloutText(slot, true), ours[1], ours[2], ours[3])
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
            if not text then return ns.Callout(slot, own) end
            Tell(text, own and "own" or "their", slot)
        end)
    else
        button:SetScript("OnClick", function(_, which)
            ns.Callout(slot, place and which == "RightButton")
        end)
    end
    return button
end

-- Two heads and a line between them: to the other base and back. Our font has no arrow,
-- so it is laid of the slanted corner, turned four ways. The line is what is placed.
local function Arrows(parent)
    local line = T.Solid(parent, C.dim, "ARTWORK")
    line:SetSize(6, 2)
    local heads = {}
    -- The upper and the lower half of the left head, then of the right
    for i, turn in ipairs({ { 0, 1, 0, 1 }, { 0, 1, 1, 0 }, { 1, 0, 0, 1 }, { 1, 0, 1, 0 } }) do
        local left, upper = i <= 2, i % 2 == 1
        local half = T.Image(parent, "Slant", nil, "ARTWORK", C.dim)
        half:SetSize(4, 3)
        half:SetTexCoord(unpack(turn))
        half:SetPoint((upper and "BOTTOM" or "TOP") .. (left and "RIGHT" or "LEFT"), line, left and "LEFT" or "RIGHT")
        heads[i] = half
    end
    function line.Color(color)
        line:SetColorTexture(color[1], color[2], color[3], 1)
        for _, half in ipairs(heads) do half:SetVertexColor(color[1], color[2], color[3], 1) end
    end
    return line
end

-- The head of the pad: the banner of the faction whose base the places are of now, red
-- for the Horde and blue for the Alliance, and whose it is, "Ours" or "Theirs". All of
-- the head is one button: a click goes to the other base, as its key does.
-- `secure`: the head of the pad, where the game itself changes the buttons with it.
local function SwitchButton(parent, secure)
    local button = CreateFrame("Button", secure and "BGWinRateCalloutSwitch" or nil, parent,
        secure and "SecureActionButtonTemplate,SecureHandlerBaseTemplate" or nil)
    button:SetSize(WIDTH - 2, HEAD)
    if secure then
        button:RegisterForClicks("AnyUp")
        button:SetAttribute("useOnKeyDown", false)
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    local ground = T.Solid(button, C.card, "BACKGROUND", 1)
    ground:SetAllPoints(button)
    -- The colour of the faction comes in from the left, as from the ends of the team line
    local glow = T.Gradient(button, "BACKGROUND", 2, "HORIZONTAL", C.black, 0, C.black, 0)
    glow:SetSize(180, HEAD)
    glow:SetPoint("LEFT")
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(20, 20)
    button.icon:SetPoint("LEFT", EDGE - 1, 0)
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.label = T.Text(button, 14, C.text, true, "LEFT")
    button.label:SetPoint("LEFT", button.icon, "RIGHT", 7, 0)
    -- The arrows stand after the longer of the two names, and so do not move with the base
    local room = 0
    for _, word in ipairs({ L["Ours"], L["Theirs"] }) do
        button.label:SetText(word)
        local width = button.label:GetStringWidth()
        room = math.max(room, type(width) == "number" and width or 0)
    end
    local arrows = Arrows(button)
    arrows:SetPoint("LEFT", button.label, "LEFT", room + 13, 0)
    button.key = T.Text(button, 10, C.dim, false, "LEFT")
    button.key:SetPoint("LEFT", arrows, "RIGHT", 12, 0)
    -- A hairline through the rest of the head, as far as the places go
    local rule = T.Solid(button, C.line, "ARTWORK")
    rule:SetHeight(1)
    rule:SetPoint("LEFT", room + 99, 0)
    rule:SetPoint("RIGHT", -(EDGE - 1), 0)

    local over, shade = false, C.raised
    local function Edge()
        local c = over and C.lift or C.card
        ground:SetColorTexture(c[1], c[2], c[3], 1)
        arrows.Color(over and C.text or C.dim)
    end
    local function Tip()
        -- Under the pad, as that of the other buttons
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(side == "theirs" and L["Their base"] or L["Our base"], shade[1], shade[2], shade[3])
        GameTooltip:AddLine(L["The places are of this base. Click for the other."], 1, 0.82, 0, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Key(SWITCH) ~= "" and (L["Key: %s"]):format(Key(SWITCH)) or L["No key yet. /bgwr options, Callouts"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end
    -- The base chosen, and the colour of the faction it is of
    function button.Side(which, color)
        shade = color
        button.icon:SetTexture(BANNER[color])
        button.label:SetText(which == "theirs" and L["Theirs"] or L["Ours"])
        glow:SetGradient("HORIZONTAL", CreateColor(color[1], color[2], color[3], 0.19), CreateColor(color[1], color[2], color[3], 0))
        if over then Tip() end
    end
    button:SetScript("OnEnter", function()
        over = true
        Edge()
        Tip()
    end)
    button:SetScript("OnLeave", function()
        over = false
        Edge()
        GameTooltip:Hide()
    end)
    if secure then
        -- The game runs SWAP before the click, which of itself does nothing, and tells of
        -- the base it wrote on the head
        SecureHandlerWrapScript(button, "OnClick", button, SWAP)
        button:HookScript("OnAttributeChanged", function(_, name, value)
            if name == "side" and value ~= side then Sided(value) end
        end)
    else
        button:SetScript("OnClick", function()
            ns.SetCalloutSide(side == "ours" and "theirs" or "ours")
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
    local strip = T.Text(pad, 11, C.dim, false, "CENTER")
    strip:SetFont(STANDARD_TEXT_FONT, 11, "")           -- a name may have any letter
    strip:SetPoint("CENTER", pad, "BOTTOM", 0, (height - top) / 2)
    strip:SetWidth(WIDTH - 12)
    strip:SetWordWrap(false)
    strip:SetText(Hint())
    local foot = { strip = strip }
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
    new.slots = {}
    local function Row(first, last, top, width, gap)
        for slot = first, last do
            local button = PadButton(new, slot, secure)
            button:SetPoint("TOPLEFT", EDGE + (slot - first) * (width + gap), -top)
            new.slots[slot] = button
        end
    end
    Row(1, #PLACES, PLACE_TOP, PLACE_WIDTH, PLACE_GAP)
    Row(#PLACES + 1, BUTTONS, PHRASE_TOP, PHRASE_WIDTH, PHRASE_GAP)

    new.switch = SwitchButton(new, secure)
    new.switch:SetPoint("TOPLEFT", 1, -1)
    if secure then
        -- The places that are of a base, for SWAP to find
        for slot = 1, MID - 1 do new.switch:SetFrameRef("place" .. slot, new.slots[slot]) end
    end
    -- The head is of the base chosen, and the places of a base wear its colour
    function new.Side()
        local theirs, ours = Colours()
        local color = side == "theirs" and theirs or ours
        new.switch.Side(side, color)
        for slot = 1, MID - 1 do new.slots[slot].Tint(color) end
    end

    -- Of the mouse, until a place has a key: then of the key
    local foot = Foot(new, FOOT, HEIGHT, function()
        for slot = 1, #PLACES do
            if Key(slot) ~= "" then return L["Key: their carrier is there. Shift and the key: ours goes there."] end
        end
        return L["Click: their carrier is there. Right-click: ours goes there."]
    end)
    new.strip = foot.strip
    -- kind: "their" or "own" for words sent, "shown" for words only shown, "no" for why not
    function new.Tell(text, kind, slot)
        local theirs, ours = Colours()
        foot.Tell(text, kind == "no" and C.gold or kind == "shown" and C.dim or C.text)
        if slot and kind ~= "no" then new.slots[slot].Flash(kind == "own" and ours or kind == "their" and theirs or C.dim) end
    end
    function new.Sync()
        for slot, button in ipairs(new.slots) do button.Key(Short(Key(slot))) end
        new.switch.key:SetText(Short(Key(SWITCH)))
        new.Side()
        foot.Sync()
    end
    new.Side()
    pads[#pads + 1] = new
    return new
end

-- Under the team line, or in its place while that is not shown: worked out from where the
-- line is on the screen, and the pad tied to the screen there
local function Place(frame)
    local line = ns.TeamLine and ns.TeamLine()
    local x, y
    if line then
        local whole = UIParent:GetEffectiveScale()
        local ratio = (line:GetEffectiveScale() or 1) / (whole and whole > 0 and whole or 1)
        local centre, top, bottom = line:GetCenter(), line:GetTop(), line:GetBottom()
        if centre and top and bottom then
            x, y = centre * ratio, line:IsShown() and bottom * ratio - 4 or top * ratio
        end
    end
    -- Where it stands, as one text
    local at = x and ("%.1f %.1f"):format(x, y) or "its own"
    if at == frame.placed then return end
    frame.placed = at
    doing, ns.callingAt = "pad", GetTime()
    frame:ClearAllPoints()
    if x then
        frame:SetPoint("TOP", UIParent, "BOTTOMLEFT", x, y)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -186)
    end
end

-- What the pad of another battleground takes from this one
ns.PadKit = { Fill = Fill, Set = Set, Short = Short, Shifted = Shifted, Colours = Colours, Face = Face, Foot = Foot,
    Place = Place, WIDTH = WIDTH, EDGE = EDGE, SLASH = SLASH, LEFT = LEFT, RIGHT = RIGHT }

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
    end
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
    ns.Say("callouts %s, in Warsong Gulch %s, group of the battleground %s, in a fight %s, chat of addons held back %s, restriction %s",
        opt.callouts and "on" or "off", tostring(InGulch()), tostring(Read(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)),
        tostring(Read(InCombatLockdown)), tostring(Read(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)),
        tostring(Read(C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState, chat)))
    ns.Say("  keys: %s; bound now: %s; clicks and keys on the pad %d%s",
        #keys > 0 and table.concat(keys, ", ") or "none set", boundAs ~= "" and tostring(boundAs) or "none", seen,
        testing and "; the pad is being tried" or "")
    -- What the game runs for one button, as a sample of them all
    ns.Say("  pad %s; %s sends: %s", pad and "made" or broken and "could not be made" or "not made yet", ns.CalloutName(2),
        tostring(pad and pad.slots[2]:GetAttribute(LEFT) or "nothing"))
    ns.Say("  carriers: theirs %s, ours %s", tostring(theirs), tostring(ours))
    -- For the battlegrounds to come: can the place we stand in be read?
    local map = Read(C_Map and C_Map.GetBestMapForUnit, "player")
    ns.Say("  here: subzone %s, minimap %s, map %s, position %s",
        tostring(Read(GetSubZoneText)), tostring(Read(GetMinimapZoneText)), tostring(map), Position(map))
end

binder:RegisterEvent("PLAYER_ENTERING_WORLD")
binder:RegisterEvent("PLAYER_REGEN_DISABLED")
binder:RegisterEvent("PLAYER_REGEN_ENABLED")
binder:SetScript("OnEvent", function(_, event)
    -- A fight begins, and the game tells of it before it closes the buttons: the last
    -- moment to change them. The words lose their names until the fight is over.
    if event == "PLAYER_REGEN_DISABLED" then return Bake(true) end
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
