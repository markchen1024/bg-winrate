-- Quick callouts in Warsong Gulch: one key tells the team where a flag carrier is.
--
-- A pad under the team line has a button for each of six places, and each can have a
-- key. A tap of the key, or a click, tells where their carrier is; the key held and let
-- go, or a right click, tells where ours goes. Four more buttons say a whole phrase.
-- Who carries is known from Marks.lua, so the words name them.
--
-- Both bases have a tunnel, a ramp, a graveyard, a roof and a flag room. Beside the
-- places the pad has the banner of the faction whose base they are of: a click on it, or
-- its key, goes to the other base. The places wear that colour, and the words say whose
-- the place is.
--
-- The keys are set in the settings and are bound while we are in Warsong Gulch only,
-- over whatever they do elsewhere. Bindings.xml offers the same commands to the game's
-- own key bindings. Every message is sent from the key or the click itself, never
-- from a timer: the game may ask for that.
--
-- Outside a battleground the pad can be tried: a button on the Callouts page of the
-- settings, or /bgwr say test, puts it on the screen with its keys and with the names
-- of a sample match. Nothing is sent then; the pad shows what would be.
--
-- /bgwr say        what the callouts find here, to look at
-- /bgwr say test   the pad on the screen wherever we are, or off it again

local _, ns = ...
local L = ns.L
local T = ns.Theme
local C = T.color

local HOLD = 0.35              -- seconds a key is held to speak of our own carrier
local STUCK = 3                -- seconds after which a key is taken to be up, whatever the game told
local SAME = 5                 -- seconds in which the same words are not said twice
local SHOWN = 3                -- seconds the pad shows what was said
local LINE = 255               -- bytes the game takes in one message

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
local pad                      -- of them, the one on the screen
local trying = false           -- the settings show the keys: they work there, to be tried
local testing = false          -- the pad is tried on the screen, wherever we are
local side = "ours"            -- the base the places are of now: "ours" or "theirs"
local seen = { down = 0, up = 0 }      -- keys of ours the game told of, for /bgwr say
local doing                    -- what the game was asked for last: "say" or "keys"
local binder = CreateFrame("Frame")
local boundAs = ""             -- the keys bound now, as one text; nil when not known
local refused = false          -- the game lets this addon set no keys: said once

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

-- As many of them as one message takes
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
    local room = LINE - #Fill(text, { list = "" })
    local list = names[1]
    for i = 2, #names do
        if #list + 2 + #names[i] > room then break end
        list = list .. ", " .. names[i]
    end
    return Fill(text, { list = list })
end

-- A place as it stands in a sentence: with the base it is of, but for the middle
local function Where(slot)
    if slot == MID then return WHERE[slot] end
    return Fill(side == "theirs" and L["their {place}"] or L["our {place}"], { place = WHERE[slot] })
end

-- What a button says now. Of a place: where their carrier is, or with `own` where ours
-- goes. Else its phrase. nil and the reason when there is nothing to say.
function ns.CalloutText(slot, own)
    local theirs, ours
    if Sample() then theirs, ours = SAMPLE.theirs, SAMPLE.ours else theirs, ours = ns.FlagCarriers() end
    local me = ours ~= nil and ours == ns.UnitKey("player")
    local place = PLACES[slot] and Where(slot)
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
-- Saying it
--------------------------------------------------------------------------------------

local lastText, lastAt

-- true: sent. nil: only shown, there is no battleground to tell. false and why: not said.
local function Speak(text)
    local now = GetTime()
    if text == lastText and now - lastAt < SAME then return false, L["Said a moment ago"] end
    if not Live() or ns.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) ~= true then return nil end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and ns.Call(C_ChatInfo.InChatMessagingLockdown) == true then
        return false, L["The game holds chat back right now"]
    end
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    -- Should the game forbid it, it says so at once: OnBlocked in BGWinRate.lua looks here
    doing, ns.callingAt = "say", now
    if not pcall(send, text, "INSTANCE_CHAT") then return false, L["The game did not take the message"] end
    lastText, lastAt = text, now
    return true
