-- Quick callouts in a battleground of nodes: one press tells the team how many come to a node.
--
-- Such a battleground has a pad of its own under the team line, as Warsong Gulch has. In
-- its head stand the nodes. One of them is chosen, by a click or by its key, and stays
-- chosen: the buttons under the head speak of it. Six tell that enemies come there, the
-- first without a number and the others with one, and four say a phrase. So who guards a
-- node chooses it once, and then tells of it with one press each time. A right click on a
-- node, or its key with Shift, tells at once that enemies come there and leaves the node
-- chosen as it is: for what is seen on the way.
--
-- A match begins with no node chosen, and the buttons send nothing until one is: a word
-- about the wrong node is worse than none.
--
-- As in Warsong Gulch the game sends the words itself, from buttons of its own kind that
-- run a macro (see Callouts.lua). What such a button does can be changed only out of a
-- fight. So every button has its words for all the nodes laid on it beforehand, and a
-- node is chosen by a snippet the game runs itself, in a fight too.
--
-- The keys are set in the settings and are bound while we are in that battleground only.
--
-- Where a flag is carried to a node, as in Darkspear Islands, the pad has one row more,
-- under the phrases: that their flag carrier goes to the node chosen, that ours does, and
-- that the flag is up. The first two speak of the node chosen as all else does, and name
-- it on their face. Of the place the flag stands at, which none is carried to, they tell
-- that the carrier is there. That the flag is up is of no node, and needs none chosen.
--
-- /bgwr say test ab   the pad of Arathi Basin on the screen wherever we are, or off it again
-- /bgwr say test di   that of Darkspear Islands

local _, ns = ...
local L = ns.L
local T = ns.Theme
local C = T.color
local K = ns.PadKit            -- what these pads have in common with that of Warsong Gulch
local S = K.S                  -- what is sent, in the language of the callouts (see Callouts.lua)

local COUNTS = { L["Inc"], "1", "2", "3", "4", "5+" }      -- enemies come: so many, or the first, no number
local PHRASES = { L["Safe"], L["Help"], L["Taken"], L["Attack"] }
local SENTENCES = { "{node} safe", "{node} needs help", "{node} taken", "Attack {node}" }      -- to be taken from S
local TOLD = #COUNTS + #PHRASES           -- the buttons that speak of the node chosen, wherever there are nodes
local SAFE = #COUNTS + 1                  -- of them the one that speaks of our team
-- After them, where a flag is carried: that their carrier goes to the node chosen, that
-- ours does, and that the flag is up
local FLAG = { L["EFC"], L["Our FC"], L["Flag up"] }
local EFC, OURS, UP = TOLD + 1, TOLD + 2, TOLD + 3

-- From the top: a head with the nodes, of which the one chosen is lit and wears gold; the
-- six that tell how many come, in one row; the four phrases in one row; where a flag is
-- carried, the three of the flag in one row; and a foot that names the node chosen or, for
-- a moment, what was just said. As wide as the team line it stands under.
local WIDTH, EDGE = K.WIDTH, K.EDGE
local HEIGHT = 114
local HEAD = 28                -- the head, and a node in it
local NODE_WIDTH, NODE_GAP = 72, 1
local COUNT_TOP, COUNT_WIDTH, COUNT_HEIGHT, COUNT_GAP = 31, 59, 34, 2
local PHRASE_TOP, PHRASE_WIDTH, PHRASE_HEIGHT, PHRASE_GAP = 68, 88, 24, 4
local FOOT = 95                -- where the foot begins
local FLAG_TOP, FLAG_WIDTH, FLAG_HEIGHT, FLAG_GAP = 95, 120, 24, 2     -- the row of the flag, under the phrases
local FLAG_DROP = FLAG_HEIGHT + 3         -- the foot stands so much lower for that row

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

-- One for each such battleground, in the order of the settings
ns.NodePads = {}

