-- Quick callouts in Arathi Basin: one press tells the team how many come to a node.
--
-- A pad under the team line, as that of Warsong Gulch is in its battleground. In its head
-- stand the five nodes. One of them is chosen, by a click or by its key, and stays chosen:
-- the buttons under the head speak of it. Six tell that enemies come there, the first
-- without a number and the others with one, and four say a phrase. So who guards a node
-- chooses it once, and then tells of it with one press each time. A right click on a
-- node, or its key with Shift, tells at once that enemies come there and leaves the node
-- chosen as it is: for what is seen on the way.
--
-- A match begins with no node chosen, and the buttons send nothing until one is: a word
-- about the wrong node is worse than none.
--
-- As in Warsong Gulch the game sends the words itself, from buttons of its own kind that
-- run a macro (see Callouts.lua). What such a button does can be changed only out of a
-- fight. So every button has its words for all five nodes laid on it beforehand, and a
-- node is chosen by a snippet the game runs itself, in a fight too.
--
-- The keys are set in the settings and are bound while we are in Arathi Basin only.
--
-- /bgwr say test ab   the pad on the screen wherever we are, or off it again

local _, ns = ...
local L = ns.L
local T = ns.Theme
local C = T.color
local K = ns.PadKit            -- what this pad has in common with that of Warsong Gulch

local NODES = { L["ST"], L["LM"], L["BS"], L["GM"], L["Farm"] }
local COUNTS = { L["Inc"], "1", "2", "3", "4", "5+" }      -- enemies come: so many, or the first, no number
local PHRASES = { L["Safe"], L["Help"], L["Taken"], L["Attack"] }
local SENTENCES = { L["{node} safe"], L["{node} needs help"], L["{node} taken"], L["Attack {node}"] }
local SAYS = #COUNTS + #PHRASES           -- the buttons that speak of the node chosen
local SAFE = #COUNTS + 1                  -- of them the one that speaks of our team
local SLOTS = #NODES + SAYS               -- a button and a key each: the nodes, then those
ns.ARATHI_SLOTS = SLOTS

local opt
local pads = {}                -- the pad on the screen and the one in the settings
local pad                      -- of them, the one on the screen: its buttons are the game's
local broken = false           -- the game did not let that pad be made: said once
local trying = false           -- the settings show the keys: they work there, to be tried
local testing = false          -- the pad is tried on the screen, wherever we are
local node                     -- the node chosen, 1 to 5; none as a match begins
local binder = CreateFrame("Frame")
local boundAs = ""             -- the keys bound now, as one text; nil when not known