end

local function Tell(text, kind, slot)
    local shown = false
    for _, each in ipairs(pads) do
        each.Tell(text, kind, slot)
        shown = shown or each:IsVisible()
    end
    -- With no pad to read it on, what went wrong is told in chat
    if kind == "no" and not shown then ns.Say("%s", text) end
end

-- A button or its key: says the words, or shows why not
function ns.Callout(slot, own)
    local text, why = ns.CalloutText(slot, own)
    if not text then return Tell(why, "no") end
    local said, note = Speak(text)
    if said then
        Tell(text, own and "own" or "their", slot)
    elseif said == nil then
        Tell((L["Not sent here: %s"]):format(text), "shown", slot)
    else
        Tell(note, "no")
    end
end

-- The game told our addon off right after a callout, or after its keys were set
function ns.CalloutBlocked(what)
    if doing ~= "keys" then
        lastText = nil
        return Tell(L["The game did not take the message"], "no")
    end
    -- A fight began under our hands: the keys are set after it
    if InCombatLockdown() then
        boundAs = nil
        return binder:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
    -- Refused outside of one, they are left alone until other keys are wanted
    if not refused then
        refused = true
        ns.Say("the game lets this addon set no keys (%s). Its own key bindings have them too, under BG WinRate.", tostring(what))
    end
end

--------------------------------------------------------------------------------------
-- The base the places are of
--------------------------------------------------------------------------------------

function ns.CalloutSide() return side end

function ns.SetCalloutSide(which)
    side = which == "theirs" and "theirs" or "ours"
    for _, each in ipairs(pads) do each.Side() end
end

--------------------------------------------------------------------------------------
-- The keys
--------------------------------------------------------------------------------------

local held = {}                -- [slot] = when its key went down

-- Bindings.xml: every key of ours comes here, going down and coming up. A place is told
-- as its key comes up: of their carrier after a tap, of ours when it was held.
function BGWinRate_Callout(slot, keystate)
    local down = keystate == "down"
    seen[down and "down" or "up"] = seen[down and "down" or "up"] + 1
    if not (Live() or trying or testing) or not ns.CalloutName(slot) then return end
    if slot == SWITCH then
        if down then ns.SetCalloutSide(side == "ours" and "theirs" or "ours") end
        return
    end
    if slot > #PLACES then
        if down then ns.Callout(slot) end
        return
    end
    for _, each in ipairs(pads) do each.Press(slot, down) end
    if down then
        held[slot] = GetTime()
    elseif held[slot] then
        local own = GetTime() - held[slot] >= HOLD
        held[slot] = nil
        ns.Callout(slot, own)
    end
end

for slot = 1, SLOTS do
    _G["BINDING_NAME_BGWINRATE_CALLOUT" .. slot] = ("%s: %s"):format(ns.MapName("Warsong Gulch"), ns.CalloutName(slot))
end