-- The pad of one battleground, its keys and all that is asked of them. `spec`: id, which
-- names its frames; map, as BGWinRate.lua names the battleground; nodes, their names in
-- English, in the order of the head; option, which with a number names the key of a button
-- in the settings; word, which /bgwr say test takes for it; caption and legend, for the settings;
-- flag, where one is carried: how many of the nodes it is carried to, which are the first
-- ones; it stands at the others
local function Kind(spec)
    local kind = { map = spec.map, option = spec.option, word = spec.word, caption = spec.caption, legend = spec.legend }
    local NODES = {}               -- their names on the buttons
    for n, name in ipairs(spec.nodes) do NODES[n] = L[name] end
    local BASES = spec.flag or 0              -- the nodes a flag is carried to
    local SAYS = TOLD + (spec.flag and #FLAG or 0)    -- the buttons that speak
    local DROP = spec.flag and FLAG_DROP or 0
    -- A button and a key each: the nodes, then those that speak
    local SLOTS = #NODES + SAYS
    kind.height = HEIGHT + DROP
    local NAME = "BGWinRate" .. spec.id       -- of the pad on the screen, and the first part of its buttons' names
    kind.slots = SLOTS

    local opt
    local pads = {}                -- the pad on the screen and the one in the settings
    local pad                      -- of them, the one on the screen: its buttons are the game's
    local broken = false           -- the game did not let that pad be made: said once
    local trying = false           -- the settings show the keys: they work there, to be tried
    local testing = false          -- the pad is tried on the screen, wherever we are
    local node                     -- the node chosen; none as a match begins
    local binder = CreateFrame("Frame")
    local boundAs = ""             -- the keys bound now, as one text; nil when not known

    function kind.Name(slot)
        if slot <= #NODES then return NODES[slot] end
        local what = slot - #NODES
        return COUNTS[what] or PHRASES[what - #COUNTS] or FLAG[what - TOLD]
    end

    -- The button of a slot, as the game knows it
    local function Button(slot)
        if slot <= #NODES then return NAME .. "Node" .. slot end
        return NAME .. "Say" .. (slot - #NODES)
    end

    local function Key(slot)
        return opt[spec.option .. slot] or ""
    end

    local function Here()
        return ns.InBattleground() and ns.Plain((select(8, GetInstanceInfo()))) == ns.MapID(spec.map)
    end

    -- Are words sent now? Elsewhere they are only shown
    local function Live()
        return opt ~= nil and opt.callouts and ns.IsEnabled() and Here() or false
    end

    ----------------------------------------------------------------------------------
    -- What is said
    ----------------------------------------------------------------------------------

    -- Of a node: `what` 1 that enemies come there, 2 to 6 how many, and then a phrase. And
    -- of the flag: that a carrier goes to that node, theirs or ours, or is there where none
    -- is carried to, at the place the flag stands at; and that the flag is up, of no node
    function kind.Text(n, what)
        if what == UP then return S["Flag is up - get it"] end
        local name = n and S[spec.nodes[n]]
        if what == EFC then
            return K.Fill(n <= BASES and S["EFC going {node}"] or S["EFC: {place}"], { node = name, place = name })
        end
        if what == OURS then
            return K.Fill(n <= BASES and S["Our FC going {place} - escort"] or S["Our FC at {place} - help"], { place = name })
        end
        if what == 1 then return K.Fill(S["Inc {node}"], { node = name }) end
        if what <= #COUNTS then return K.Fill(S["Inc {node}: {count}"], { node = name, count = COUNTS[what] }) end
        return K.Fill(S[SENTENCES[what - #COUNTS]], { node = name })
    end

    -- Whose team a button that speaks tells of: ours where we are safe, where our carrier
    -- is, and of a flag that is up, which is ours to fetch
    local function Whose(what)
        return (what == SAFE or what == OURS or what == UP) and "own" or "their"
    end

    -- The face of a button that speaks. One of a carrier names the node `n` it speaks of
    local function Label(what, n)
        local name = kind.Name(#NODES + what)
        if n and (what == EFC or what == OURS) then return ("%s: %s"):format(name, NODES[n]) end
        return name
    end

    -- how: "their" or "own" for words sent, by the team they speak of; "shown" for words
    -- only shown; "no" for why there are none
    local function Tell(text, how, slot)
        local shown = false
        for _, each in ipairs(pads) do
            each.Tell(text, how, slot)
            shown = shown or each:IsVisible()
        end
        -- With no pad to read it on, what went wrong is told in chat
        if how == "no" and not shown then ns.Say("%s", text) end
    end

    -- A button where nothing is sent, as on the sample of the settings: the words are shown
    local function Show(n, what, slot)
        if not n and what ~= UP then return Tell(L["Choose a node first"], "no") end
        Tell((L["Not sent here: %s"]):format(kind.Text(n, what)), "shown", slot)
    end

    ----------------------------------------------------------------------------------
    -- The words on the buttons of the pad, for the game to send
    ----------------------------------------------------------------------------------

    -- A node says for the right button that enemies come there. Every other button gets
    -- its words for all the nodes, and of them those of the node chosen are what a click
    -- sends. That the flag is up is of no node: it is sent with none chosen too.
    local function Bake()
        if not pad or InCombatLockdown() then return end
        local armed = Live() and ns.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) == true
        local function Line(n, what)
            return armed and K.SLASH .. " " .. kind.Text(n, what) or nil
        end
        K.Set(pad.says[1], "node", node)
        for n, button in ipairs(pad.tabs) do K.Set(button, K.RIGHT, Line(n, 1)) end
        for what, button in ipairs(pad.says) do
            for n = 1, #NODES do K.Set(button, "node" .. n, Line(n, what)) end
            K.Set(button, "macrotext", (node or what == UP) and button:GetAttribute("node" .. (node or 1)) or nil)
        end
    end

    ----------------------------------------------------------------------------------
    -- The node chosen
    ----------------------------------------------------------------------------------

    function kind.Node() return node end

    -- Every pad shows it
    local function Chosen(n)
        node = n
        for _, each in ipairs(pads) do each.Node() end
    end

    -- From the addon: a node of the settings' sample, or a match that begins with none. In a
    -- fight only the nodes of the pad itself choose, and their keys: the game's own doing.
    function kind.SetNode(n)
        if pad and InCombatLockdown() then return end
        Chosen(n)
        Bake()
    end

    ----------------------------------------------------------------------------------
    -- The keys
    ----------------------------------------------------------------------------------

    -- Our keys over the game's, while the callouts are of use; the game's own again after.
    -- A key clicks its button of the pad: with the left button, and with Shift held with
    -- the right one where that says another thing: on a node.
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
        -- Written down first: should the game refuse, Blocked takes it back
        boundAs = want
        ns.callingAt = GetTime()
        ClearOverrideBindings(binder)
        if want == "" then return end
        local set = {}
        for slot = 1, SLOTS do set[Key(slot)] = true end
        for slot = 1, SLOTS do
            local key = Key(slot)
            if key ~= "" then
                local name = Button(slot)
                SetOverrideBindingClick(binder, true, key, name, "LeftButton")
                -- Not a key the player set for another button
                local shifted = slot <= #NODES and K.Shifted(key)
                if shifted and not set[shifted] then SetOverrideBindingClick(binder, true, shifted, name, "RightButton") end
            end
        end
    end

    -- The game told our addon off as a fight began under our hands: the keys are set again after
    function kind.Blocked()
        boundAs = nil
    end

    -- A key is one button's: who had it before loses it
    function kind.SetKey(slot, key)
        for other = 1, SLOTS do
            if key ~= "" and Key(other) == key then opt[spec.option .. other] = "" end
        end
        opt[spec.option .. slot] = key
        kind.Update()
    end

    -- While the settings show the keys they work anywhere, to be tried
    function kind.Try(on)
        trying = on and true or false
        kind.Update()
    end

    -- The pad on the screen wherever we are, with its keys, to be tried: nothing is sent
    -- outside its battleground. One pad is tried at a time: any other gives way.
    function kind.Test(on)
        testing = on and true or false
        if testing then
            if ns.TestingCallouts() then ns.TestCallouts(false) end
            for _, other in ipairs(ns.NodePads) do
                if other ~= kind and other.Testing() then other.Test(false) end
            end
        end
        kind.Update()
    end

    function kind.Testing() return testing end

    ----------------------------------------------------------------------------------
    -- The pad
    ----------------------------------------------------------------------------------

    local function KeyLine(slot)
        return Key(slot) ~= "" and (L["Key: %s"]):format(Key(slot)) or L["No key yet. /bgwr options, Callouts"]
    end

    -- A node in the head. `secure`: a button of the game's own kind, where the game itself
    -- changes the other buttons with it. Else one of the addon's, for the sample.
    local function NodeButton(parent, n, secure)
        local button = CreateFrame("Button", secure and NAME .. "Node" .. n or nil, parent,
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
            GameTooltip:AddLine(kind.Text(n, 1), theirs[1], theirs[2], theirs[3])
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
                kind.SetNode(n)
            end)
        end
        return button
    end

    -- A button that speaks of the node chosen: how many come, a phrase, or of the flag
    local function SayButton(parent, what, secure)
        local count, flag, slot = what <= #COUNTS, what > TOLD, #NODES + what
        local button = CreateFrame("Button", secure and NAME .. "Say" .. what or nil, parent, secure and "SecureActionButtonTemplate" or nil)
        button:SetSize(count and COUNT_WIDTH or flag and FLAG_WIDTH or PHRASE_WIDTH,
            count and COUNT_HEIGHT or flag and FLAG_HEIGHT or PHRASE_HEIGHT)
        if secure then
            button:RegisterForClicks("AnyUp")
            button:SetAttribute("useOnKeyDown", false)
            button:SetAttribute("type", "macro")
        else
            button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        end
        -- A flat field, lighter for a number than for a phrase. One of the flag is as a
        -- phrase, over a band for the colour of the team it speaks of, and comes to name
        -- every node
        if flag then
            local names = {}
            for n = 0, #NODES do names[n + 1] = Label(what, n > 0 and n or nil) end
            K.Face(button, kind.Name(slot), "lined", C.card, FLAG_WIDTH - 13, nil, names)
        else
            K.Face(button, kind.Name(slot), count and "over" or "left", count and C.cardTop or C.card, PHRASE_WIDTH - 13)
        end
        -- What the game sends for a click on it now, if it sends at all
        local function Sends()
            local line = secure and button:GetAttribute("macrotext")
            return type(line) == "string" and line:sub(#K.SLASH + 2) or nil
        end
        button:SetScript("OnEnter", function()
            button.Over(true)
            GameTooltip:SetOwner(parent, "ANCHOR_BOTTOM", 0, -2)
            GameTooltip:SetText(kind.Name(slot), 1, 1, 1)
            GameTooltip:AddLine(Sends() or (node or what == UP) and kind.Text(node, what) or L["Choose a node first"], 1, 0.82, 0, true)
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
                Tell(text, Whose(what), slot)
            end)
        else
            button:SetScript("OnClick", function() Show(node, what, slot) end)
        end
        return button
    end

    -- A pad of its own each time: the one on the screen, of the game's buttons (`secure`), and
    -- a sample for the settings
    function kind.Pad(parent, name, secure)
        local new = T.Panel(parent, name, WIDTH, HEIGHT + DROP)
        new.tabs, new.flags, new.says, new.slots = {}, {}, {}, {}
        -- The head: a ground of its own from side to side, and on it the nodes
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
            elseif what <= TOLD then
                button:SetPoint("TOPLEFT", EDGE + (what - #COUNTS - 1) * (PHRASE_WIDTH + PHRASE_GAP), -PHRASE_TOP)
            else
                button:SetPoint("TOPLEFT", EDGE + (what - TOLD - 1) * (FLAG_WIDTH + FLAG_GAP), -FLAG_TOP)
                new.flags[what - TOLD] = button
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
        local foot = K.Foot(new, FOOT + DROP, HEIGHT + DROP, function()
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
        function new.Tell(text, how, slot)
            local theirs, ours = K.Colours()
            foot.Tell(text, how == "no" and C.gold or how == "shown" and C.dim or C.text)
            if slot and how ~= "no" then new.slots[slot].Flash(how == "own" and ours or how == "their" and theirs or C.dim) end
        end
        -- The node chosen is lit and wears gold along its foot; the others are written dim
        function new.Node()
            for n, tab in ipairs(new.tabs) do
                local chosen = n == node
                tab.Field(chosen and C.lift or nil)
                tab.Tint(chosen and C.gold or nil)
                for _, text in ipairs({ tab.label, tab.alone }) do text:SetTextColor(unpack(chosen and C.text or C.dim)) end
            end
            -- A button of a carrier names the node it speaks of
            for what = EFC, OURS do
                if new.says[what] then new.says[what].Name(Label(what, node)) end
            end
            foot.Sync()
        end
        function new.Sync()
            for slot, button in ipairs(new.slots) do button.Key(K.Short(Key(slot))) end
            -- Those that tell of enemies who come wear the colour of the other team. Of the
            -- flag, the button of their carrier wears theirs and that of ours ours
            local theirs, ours = K.Colours()
            for what = 1, #COUNTS do new.says[what].Tint(theirs) end
            if new.says[EFC] then
                new.says[EFC].Tint(theirs)
                new.says[OURS].Tint(ours)
            end
            new.Node()
        end
        -- Its words `by` times as large as made, where there is room: row by row
        function new.Grow(by)
            local counts, phrases = {}, {}
            for what = 1, TOLD do
                local row = what <= #COUNTS and counts or phrases
                row[#row + 1] = new.says[what]
            end
            K.Grown(new.tabs, by)
            K.Grown(counts, by)
            K.Grown(phrases, by)
            K.Grown(new.flags, by)
        end
        -- Drawn plain or not: the numbers, and the carriers of the flag. The node chosen
        -- keeps its line
        function new.Plain(on)
            for what = 1, #COUNTS do new.says[what].Plain(on) end
            for what = EFC, OURS do
                if new.says[what] then new.says[what].Plain(on) end
            end
        end
        new.Sync()
        pads[#pads + 1] = new
        return new
    end

    function kind.Update()
        if not opt then return end
        local live, fight = Live(), InCombatLockdown()
        local show = (live and opt.calloutPad or testing) and true or false
        -- Its buttons are what the keys press: the pad is made as soon as either is wanted
        if not pad and not broken and not fight and (live or testing or trying) then
            local ok, made = pcall(kind.Pad, UIParent, NAME, true)
            if not ok then
                broken = true
                return ns.Say("the callout pad of %s could not be made: %s", spec.map, tostring(made))
            end
            pad = made
            pad:Hide()
            pad:SetFrameStrata("MEDIUM")
            pad:SetClampedToScreen(true)
            -- Beside it while it is tried: ends the test
            pad.close = T.IconButton(pad, "Close", 22, function() kind.Test(false) end)
            pad.close:SetPoint("TOPLEFT", pad, "TOPRIGHT", 4, 0)
            K.Movable(pad)
            K.Sizable(pad)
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
            pad.close:SetShown(testing and not Here())
        end
        if show ~= pad:IsShown() then
            ns.callingAt = GetTime()
            pad:SetShown(show)
            if show then K.Stale(pad) end
        end
        if show then K.Look(pad) end
    end

    ----------------------------------------------------------------------------------
    -- Used by BGWinRate.lua
    ----------------------------------------------------------------------------------

    -- /bgwr say, after what Callouts.lua tells
    function kind.Status()
        local keys = {}
        for slot = 1, SLOTS do
            if Key(slot) ~= "" then keys[#keys + 1] = ("%s %s"):format(kind.Name(slot), Key(slot)) end
        end
        ns.Say("  in %s %s, node chosen %s; keys: %s; bound now: %s%s", spec.map, tostring(Here()), node and NODES[node] or "none",
            #keys > 0 and table.concat(keys, ", ") or "none set", boundAs ~= "" and tostring(boundAs) or "none",
            testing and "; the pad is being tried" or "")
        -- What the game runs for one button of each kind, as a sample of them all
        ns.Say("  pad %s; %s sends: %s; a right click on %s sends: %s", pad and "made" or broken and "could not be made" or "not made yet",
            kind.Name(#NODES + 4), tostring(pad and pad.says[4]:GetAttribute("macrotext") or "nothing"),
            NODES[2], tostring(pad and pad.tabs[2]:GetAttribute(K.RIGHT) or "nothing"))
        if BASES > 0 then
            ns.Say("  %s sends: %s", kind.Name(#NODES + EFC), tostring(pad and pad.says[EFC]:GetAttribute("macrotext") or "nothing"))
        end
    end

    binder:RegisterEvent("PLAYER_ENTERING_WORLD")
    binder:RegisterEvent("PLAYER_REGEN_DISABLED")
    binder:RegisterEvent("PLAYER_REGEN_ENABLED")
    binder:RegisterEvent("LOADING_SCREEN_DISABLED")
    binder:SetScript("OnEvent", function(_, event)
        if event == "LOADING_SCREEN_DISABLED" then
            if pad then K.Stale(pad) end
            return
        end
        -- A test of the pad ends with the place it was begun in, and a match begins with no
        -- node chosen
        if event == "PLAYER_ENTERING_WORLD" then
            testing = false
            kind.SetNode(nil)
        end
        kind.Update()
    end)

    function kind.Init(options)
        opt = options
        -- The team line comes and goes, and with it the place of the pad. And keys of ours
        -- still bound are looked at until they are given back.
        C_Timer.NewTicker(1, function()
            if ns.InBattleground() or pad and pad:IsShown() or boundAs ~= "" then kind.Update() end
        end)
        kind.Update()
    end

    ns.NodePads[#ns.NodePads + 1] = kind
    return kind
end

ns.Arathi = Kind({
    id = "Arathi", map = "Arathi Basin", option = "arathiKey", word = "ab",
    nodes = { "ST", "LM", "BS", "GM", "Farm" },
    caption = L["IN ARATHI BASIN"],
    legend = L["Click a node, or press its key: it stays chosen, and the buttons under it speak of it. Right-click a node, or Shift and its key: enemies come there, and the node chosen stays. Click a box and press a key to set it, right-click to clear."],
})

-- Four bases at the corners of the map, as it is read: Shipwreck Cove and the Abandoned
-- Tower in the north, Camp and Ruins in the south. The flag stands between them, and is
-- carried to a base
ns.Darkspear = Kind({
    id = "Darkspear", map = "Darkspear Islands", option = "darkspearKey", word = "di",
    nodes = { "Cove", "Tower", "Camp", "Ruins", "Mid" }, flag = 4,
    caption = L["IN DARKSPEAR ISLANDS"],
    legend = L["Nodes as in Arathi Basin: one is chosen and stays, and a right click on one tells that enemies come there. The last row is of the flag: their carrier goes to the node chosen, or ours does, or the flag is up. Click a box and press a key to set it, right-click to clear."],
})