function ns.ArathiName(slot)
    return NODES[slot] or COUNTS[slot - #NODES] or PHRASES[slot - #NODES - #COUNTS]
end

local function Key(slot)
    return opt["arathiKey" .. slot] or ""
end

local function InBasin()
    return ns.InBattleground() and ns.Plain((select(8, GetInstanceInfo()))) == ns.MapID("Arathi Basin")
end

-- Are words sent now? Elsewhere they are only shown
local function Live()
    return opt ~= nil and opt.callouts and ns.IsEnabled() and InBasin() or false
end

--------------------------------------------------------------------------------------
-- What is said
--------------------------------------------------------------------------------------

-- Of a node: `what` 1 that enemies come there, 2 to 6 how many, and then a phrase
function ns.ArathiText(n, what)
    local name = NODES[n]
    if what == 1 then return K.Fill(L["Inc {node}"], { node = name }) end
    if what <= #COUNTS then return K.Fill(L["Inc {node}: {count}"], { node = name, count = COUNTS[what] }) end
    return K.Fill(SENTENCES[what - #COUNTS], { node = name })
end

-- kind: "their" or "own" for words sent, by the team they speak of; "shown" for words
-- only shown; "no" for why there are none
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
local function Show(n, what, slot)
    if not n then return Tell(L["Choose a node first"], "no") end
    Tell((L["Not sent here: %s"]):format(ns.ArathiText(n, what)), "shown", slot)
end

--------------------------------------------------------------------------------------
-- The words on the buttons of the pad, for the game to send
--------------------------------------------------------------------------------------

-- A node says for the right button that enemies come there. Every other button gets its
-- words for all five nodes, and of them those of the node chosen are what a click sends.
local function Bake()
    if not pad or InCombatLockdown() then return end
    local armed = Live() and ns.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) == true
    local function Line(n, what)
        return armed and K.SLASH .. " " .. ns.ArathiText(n, what) or nil
    end
    K.Set(pad.says[1], "node", node)
    for n, button in ipairs(pad.tabs) do K.Set(button, K.RIGHT, Line(n, 1)) end
    for what, button in ipairs(pad.says) do
        for n = 1, #NODES do K.Set(button, "node" .. n, Line(n, what)) end
        K.Set(button, "macrotext", node and button:GetAttribute("node" .. node) or nil)
    end
end

-- Run by the game itself at a click on a node with the left button, or at its key, in a
-- fight too: the buttons take their words for that node, and the first of them tells which
local PICK = [[
    if down or button ~= "LeftButton" then return end
    for what = 1, %d do
        local say = self:GetFrameRef("say" .. what)
        say:SetAttribute("macrotext", say:GetAttribute("node%d"))
    end
    self:GetFrameRef("say1"):SetAttribute("node", %d)
]]

--------------------------------------------------------------------------------------
-- The node chosen
--------------------------------------------------------------------------------------

function ns.ArathiNode() return node end

-- Every pad shows it
local function Chosen(n)
    node = n
    for _, each in ipairs(pads) do each.Node() end
end

-- From the addon: a node of the settings' sample, or a match that begins with none. In a
-- fight only the nodes of the pad itself choose, and their keys: the game's own doing.
function ns.SetArathiNode(n)
    if pad and InCombatLockdown() then return end
    Chosen(n)
    Bake()
end

--------------------------------------------------------------------------------------
-- The keys
--------------------------------------------------------------------------------------

-- Our keys over the game's, while the callouts are of use; the game's own again after.
-- A key clicks its button of the pad: with the left button, and for a node with Shift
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
    -- Written down first: should the game refuse, ArathiBlocked takes it back
    boundAs = want
    ns.callingAt = GetTime()
    ClearOverrideBindings(binder)
    if want == "" then return end
    local set = {}
    for slot = 1, SLOTS do set[Key(slot)] = true end
    for slot = 1, SLOTS do
        local key = Key(slot)
        if key ~= "" then
            local name = slot <= #NODES and "BGWinRateArathiNode" .. slot or "BGWinRateArathiSay" .. (slot - #NODES)
            SetOverrideBindingClick(binder, true, key, name, "LeftButton")
            -- Not a key the player set for another button
            local shifted = slot <= #NODES and K.Shifted(key)
            if shifted and not set[shifted] then SetOverrideBindingClick(binder, true, shifted, name, "RightButton") end
        end
    end
end

-- The game told our addon off as a fight began under our hands: the keys are set again after
function ns.ArathiBlocked()
    boundAs = nil
end

-- A key is one button's: who had it before loses it
function ns.SetArathiKey(slot, key)
    for other = 1, SLOTS do
        if key ~= "" and Key(other) == key then opt["arathiKey" .. other] = "" end
    end
    opt["arathiKey" .. slot] = key
    ns.UpdateArathi()
end

-- While the settings show the keys they work anywhere, to be tried
function ns.TryArathi(on)
    trying = on and true or false
    ns.UpdateArathi()
end

-- The pad on the screen wherever we are, with its keys, to be tried: nothing is sent
-- outside Arathi Basin. One pad is tried at a time.
function ns.TestArathi(on)
    testing = on and true or false
    if testing and ns.TestingCallouts() then ns.TestCallouts(false) end
    ns.UpdateArathi()
end

function ns.TestingArathi() return testing end

--------------------------------------------------------------------------------------
-- The pad
--------------------------------------------------------------------------------------

-- From the top: a head with the five nodes, of which the one chosen is lit and wears gold;
-- the six that tell how many come, in one row; the four phrases in one row; and a foot
-- that names the node chosen or, for a moment, what was just said. As wide as the team
-- line it stands under.
local WIDTH, EDGE = K.WIDTH, K.EDGE
local HEIGHT = 114
local HEAD = 28                -- the head, and a node in it
local NODE_WIDTH, NODE_GAP = 72, 1
local COUNT_TOP, COUNT_WIDTH, COUNT_HEIGHT, COUNT_GAP = 31, 59, 34, 2
local PHRASE_TOP, PHRASE_WIDTH, PHRASE_HEIGHT, PHRASE_GAP = 68, 88, 24, 4
local FOOT = 95                -- where the foot begins

local function KeyLine(slot)
    return Key(slot) ~= "" and (L["Key: %s"]):format(Key(slot)) or L["No key yet. /bgwr options, Callouts"]
end

-- A node in the head. `secure`: a button of the game's own kind, where the game itself
-- changes the other buttons with it. Else one of the addon's, for the sample.
local function NodeButton(parent, n, secure)
    local button = CreateFrame("Button", secure and "BGWinRateArathiNode" .. n or nil, parent,
        secure and "SecureActionButtonTemplate,SecureHandlerBaseTemplate" or nil)
    button:SetSize(NODE_WIDTH, HEAD)
    if secure then
        button:RegisterForClicks("AnyUp")
        button:SetAttribute("useOnKeyDown", false)
        -- The right button runs a macro, whatever keys are held with it: the key of a
        -- node with Shift is such a click. The left one does nothing of itself: PICK chooses
        button:SetAttribute("*type2", "macro")
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    -- No ground and no colour until it is chosen
    K.Face(button, NODES[n], "beside")
    button:SetScript("OnEnter", function()
        button.Over(true)
        local theirs = K.Colours()
        -- Under the pad, not over its other buttons
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(NODES[n], 1, 1, 1)
        GameTooltip:AddLine(L["Click, or the key"], 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L["The buttons speak of this node"], 1, 0.82, 0, true)
        GameTooltip:AddLine(L["Right-click, or Shift and the key"], 0.6, 0.6, 0.6)
        GameTooltip:AddLine(ns.ArathiText(n, 1), theirs[1], theirs[2], theirs[3])
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(KeyLine(n), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        button.Over(false)
        GameTooltip:Hide()
    end)
    if secure then
        SecureHandlerWrapScript(button, "OnClick", button, PICK:format(SAYS, n, n))
        -- The click itself is the game's. After a right one: what was sent, or would have been.
        button:SetScript("PostClick", function(_, which, down)
            if down or which ~= "RightButton" then return end
            local line = button:GetAttribute(K.RIGHT)
            if type(line) ~= "string" then return Show(n, 1, n) end
            Tell(line:sub(#K.SLASH + 2), "their", n)
        end)
    else
        button:SetScript("OnClick", function(_, which)
            if which == "RightButton" then return Show(n, 1, n) end
            ns.SetArathiNode(n)
        end)
    end
    return button
end

-- A button that speaks of the node chosen: how many come, or a phrase
local function SayButton(parent, what, secure)
    local count, slot = what <= #COUNTS, #NODES + what
    local button = CreateFrame("Button", secure and "BGWinRateArathiSay" .. what or nil, parent, secure and "SecureActionButtonTemplate" or nil)
    button:SetSize(count and COUNT_WIDTH or PHRASE_WIDTH, count and COUNT_HEIGHT or PHRASE_HEIGHT)
    if secure then
        button:RegisterForClicks("AnyUp")
        button:SetAttribute("useOnKeyDown", false)
        button:SetAttribute("type", "macro")
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    -- A flat field, lighter for a number than for a phrase
    K.Face(button, ns.ArathiName(slot), count and "over" or "left", count and C.cardTop or C.card, PHRASE_WIDTH - 13)
    -- What the game sends for a click on it now, if it sends at all
    local function Sends()
        local line = secure and button:GetAttribute("macrotext")
        return type(line) == "string" and line:sub(#K.SLASH + 2) or nil
    end
    button:SetScript("OnEnter", function()
        button.Over(true)
        GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
        GameTooltip:SetText(ns.ArathiName(slot), 1, 1, 1)
        GameTooltip:AddLine(Sends() or node and ns.ArathiText(node, what) or L["Choose a node first"], 1, 0.82, 0, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(KeyLine(slot), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        button.Over(false)
        GameTooltip:Hide()
    end)
    if secure then
        -- The click itself is the game's. After it: what was sent, or what would have been.
        button:SetScript("PostClick", function(_, _, down)
            if down then return end
            local text = Sends()
            if not text then return Show(node, what, slot) end
            Tell(text, what == SAFE and "own" or "their", slot)
        end)
    else
        button:SetScript("OnClick", function() Show(node, what, slot) end)
    end
    return button
end

-- A pad of its own each time: the one on the screen, of the game's buttons (`secure`), and
-- a sample for the settings
function ns.ArathiPad(parent, name, secure)
    local new = T.Panel(parent, name, WIDTH, HEIGHT)
    new.tabs, new.says, new.slots = {}, {}, {}
    -- The head: a ground of its own from side to side, and the nodes on it
    local head = T.Solid(new, C.card, "BACKGROUND", -5)
    head:SetHeight(HEAD)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    for n = 1, #NODES do
        local button = NodeButton(new, n, secure)
        button:SetPoint("TOPLEFT", EDGE + (n - 1) * (NODE_WIDTH + NODE_GAP), -1)
        new.tabs[n], new.slots[n] = button, button
    end
    for what = 1, SAYS do
        local button = SayButton(new, what, secure)
        if what <= #COUNTS then
            button:SetPoint("TOPLEFT", EDGE + (what - 1) * (COUNT_WIDTH + COUNT_GAP), -COUNT_TOP)
        else
            button:SetPoint("TOPLEFT", EDGE + (what - #COUNTS - 1) * (PHRASE_WIDTH + PHRASE_GAP), -PHRASE_TOP)
        end
        new.says[what], new.slots[#NODES + what] = button, button
    end
    if secure then
        -- The buttons that speak, for PICK to find; and the first of them tells of the
        -- node the game chose
        for _, tab in ipairs(new.tabs) do
            for what, say in ipairs(new.says) do tab:SetFrameRef("say" .. what, say) end
        end
        new.says[1]:HookScript("OnAttributeChanged", function(_, attribute, value)
            if attribute == "node" and value ~= node then Chosen(value) end
        end)
    end

    -- The foot: what to do first, then the node the buttons speak of. Of the mouse, until
    -- a node has a key: then of the key
    local foot = K.Foot(new, FOOT, HEIGHT, function()
        local keyed = false
        for n = 1, #NODES do keyed = keyed or Key(n) ~= "" end
        if not node then
            return keyed and L["Press the key of a node first. With Shift: enemies come there."]
                or L["Click a node first. Right-click one: enemies come there."]
        end
        return K.Fill(keyed and L["Speaks of {node}. Shift and the key of a node: enemies come there."]
            or L["Speaks of {node}. Right-click a node: enemies come there."], { node = NODES[node] })
    end)
    new.strip = foot.strip
    function new.Tell(text, kind, slot)
        local theirs, ours = K.Colours()
        foot.Tell(text, kind == "no" and C.gold or kind == "shown" and C.dim or C.text)
        if slot and kind ~= "no" then new.slots[slot].Flash(kind == "own" and ours or kind == "their" and theirs or C.dim) end
    end
    -- The node chosen is lit and wears gold along its foot; the others are written dim
    function new.Node()
        for n, tab in ipairs(new.tabs) do
            local chosen = n == node
            tab.Field(chosen and C.lift or nil)
            tab.Tint(chosen and C.gold or nil)
            for _, text in ipairs({ tab.label, tab.alone }) do text:SetTextColor(unpack(chosen and C.text or C.dim)) end
        end
        foot.Sync()
    end
    function new.Sync()
        for slot, button in ipairs(new.slots) do button.Key(K.Short(Key(slot))) end
        -- Those that tell of enemies who come wear the colour of the other team
        local theirs = K.Colours()
        for what = 1, #COUNTS do new.says[what].Tint(theirs) end
        new.Node()
    end
    new.Sync()
    pads[#pads + 1] = new
    return new
end

function ns.UpdateArathi()
    if not opt then return end
    local live, fight = Live(), InCombatLockdown()
    local show = (live and opt.calloutPad or testing) and true or false
    -- Its buttons are what the keys press: the pad is made as soon as either is wanted
    if not pad and not broken and not fight and (live or testing or trying) then
        local ok, made = pcall(ns.ArathiPad, UIParent, "BGWinRateArathi", true)
        if not ok then
            broken = true
            return ns.Say("the callout pad of Arathi Basin could not be made: %s", tostring(made))
        end
        pad = made
        pad:Hide()
        pad:SetFrameStrata("MEDIUM")
        pad:SetClampedToScreen(true)
        -- Beside it while it is tried: ends the test
        pad.close = T.IconButton(pad, "Close", 22, function() ns.TestArathi(false) end)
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
        K.Place(pad)
        pad.close:SetShown(testing and not InBasin())
    end
    if show ~= pad:IsShown() then
        ns.callingAt = GetTime()
        pad:SetShown(show)
    end
end

--------------------------------------------------------------------------------------
-- Used by BGWinRate.lua
--------------------------------------------------------------------------------------

-- /bgwr say, after what Callouts.lua tells
function ns.ArathiStatus()
    local keys = {}
    for slot = 1, SLOTS do
        if Key(slot) ~= "" then keys[#keys + 1] = ("%s %s"):format(ns.ArathiName(slot), Key(slot)) end
    end
    ns.Say("  in Arathi Basin %s, node chosen %s; keys: %s; bound now: %s%s", tostring(InBasin()), node and NODES[node] or "none",
        #keys > 0 and table.concat(keys, ", ") or "none set", boundAs ~= "" and tostring(boundAs) or "none",
        testing and "; the pad is being tried" or "")
    -- What the game runs for one button of each kind, as a sample of them all
    ns.Say("  pad %s; %s sends: %s; a right click on %s sends: %s", pad and "made" or broken and "could not be made" or "not made yet",
        ns.ArathiName(#NODES + 4), tostring(pad and pad.says[4]:GetAttribute("macrotext") or "nothing"),
        NODES[2], tostring(pad and pad.tabs[2]:GetAttribute(K.RIGHT) or "nothing"))
end

binder:RegisterEvent("PLAYER_ENTERING_WORLD")
binder:RegisterEvent("PLAYER_REGEN_DISABLED")
binder:RegisterEvent("PLAYER_REGEN_ENABLED")
binder:SetScript("OnEvent", function(_, event)
    -- A test of the pad ends with the place it was begun in, and a match begins with no
    -- node chosen
    if event == "PLAYER_ENTERING_WORLD" then
        testing = false
        ns.SetArathiNode(nil)
    end
    ns.UpdateArathi()
end)

function ns.InitArathi(options)
    opt = options
    -- The team line comes and goes, and with it the place of the pad. And keys of ours
    -- still bound are looked at until they are given back.
    C_Timer.NewTicker(1, function()
        if ns.InBattleground() or pad and pad:IsShown() or boundAs ~= "" then ns.UpdateArathi() end
    end)
    ns.UpdateArathi()
end