-- Our keys over the game's, while the callouts are of use; the game's own again after
local function Bind()
    local want = {}
    if Live() or trying or testing then
        for slot = 1, SLOTS do
            if Key(slot) ~= "" then want[#want + 1] = slot .. "=" .. Key(slot) end
        end
    end
    want = table.concat(want, " ")
    if want == boundAs then return end
    -- The game lets nobody touch the keys in a fight
    if InCombatLockdown() then return binder:RegisterEvent("PLAYER_REGEN_ENABLED") end
    -- Written down first: should the game refuse, CalloutBlocked takes it back
    boundAs = want
    doing, ns.callingAt = "keys", GetTime()
    ClearOverrideBindings(binder)
    if want == "" then return end
    for slot = 1, SLOTS do
        if Key(slot) ~= "" then SetOverrideBinding(binder, true, Key(slot), "BGWINRATE_CALLOUT" .. slot) end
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
-- outside Warsong Gulch, and inside it everything is as it always is
function ns.TestCallouts(on)
    testing = on and true or false
    ns.UpdateCallouts()
end

function ns.TestingCallouts() return testing end

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

local WIDTH, EDGE, GAP = 380, 6, 4
local PLACE_HEIGHT, PHRASE_HEIGHT, STRIP = 34, 24, 20
local HEIGHT = EDGE + PLACE_HEIGHT + GAP + PHRASE_HEIGHT + STRIP + 2
local SWITCH_WIDTH = 44        -- of the banner beside the buttons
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

local function PadButton(parent, slot, width, height)
    local place = slot <= #PLACES
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    T.Gradient(button, "BACKGROUND", 1, "VERTICAL", C.card, 1, C.lift, 1):SetAllPoints(button)
    -- A place of a base wears its colour: a breath of it all over, a line along the head
    local wash, stripe
    if place and slot ~= MID then
        wash = T.Solid(button, C.gold, "BACKGROUND", 2, 0.12)
        wash:SetAllPoints(button)
        stripe = T.Solid(button, C.gold, "ARTWORK")
        stripe:SetHeight(2)
        stripe:SetPoint("TOPLEFT", 1, -1)
        stripe:SetPoint("TOPRIGHT", -1, -1)
    end
    function button.Tint(color)
        if not wash then return end
        wash:SetColorTexture(color[1], color[2], color[3], 0.12)
        stripe:SetColorTexture(color[1], color[2], color[3], 0.9)
    end
    local lit = T.Solid(button, C.gold, "BACKGROUND", 3, 0.3)
    lit:SetAllPoints(button)
    lit:Hide()
    local border = T.Border(button, C.raised)
    T.Sheen(button, 0.10)
    local label = T.Text(button, place and 13 or 12, C.text, true, "CENTER")
    label:SetPoint("CENTER", 0, place and -5 or 0)
    label:SetText(ns.CalloutName(slot))
    -- Its key, small: over the name of a place, in the corner of a phrase
    button.key = T.Text(button, 9, C.faint, false, place and "CENTER" or "RIGHT")
    button.key:SetPoint(place and "TOP" or "TOPRIGHT", place and 0 or -3, place and -5 or -3)
    -- Along the foot of a place, while its key is held: full, and it speaks of our carrier
    local bar = T.Solid(button, C.gold, "ARTWORK")
    bar:SetHeight(2)
    bar:SetPoint("BOTTOMLEFT", 1, 1)
    bar:Hide()

    local over, pressed = false, false
    local function Edge()
        border.Color(pressed and C.gold or over and C.dim or C.raised)
    end
    function button.Press(on)
        pressed = on
        Edge()
        bar:SetShown(on)
        if not on then
            lit:Hide()
            return button:SetScript("OnUpdate", nil)
        end
        local since = 0
        bar:SetWidth(1)
        button:SetScript("OnUpdate", function(_, elapsed)
            since = since + elapsed
            if since >= STUCK then return button.Press(false) end
            bar:SetWidth(math.max(1, (width - 2) * math.min(1, since / HOLD)))
            if since >= HOLD and not lit:IsShown() then
                local _, ours = Colours()
                lit:SetColorTexture(ours[1], ours[2], ours[3], 0.3)
                lit:Show()
            end
        end)
    end
    -- Lit for a moment in the colour of the team that was spoken of
    local flashes = 0
    function button.Flash(color)
        flashes = flashes + 1
        local mine = flashes
        lit:SetColorTexture(color[1], color[2], color[3], 0.4)
        lit:Show()
        C_Timer.After(0.4, function()
            if flashes == mine and not pressed then lit:Hide() end
        end)
    end

    button:SetScript("OnEnter", function(self)
        over = true
        Edge()
        local theirs, ours = Colours()
        -- Under the pad, not over its other buttons
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(ns.CalloutName(slot), 1, 1, 1)
        if place then
            GameTooltip:AddLine(L["Click, or tap the key"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(ns.CalloutText(slot), theirs[1], theirs[2], theirs[3])
            GameTooltip:AddLine(L["Right-click, or hold the key"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(ns.CalloutText(slot, true), ours[1], ours[2], ours[3])
        else
            local text, why = ns.CalloutText(slot)
            GameTooltip:AddLine(text or why, 1, 0.82, 0, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Key(slot) ~= "" and (L["Key: %s"]):format(Key(slot)) or L["No key yet. /bgwr options, Callouts"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        over = false
        Edge()
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(_, which)
        ns.Callout(slot, place and which == "RightButton")
    end)
    return button
end

-- Beside the places: the banner of the faction whose base they are of now, red for the
-- Horde and blue for the Alliance. A click goes to the other base, as its key does.
local function SwitchButton(parent, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(SWITCH_WIDTH, height)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    T.Gradient(button, "BACKGROUND", 1, "VERTICAL", C.card, 1, C.lift, 1):SetAllPoints(button)
    local wash = T.Solid(button, C.gold, "BACKGROUND", 2, 0.25)
    wash:SetAllPoints(button)
    local border = T.Border(button, C.raised)
    T.Sheen(button, 0.10)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(30, 30)
    button.icon:SetPoint("TOP", 0, -5)
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.label = T.Text(button, 11, C.text, true, "CENTER")
    button.label:SetPoint("TOP", button.icon, "BOTTOM", 0, -3)
    button.key = T.Text(button, 9, C.faint, false, "CENTER")
    button.key:SetPoint("BOTTOM", 0, 3)

    local over, shade = false, C.raised
    local function Edge()
        border.Color(over and C.text or shade)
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
        wash:SetColorTexture(color[1], color[2], color[3], 0.25)
        Edge()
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
    button:SetScript("OnClick", function()
        ns.SetCalloutSide(side == "ours" and "theirs" or "ours")
    end)
    return button
end

-- A pad of its own each time: the one on the screen, and a sample for the settings
function ns.CalloutPad(parent, name)
    local new = T.Panel(parent, name, WIDTH, HEIGHT)
    new.slots = {}
    local left = EDGE + SWITCH_WIDTH + GAP         -- the buttons begin after the banner
    local function Row(first, last, y, height)
        local count = last - first + 1
        local width = (WIDTH - EDGE - left - (count - 1) * GAP) / count
        for slot = first, last do
            local button = PadButton(new, slot, width, height)
            button:SetPoint("TOPLEFT", left + (slot - first) * (width + GAP), y)
            new.slots[slot] = button
        end
    end
    Row(1, #PLACES, -EDGE, PLACE_HEIGHT)
    Row(#PLACES + 1, BUTTONS, -EDGE - PLACE_HEIGHT - GAP, PHRASE_HEIGHT)

    new.switch = SwitchButton(new, PLACE_HEIGHT + GAP + PHRASE_HEIGHT)
    new.switch:SetPoint("TOPLEFT", EDGE, -EDGE)
    -- The banner is of the base chosen, and the places wear its colour
    function new.Side()
        local theirs, ours = Colours()
        local color = side == "theirs" and theirs or ours
        new.switch.Side(side, color)
        for slot = 1, #PLACES do new.slots[slot].Tint(color) end
    end

    -- Under the buttons: how they are used, and for a moment what was just said
    local strip = T.Text(new, 11, C.dim, false, "CENTER")
    strip:SetFont(STANDARD_TEXT_FONT, 11, "")           -- a name may have any letter
    strip:SetPoint("BOTTOM", 0, 6)
    strip:SetWidth(WIDTH - 2 * EDGE)
    strip:SetWordWrap(false)
    new.strip = strip
    -- Of the mouse, until a place has a key: then of the key
    local function Hint()
        for slot = 1, #PLACES do
            if Key(slot) ~= "" then return L["Tap: their carrier is there. Hold: ours goes there."] end
        end
        return L["Click: their carrier is there. Right-click: ours goes there."]
    end
    local quiet = true             -- the strip shows the hint, not what was said
    strip:SetText(Hint())

    local told = 0
    -- kind: "their" or "own" for words sent, "shown" for words only shown, "no" for why not
    function new.Tell(text, kind, slot)
        told = told + 1
        local mine = told
        local theirs, ours = Colours()
        quiet = false
        strip:SetText(text)
        strip:SetTextColor(unpack(kind == "no" and C.gold or kind == "shown" and C.dim or C.text))
        if slot and kind ~= "no" then new.slots[slot].Flash(kind == "own" and ours or kind == "their" and theirs or C.dim) end
        C_Timer.After(SHOWN, function()
            if told ~= mine then return end
            quiet = true
            strip:SetText(Hint())
            strip:SetTextColor(unpack(C.dim))
        end)
    end
    function new.Press(slot, on)
        new.slots[slot].Press(on)
    end
    function new.Sync()
        for slot, button in ipairs(new.slots) do button.key:SetText(Short(Key(slot))) end
        new.switch.key:SetText(Short(Key(SWITCH)))
        new.Side()
        if quiet then strip:SetText(Hint()) end
    end
    new.Side()
    pads[#pads + 1] = new
    return new
end

-- Under the team line, or in its place while that is not shown
local function Place()
    local line = ns.TeamLine and ns.TeamLine()
    pad:ClearAllPoints()
    if not line then
        pad:SetPoint("TOP", UIParent, "TOP", 0, -186)
    elseif line:IsShown() then
        pad:SetPoint("TOP", line, "BOTTOM", 0, -4)
    else
        pad:SetPoint("TOP", line, "TOP")
    end
end

function ns.UpdateCallouts()
    if not opt then return end
    Bind()
    local show = Live() and opt.calloutPad or testing
    if show and not pad then
        pad = ns.CalloutPad(UIParent, "BGWinRateCallouts")
        pad:SetFrameStrata("MEDIUM")
        pad:SetClampedToScreen(true)
        -- Beside it while it is tried: ends the test
        pad.close = T.IconButton(pad, "Close", 22, function() ns.TestCallouts(false) end)
        pad.close:SetPoint("TOPLEFT", pad, "TOPRIGHT", 4, 0)
    end
    if not pad then return end
    if show then
        Place()
        pad.Sync()
        pad.close:SetShown(Sample())
    end
    pad:SetShown(show)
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
    ns.Say("callouts %s, in Warsong Gulch %s, group of the battleground %s, chat held back %s, restriction %s",
        opt.callouts and "on" or "off", tostring(InGulch()), tostring(Read(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)),
        tostring(Read(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)),
        tostring(Read(C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState, chat)))
    ns.Say("  keys: %s; bound now: %s; seen going down %d, coming up %d%s",
        #keys > 0 and table.concat(keys, ", ") or "none set", boundAs ~= "" and boundAs or "none", seen.down, seen.up,
        testing and "; the pad is being tried" or "")
    ns.Say("  carriers: theirs %s, ours %s", tostring(theirs), tostring(ours))
    -- For the battlegrounds to come: can the place we stand in be read?
    local map = Read(C_Map and C_Map.GetBestMapForUnit, "player")
    ns.Say("  here: subzone %s, minimap %s, map %s, position %s",
        tostring(Read(GetSubZoneText)), tostring(Read(GetMinimapZoneText)), tostring(map), Position(map))
end

binder:RegisterEvent("PLAYER_ENTERING_WORLD")
binder:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_ENABLED" then self:UnregisterEvent(event) end
    -- A test of the pad ends with the place it was begun in, and a match begins at home
    if event == "PLAYER_ENTERING_WORLD" then
        testing = false
        ns.SetCalloutSide("ours")
    end
    ns.UpdateCallouts()
end)

function ns.InitCallouts(options)
    opt = options
    -- The team line comes and goes, and with it the place of the pad. And keys of ours
    -- still bound are looked at until they are given back, whatever the game told.
    C_Timer.NewTicker(1, function()
        if ns.InBattleground() or pad and pad:IsShown() or boundAs ~= "" then ns.UpdateCallouts() end
    end)
    ns.UpdateCallouts()
end
