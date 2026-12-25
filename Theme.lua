-- The look: colours, text and the controls the window and the team line are built of.

local _, ns = ...
local L = ns.L

local MEDIA = "Interface\\AddOns\\BGWinRate\\Media\\"
local T = { MEDIA = MEDIA }
ns.Theme = T

local function Hex(hex)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end

T.color = {
    back = Hex("0D0C0C"),
    side = Hex("090808"),
    card = Hex("131110"),      -- the foot of a card
    cardTop = Hex("1F1C1B"),   -- and its head: light falls from above
    lift = Hex("2B2726"),      -- the head of a button
    goldDeep = Hex("B07A26"),
    goldLight = Hex("F4C868"),
    ink = Hex("1A1309"),       -- text on gold
    line = Hex("2C2725"),      -- hairlines: the edge of a card, a divider
    raised = Hex("3D3735"),    -- the edge of a control, the track of a switch that is off
    text = Hex("F2EEE8"),
    dim = Hex("9A928A"),       -- what explains
    faint = Hex("7F776F"),     -- what only labels: still read with ease on the dark
    gold = Hex("E8B04A"),
    red = Hex("E2574B"),       -- Horde
    blue = Hex("5590EE"),      -- Alliance
    green = Hex("5CCB66"),     -- all is well
    black = { 0, 0, 0 },
    white = { 1, 1, 1 },
}
local C = T.color

--------------------------------------------------------------------------------------
-- Text and shapes
--------------------------------------------------------------------------------------

local texts = {}
local began = GetTime and GetTime() or 0
local kept                     -- where what was found of the texts is kept, from one session to the next
local LAST = 40                -- so many notes of them
local TRIES = 3                -- so often one text is laid out anew
local LOOKS = 3                -- at so many looks on end a text must be odd, to be written down
local APART = 3                -- seconds from one try of /bgwr texts to the next
local GONE = 2                 -- seconds not looked at on the screen, and a text has come to it anew

T.STRONG = MEDIA .. "BGWR-SemiBold.ttf"

-- The texts given a font since they were last laid out anew
local fresh = setmetatable({}, { __mode = "k" })

function T.Font(text, size, strong)
    fresh[text] = true
    -- Our font has Latin letters only
    if not ns.latin then return text:SetFont(STANDARD_TEXT_FONT, size, "") end
    local file = strong and T.STRONG or MEDIA .. "BGWR-Medium.ttf"
    -- A font file added while the game runs is not found until the next start
    if not text:SetFont(file, size, "") then text:SetFont(STANDARD_TEXT_FONT, size, "") end
end

-- The game's fonts for a text that may have letters of any language: it draws each text with
-- the one of its alphabet. `file`: the one for Latin letters. Made once for every size and
-- file; nil where the game makes none.
local ALPHABETS = { korean = "Fonts\\2002.TTF", simplifiedchinese = "Fonts\\ARKai_T.ttf",
    traditionalchinese = "Fonts\\blei00d.TTF", russian = "Fonts\\FRIZQT___CYR.TTF" }
local families, made = {}, 0
local function Family(file, size)
    local id = size .. " " .. file
    if families[id] == nil and CreateFontFamily then
        local members = { { alphabet = "roman", file = file, height = size, flags = "" } }
        for alphabet, other in pairs(ALPHABETS) do
            members[#members + 1] = { alphabet = alphabet, file = other, height = size, flags = "" }
        end
        made = made + 1
        local ok, family = pcall(CreateFontFamily, "BGWinRateLetters" .. made, members)
        families[id] = ok and family or false
    end
    return families[id] or nil
end

-- `letters`: for a text that may have letters of any language, the font file for its Latin
-- ones. Such a text is never given one font by SetFont: after that the game holds it to
-- that font for good, and shows boxes for the letters it lacks.
function T.Text(parent, size, color, strong, justify, letters)
    local text = parent:CreateFontString(nil, "OVERLAY")
    local family = letters and Family(letters, size)
    if family then
        text:SetFontObject(family)
    elseif not (letters and text:SetFont(letters, size, "")) then
        T.Font(text, size, strong)
    end
    text:SetTextColor(unpack(color or C.text))
    text:SetJustifyH(justify or "LEFT")
    -- The width it is given is remembered: the game does not tell a width that was given
    -- from the width of what is written
    local entry = { text = text, size = size, family = family, SetWidth = text.SetWidth }
    function text:SetWidth(width)
        entry.room = width
        return entry.SetWidth(self, width)
    end
    texts[#texts + 1] = entry
    return text
end

function T.KeepTexts(store)
    kept = store
end

local function Tenth(value)
    return type(value) == "number" and math.floor(value * 10 + 0.5) / 10 or nil
end

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- How much of a text is let through: by the text itself, by its colour, and by its frame
-- with all that frame stands in. 1 is all of it, 0 none; nil where the game does not tell.
local function Seen(text)
    local own = ns.Call(text.GetAlpha, text)
    local ok, r, g, b, a = pcall(text.GetTextColor, text)
    if not ok or Secret(r) or Secret(g) or Secret(b) or Secret(a) then r, g, b, a = nil, nil, nil, nil end
    local parent = ns.Call(text.GetParent, text)
    local through = type(parent) == "table" and ns.Call(parent.GetEffectiveAlpha, parent) or nil
    return type(own) == "number" and own or nil, type(a) == "number" and a or nil,
        type(through) == "number" and through or nil, r, g, b
end

-- Why a text that measures as drawn may yet not be seen: "rect", it has no place on the
-- screen; "unloaded", its font is not there yet; "clear", nothing of it is let through.
local function Odd(text)
    if ns.Call(text.IsRectValid, text) == false then return "rect" end
    if ns.Call(text.IsObjectLoaded, text) == false then return "unloaded" end
    local own, ink, through = Seen(text)
    if own == 0 or ink == 0 or through == 0 then return "clear" end
end

-- What the game tells of a text: how it begins, its font, and how it is measured. wide: as
-- it is drawn; full: as it would be with all the room; room: the width it was given. And
-- what may keep it from being seen: alpha, ink (its colour) and through (its frame), whether
-- it has a place on the screen (valid) and where, and whether its font is loaded.
local function Measured(entry)
    local text = entry.text
    local words = ns.Call(text.GetText, text)
    local ok, file, size = pcall(text.GetFont, text)
    local own, ink, through, r, g, b = Seen(text)
    local valid, loaded = ns.Call(text.IsRectValid, text), ns.Call(text.IsObjectLoaded, text)
    if type(valid) ~= "boolean" then valid = nil end
    if type(loaded) ~= "boolean" then loaded = nil end
    return {
        alpha = own and math.floor(own * 100 + 0.5) / 100,
        through = through and math.floor(through * 100 + 0.5) / 100,
        ink = ink and type(r) == "number" and type(g) == "number" and type(b) == "number"
            and ("%.2f %.2f %.2f %.2f"):format(r, g, b, ink) or nil,
        valid = valid,
        loaded = loaded,
        left = Tenth(ns.Call(text.GetLeft, text)),
        top = Tenth(ns.Call(text.GetTop, text)),
        text = type(words) == "string" and words:sub(1, 40) or "?",
        font = ok and type(file) == "string" and file:match("[^\\/]+$") or "?",
        size = ok and Tenth(size) or nil,
        wide = Tenth(ns.Call(text.GetStringWidth, text)),
        full = Tenth(ns.Call(text.GetUnboundedStringWidth, text)),
        room = Tenth(entry.room),
        high = Tenth(ns.Call(text.GetStringHeight, text)),
        lines = ns.Call(text.GetNumLines, text),
        cut = ns.Call(text.IsTruncated, text) and true or nil,
    }
end

local function Drawn(text)
    local width = ns.Call(text.GetStringWidth, text)
    return type(width) == "number" and width >= 1
end

local function Fighting()
    return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

-- Four ways to have the game draw a text anew, from the least done to it to the most. Each
-- tells whether it could be tried. None is for a fight: a text may stand on a button of the
-- game's own kind, of which nothing is shown, hidden or sized in one.
local ANEW = {
    show = function(entry)
        entry.text:Hide()
        entry.text:Show()
        return true
    end,
    text = function(entry, words)
        entry.text:SetText("")
        entry.text:SetText(words)
        return true
    end,
    width = function(entry)
        if not entry.room then return false end
        entry.SetWidth(entry.text, entry.room + 1)
        entry.SetWidth(entry.text, entry.room)
        return true
    end,
    font = function(entry)
        if entry.family then return false end
        local text = entry.text
        local ok, file, size, flags = pcall(text.GetFont, text)
        if not ok or type(file) ~= "string" or type(size) ~= "number" then return false end
        text:SetFont(file, size + 1, flags or "")
        text:SetFont(file, size, flags or "")
        return true
    end,
}
local ORDER = { "show", "text", "width", "font" }

-- Written down: in `list` of what is kept, the last of them, and in `count` how many in all.
-- What was drawn as nothing and what is odd are kept apart: the one may be much, and is
-- not to drive out the other.
local function Note(note, where, list, count)
    if not kept then return end
    note.at, note.up, note.where = time(), math.floor((GetTime and GetTime() or 0) - began), where
    kept[list] = kept[list] or {}
    kept[count] = (kept[count] or 0) + 1
    table.insert(kept[list], note)
    while #kept[list] > LAST do table.remove(kept[list], 1) end
end

-- Does a text stand in a frame, or on a button of it?
local function Within(text, frame)
    local parent = ns.Call(text.GetParent, text)
    return parent == frame or type(parent) == "table" and ns.Call(parent.GetParent, parent) == frame
end

local function InGameFont(text)
    local ok, file = pcall(text.GetFont, text)
    return ok and file == STANDARD_TEXT_FONT
end

-- A text the client could not draw in our font is shown in the game's own. And a text on
-- the screen of which nothing is drawn, though its font has the letters, is laid out anew:
-- taken off the screen and put back, written again, given its width again, given its font
-- again, until one of them brings it back, and at last written in the game's own font.
-- Which of them brought it back, or that none did, is written down with how the game
-- measured the text, for the cause to be found. A text that measures as drawn and is odd
-- all the same (see Odd) is written down too, once: whether it is seen the addon cannot
-- tell. For the game has measured texts as drawn, in every way it tells, and drawn nothing
-- of them. So every other text is laid out anew as well, in all four ways, each time it
-- comes to the screen: not looked at there for GONE seconds, or never. `where`: what had
-- the texts looked at. `only`: looked at and written down as they are, none laid out anew
-- for having come to the screen. `under`: a frame, of which alone the texts are looked at,
-- its own and those of its buttons. A text written in another size (see T.Font) counts as
-- come to the screen. Returns how many texts are on the screen, how many of
-- them were drawn as nothing, how many of those were put right, how many are odd, and how
-- many were laid out anew for having come to the screen.
function T.CheckTexts(where, only, under)
    local seen, blank, cured, odd, anew, dark = 0, 0, 0, 0, 0, 0
    local fight = Fighting()
    local at = GetTime and GetTime() or 0
    for _, entry in ipairs(texts) do
        local text = entry.text
        local words = (not under or Within(text, under)) and ns.Call(text.GetText, text) or nil
        if type(words) == "string" and words ~= "" then
            local visible = ns.Call(text.IsVisible, text) and true or false
            if visible then seen = seen + 1 end
            local width = ns.Call(text.GetStringWidth, text)
            local measured = type(width) == "number"
            if measured and width < 1 then
                local full = ns.Call(text.GetUnboundedStringWidth, text)
                if type(full) ~= "number" or full < 1 then
                    -- Our font has not the letters
                    if not (entry.family or InGameFont(text)) then text:SetFont(STANDARD_TEXT_FONT, entry.size, "") end
                elseif visible then
                    blank = blank + 1
                    if (entry.tries or 0) < TRIES and not fight then
                        entry.tries = (entry.tries or 0) + 1
                        local note = Measured(entry)
                        note.cure = "none"
                        for _, way in ipairs(ORDER) do
                            if ANEW[way](entry, words) and Drawn(text) then
                                note.cure = way
                                break
                            end
                        end
                        if note.cure == "none" and not entry.family then
                            text:SetFont(STANDARD_TEXT_FONT, entry.size, "")
                            if Drawn(text) then note.cure = "game" end
                        end
                        if note.cure ~= "none" then cured = cured + 1 end
                        Note(note, where, "log", "count")
                    end
                end
            elseif visible then
                -- What the game will not measure may be drawn or not: laid out anew all the same
                if not measured then dark = dark + 1 end
                -- In a fight it waits: it has not been looked at until the fight is over
                if not only and not fight then
                    if not entry.lookedAt or at - entry.lookedAt > GONE or fresh[text] then
                        fresh[text] = nil
                        for _, way in ipairs(ORDER) do ANEW[way](entry, words) end
                        anew = anew + 1
                    end
                    entry.lookedAt = at
                end
                local why = Odd(text)
                entry.odd = why and (entry.odd or 0) + 1 or 0
                if why then
                    odd = odd + 1
                    -- For a moment, as a window opens, is nothing: only what stays so
                    if entry.odd == LOOKS and not entry.noted then
                        entry.noted = true
                        local note = Measured(entry)
                        note.odd = why
                        Note(note, where, "odd", "odds")
                    end
                end
            end
        end
    end
    -- That the texts are looked at, and what the last look found, can be read afterwards
    if kept and not only then
        kept.looks = (kept.looks or 0) + 1
        kept.anew = (kept.anew or 0) + anew
        kept.look = { at = time(), where = where, seen = seen, blank = blank, odd = odd, anew = anew, unmeasured = dark }
    end
    return seen, blank, cured, odd, anew
end

-- The texts of a frame count as not looked at yet: the next look lays them out anew
function T.ForgetTexts(under)
    for _, entry in ipairs(texts) do
        if Within(entry.text, under) then entry.lookedAt = nil end
    end
end

local WAY = { show = "show", again = "text", width = "width", font = "font" }
local SAID = { show = "taken off it and put back", text = "written again", width = "given its width again", font = "given its font again" }
local asked = 0                -- how often /bgwr texts was asked: its tries end with the next

-- What a text on the screen says, where it says anything
local function OnScreen(entry)
    local words = ns.Call(entry.text.GetText, entry.text)
    if type(words) == "string" and words ~= "" and ns.Call(entry.text.IsVisible, entry.text) then return words end
end

-- Every text on the screen drawn anew in one way. Returns how many.
local function Anew(way)
    local count = 0
    for _, entry in ipairs(texts) do
        local words = OnScreen(entry)
        if words and ANEW[way](entry, words) then count = count + 1 end
    end
    return count
end

-- One try after the other, each said as it is made: which of them brings a missing text
-- back is for the player to see, where the addon cannot
local function Try(step, mine)
    if mine ~= asked then return end
    if Fighting() then return ns.Say("texts: a fight began, no more is tried") end
    local way = ORDER[step]
    ns.Say("texts, try %d of %d: %d on the screen %s", step, #ORDER, Anew(way), SAID[way])
    if step == #ORDER then return ns.Say("texts: which try brought it back? Then /reload") end
    C_Timer.After(APART, function() Try(step + 1, mine) end)
end

-- /bgwr texts: how many texts are on the screen, how many of them the game draws as nothing
-- and how many are odd, and all of them written down as the game measures them. Then every
-- text on the screen is drawn anew in four ways, one after the other, for the player to
-- watch which brings a missing text back. With a word, in that one way and at once.
function T.TellTexts(word)
    asked = asked + 1
    if WAY[word] then
        if Fighting() then return ns.Say("texts: nothing is tried in a fight") end
        return ns.Say("texts: %d on the screen " .. SAID[WAY[word]], Anew(WAY[word]))
    end
    -- As they are: what the four tries do is for the player to watch
    local seen, blank, cured, odd = T.CheckTexts("asked", true)
    if kept then
        kept.dump, kept.dumpAt = {}, time()
        for _, entry in ipairs(texts) do
            if #kept.dump < 400 and OnScreen(entry) then kept.dump[#kept.dump + 1] = Measured(entry) end
        end
    end
    ns.Say("texts: %d on the screen, %d drawn as nothing, %d of them put right, %d odd. Written down: /reload, and they can be read", seen, blank, cured, odd)
    if Fighting() then return ns.Say("texts: nothing is tried in a fight. Ask again after it") end
    if not (C_Timer and C_Timer.After) then return end
    ns.Say("texts: four tries follow, %d seconds apart. Watch the missing text: which try brings it back?", APART)
    local mine = asked
    C_Timer.After(APART, function() Try(1, mine) end)
end

function T.Solid(parent, color, layer, sub, alpha)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    tex:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    return tex
end

-- From one colour and alpha to another, left to right or bottom to top
function T.Gradient(parent, layer, sub, way, c1, a1, c2, a2)
    local tex = T.Solid(parent, C.white, layer, sub)
    tex:SetGradient(way, CreateColor(c1[1], c1[2], c1[3], a1), CreateColor(c2[1], c2[2], c2[3], a2))
    return tex
end

function T.Image(parent, file, size, layer, color)
    local tex = parent:CreateTexture(nil, layer or "ARTWORK")
    tex:SetTexture(MEDIA .. file)
    if size then tex:SetSize(size, size) end
    if color then tex:SetVertexColor(color[1], color[2], color[3], 1) end
    return tex
end

function T.Circle(parent, color, size, layer)
    return T.Image(parent, "Circle", size, layer, color)
end

-- One pixel along each edge
function T.Border(frame, color, layer, alpha)
    local edges = {}
    for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = T.Solid(frame, color, layer or "BORDER", 2, alpha)
        edge:SetPoint(e[1])
        edge:SetPoint(e[2])
        if i < 3 then edge:SetHeight(1) else edge:SetWidth(1) end
        edges[i] = edge
    end
    edges.Color = function(c)
        for _, edge in ipairs(edges) do edge:SetColorTexture(c[1], c[2], c[3], alpha or 1) end
    end
    return edges
end

function T.Panel(parent, name, width, height)
    local panel = CreateFrame("Frame", name, parent)
    panel:SetSize(width, height)
    local shadow = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetTexture(MEDIA .. "Shadow")
    shadow:SetTextureSliceMargins(48, 48, 48, 48)
    shadow:SetTextureSliceMode(0)
    shadow:SetPoint("TOPLEFT", -24, 24)
    shadow:SetPoint("BOTTOMRIGHT", 24, -24)
    T.Solid(panel, C.back, "BACKGROUND", -6):SetAllPoints(panel)
    T.Border(panel, C.line)
    return panel
end

-- Gold corners, drawn above the border
function T.Corners(panel, length)
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local across = T.Solid(panel, C.gold, "OVERLAY", 5)
        across:SetSize(length, 1)
        across:SetPoint(corner)
        local down = T.Solid(panel, C.gold, "OVERLAY", 5)
        down:SetSize(1, length)
        down:SetPoint(corner)
    end
end

-- Depth. Light falls from above: what stands out is lighter at its head, has a bright
-- line along its top edge and throws a shadow below; what is sunk in is dark, with a
-- shadow under its top edge and a bright line below it.

-- The shadow a raised frame throws: soft, all around it and a little more below.
-- Drawn from one blurred texture in nine parts, so it never ends in a hard line,
-- whatever brightness and gamma the game is set to.
function T.Lift(frame, spread, alpha)
    spread = spread or 10
    local drop = math.floor(spread / 3)
    local shade = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    shade:SetTexture(MEDIA .. "Soft")
    shade:SetTextureSliceMargins(24, 24, 24, 24)
    shade:SetTextureSliceMode(0)
    shade:SetPoint("TOPLEFT", -spread, spread - drop)
    shade:SetPoint("BOTTOMRIGHT", spread, -spread - drop)
    shade:SetAlpha(alpha or 0.5)
    return shade
end

-- The bright line along the top edge of a raised frame, inside its border
function T.Sheen(frame, alpha)
    local light = T.Solid(frame, C.white, "BORDER", 3, alpha or 0.07)
    light:SetHeight(1)
    light:SetPoint("TOPLEFT", 1, -1)
    light:SetPoint("TOPRIGHT", -1, -1)
    return light
end

-- A frame sunk in: a box to type in, the groove of a value
function T.Inset(frame)
    T.Solid(frame, C.black, "BACKGROUND", 1, 0.55):SetAllPoints(frame)
    local shade = T.Gradient(frame, "BACKGROUND", 2, "VERTICAL", C.black, 0, C.black, 0.6)
    shade:SetHeight(6)
    shade:SetPoint("TOPLEFT", 1, -1)
    shade:SetPoint("TOPRIGHT", -1, -1)
    local light = T.Solid(frame, C.white, "BACKGROUND", 2, 0.06)
    light:SetHeight(1)
    light:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, 0)
    light:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, 0)
end

-- Every other row of a list, a little lighter: the light of the card shows through
function T.Stripe(row)
    local stripe = T.Solid(row, C.white, "BACKGROUND", -1, 0.03)
    stripe:SetPoint("TOPLEFT", 1, 0)
    stripe:SetPoint("BOTTOMRIGHT", -1, 0)
    return stripe
end

-- A groove with something in it: of a slider, of a bar that shows a share
function T.Groove(parent, length, height)
    local groove = T.Solid(parent, C.black, "BACKGROUND", 2, 0.7)
    groove:SetSize(length, height)
    local lip = T.Solid(parent, C.white, "BACKGROUND", 2, 0.08)
    lip:SetHeight(1)
    lip:SetPoint("TOPLEFT", groove, "BOTTOMLEFT")
    lip:SetPoint("TOPRIGHT", groove, "BOTTOMRIGHT")
    return groove
end

function T.Card(parent, x, y, width, height)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(width, height)
    card:SetPoint("TOPLEFT", x, y)
    T.Gradient(card, "BACKGROUND", -2, "VERTICAL", C.card, 1, C.cardTop, 1):SetAllPoints(card)
    T.Border(card, C.line, "BORDER", 0.9)
    T.Sheen(card)
    T.Lift(card)
    return card
end

-- Label and, under it, what it means
function T.Words(row, label, about)
    local text = T.Text(row, 14)
    text:SetPoint("LEFT", 16, about and 8 or 0)
    text:SetText(label)
    if about then
        local under = T.Text(row, 11, C.dim)
        under:SetPoint("LEFT", 16, -10)
        under:SetText(about)
    end
    return text
end
local Words = T.Words

--------------------------------------------------------------------------------------
-- Controls: each has Sync(), which shows the stored value
--------------------------------------------------------------------------------------

-- The on/off switch alone: a track and a knob that slides. Both are drawn at the size
-- they are shown, with soft edges; the knob brings its own shadow.
local function Switch(parent)
    local switch = CreateFrame("Frame", nil, parent)
    switch:SetSize(38, 20)
    local track = T.Image(switch, "Pill", nil, "ARTWORK")
    track:SetSize(40, 20)
    track:SetPoint("CENTER")
    local knob = T.Image(switch, "Knob", 20, "OVERLAY")

    local at, goal                      -- 0 off ... 1 on
    local function Mix(i, from, to) return from[i] + (to[i] - from[i]) * at end
    local function Draw()
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", switch, "LEFT", 9 + 20 * at, -0.5)
        knob:SetVertexColor(Mix(1, C.dim, C.white), Mix(2, C.dim, C.white), Mix(3, C.dim, C.white), 1)
        track:SetVertexColor(Mix(1, C.raised, C.gold), Mix(2, C.raised, C.gold), Mix(3, C.raised, C.gold), 1)
    end
    function switch.Show01(on)
        goal = on and 1 or 0
        if at == nil or not switch:IsVisible() then
            at = goal
            return Draw()
        end
        if at == goal then return end
        switch:SetScript("OnUpdate", function(self, elapsed)
            local step = elapsed / 0.12
            at = at < goal and math.min(goal, at + step) or math.max(goal, at - step)
            Draw()
            if at == goal then self:SetScript("OnUpdate", nil) end
        end)
    end
    return switch
end

-- The whole row can be clicked
function T.Toggle(parent, width, height, label, about, get, set)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    local hover = T.Solid(row, C.white, "BACKGROUND", 1, 0.04)
    hover:SetAllPoints(row)
    hover:Hide()
    Words(row, label, about)
    local switch = Switch(row)
    switch:SetPoint("RIGHT", -16, 0)
    row:SetScript("OnEnter", function() hover:Show() end)
    row:SetScript("OnLeave", function() hover:Hide() end)
    row:SetScript("OnClick", function() set(not get()) end)
    row.Sync = function() switch.Show01(get()) end
    return row
end

-- The rail of a slider with its knob, gold up to the knob. slider.At(v) puts the knob at v.
local function Rail(parent, length, low, high, step)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(length, 20)
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    T.Groove(slider, length, 4):SetPoint("LEFT")
    local fill = T.Gradient(slider, "BORDER", 0, "VERTICAL", C.goldDeep, 1, C.goldLight, 1)
    fill:SetHeight(4)
    fill:SetPoint("LEFT")
    slider:SetThumbTexture(MEDIA .. "Knob")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(22, 22)                       -- the disc in it is three quarters of that
    -- The same pale knob as on a switch and on the band of colours
    thumb:SetVertexColor(C.text[1], C.text[2], C.text[3], 1)
    slider:SetScript("OnEnter", function() thumb:SetVertexColor(C.goldLight[1], C.goldLight[2], C.goldLight[3], 1) end)
    slider:SetScript("OnLeave", function() thumb:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end)
    function slider.At(v)
        fill:SetWidth(math.max(1, 7 + (length - 14) * (v - low) / (high - low)))
        slider:SetValue(v)
    end
    return slider
end

function T.Slider(parent, width, height, label, low, high, get, set)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, height)
    Words(row, label)
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(44, 24)
    box:SetPoint("RIGHT", -16, 0)
    T.Inset(box)
    T.Border(box, C.line)
    local value = T.Text(box, 13, C.text, true, "CENTER")
    value:SetPoint("CENTER")

    local slider = Rail(row, 130, low, high, 1)
    slider:SetPoint("RIGHT", -72, 0)

    row.Sync = function()
        local v = get()
        value:SetText(tostring(v))
        slider.At(v)
    end
    slider:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        if v ~= get() then set(v) end
    end)
    return row
end

-- A slider for a narrow place: its name and its value over the rail, which is as wide as
-- all of it. The value goes by `step`, and show(v) writes it.
function T.Gauge(parent, width, label, low, high, step, get, set, show)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 34)
    local name = T.Text(row, 12, C.dim)
    name:SetPoint("TOPLEFT")
    name:SetText(label)
    local value = T.Text(row, 12, C.text, true, "RIGHT")
    value:SetPoint("TOPRIGHT")
    local slider = Rail(row, width, low, high, step)
    slider:SetPoint("BOTTOMLEFT")

    row.Sync = function()
        local v = get()
        value:SetText(show(v))
        slider.At(v)
    end
    slider:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        if v ~= get() then set(v) end
    end)
    row.slider, row.value = slider, value
    return row
end

-- One of several: a click opens the list of them under the box, and a click on one of them
-- chooses it. The list goes at a press of the mouse elsewhere, at Escape and with its page.
local ITEM = 26                -- the height of one of them

-- `tight`: the box takes all of the row, and the label stands in it. `letters`: as for
-- T.Text, where the names may have letters of any language.
function T.Choice(parent, width, height, label, values, names, get, set, tight, letters)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    local hover = T.Solid(row, C.white, "BACKGROUND", 1, 0.04)
    hover:SetAllPoints(row)
    hover:Hide()
    local across = tight and width or 190
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(across, 24)
    box:SetPoint("RIGHT", tight and 0 or -16, 0)
    T.Inset(box)
    local border = T.Border(box, C.line)
    local value = T.Text(box, 13, C.text, true, nil, letters)
    if tight then
        local name = T.Text(box, 12, C.dim)
        name:SetPoint("LEFT", 8, 0)
        name:SetText(label)
        value:SetPoint("RIGHT", -26, 0)
    else
        Words(row, label)
        value:SetPoint("LEFT", 10, 0)
    end
    local arrow = T.Image(box, "Arrow", 16, "ARTWORK", C.gold)
    arrow:SetPoint("RIGHT", -6, 0)

    local list = T.Panel(row, nil, across, #values * ITEM + 2)
    list:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -3)
    list:SetFrameStrata("FULLSCREEN_DIALOG")   -- over all else of the window
    list:EnableMouse(true)
    list:Hide()
    local items = {}
    for i, v in ipairs(values) do
        local item = CreateFrame("Button", nil, list)
        item:SetSize(across - 2, ITEM)
        item:SetPoint("TOPLEFT", 1, -1 - (i - 1) * ITEM)
        local lit = T.Solid(item, C.gold, "BACKGROUND", 1, 0.16)
        lit:SetAllPoints(item)
        lit:Hide()
        local text = T.Text(item, 13, C.dim, true, nil, letters)
        text:SetPoint("LEFT", 9, 0)
        text:SetText(names[v])
        local dot = T.Circle(item, C.gold, 8, "ARTWORK")
        dot:SetPoint("RIGHT", -9, 0)
        item:SetScript("OnEnter", function()
            lit:Show()
            text:SetTextColor(unpack(C.text))
        end)
        item:SetScript("OnLeave", function()
            lit:Hide()
            text:SetTextColor(unpack(v == get() and C.text or C.dim))
        end)
        item:SetScript("OnClick", function()
            list:Hide()
            if v ~= get() then set(v) end
        end)
        item.value, item.text, item.dot = v, text, dot
        items[i] = item
    end

    local over = false
    local function Edge() border.Color((over or list:IsShown()) and C.gold or C.line) end
    list:SetScript("OnShow", function()
        list:RegisterEvent("GLOBAL_MOUSE_DOWN")
        list:RegisterEvent("PLAYER_REGEN_DISABLED")
        -- Where the keys go an addon may not say in a fight: there Escape closes the window
        list:EnableKeyboard(not InCombatLockdown())
        arrow:SetTexCoord(0, 1, 1, 0)
        Edge()
    end)
    list:SetScript("OnHide", function()
        list:UnregisterAllEvents()
        list:Hide()                            -- gone with its page, it would come back with it
        arrow:SetTexCoord(0, 1, 0, 1)
        Edge()
    end)
    list:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then return list:EnableKeyboard(false) end
        -- A press on the box is followed by its click, which puts the list away
        if not (list:IsMouseOver() or row:IsMouseOver()) then list:Hide() end
    end)
    -- Escape is for the list alone, every other key for the game
    list:SetScript("OnKeyDown", function(_, key)
        list:SetPropagateKeyboardInput(key ~= "ESCAPE")
        if key == "ESCAPE" then list:Hide() end
    end)

    row:SetScript("OnEnter", function()
        over = true
        hover:Show()
        Edge()
    end)
    row:SetScript("OnLeave", function()
        over = false
        hover:Hide()
        Edge()
    end)
    row:SetScript("OnClick", function() list:SetShown(not list:IsShown()) end)
    row.Sync = function()
        local now = get()
        value:SetText(names[now] or tostring(now))
        for _, item in ipairs(items) do
            item.dot:SetShown(item.value == now)
            item.text:SetTextColor(unpack(item.value == now and C.text or C.dim))
        end
    end
    row.value, row.list, row.items, row.box = value, list, items, box
    return row
end

-- kind: nil, "gold" or "red"
function T.Button(parent, width, label, onClick, kind, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height or 34)
    local gold = kind == "gold"
    local edge = gold and C.goldLight or kind == "red" and C.red or C.raised
    local ink = gold and C.ink or C.text
    -- Raised: lighter at its head, a bright top edge, a shadow below. The gold one is
    -- the thing to do on the page, and is filled.
    local foot, head = gold and C.goldDeep or C.card, gold and C.goldLight or C.lift
    local back = T.Gradient(button, "BACKGROUND", 1, "VERTICAL", foot, 1, head, 1)
    back:SetAllPoints(button)
    local function Fill(shift, flat)
        local function Lit(c) return CreateColor(math.min(1, c[1] + shift), math.min(1, c[2] + shift), math.min(1, c[3] + shift), 1) end
        back:SetGradient("VERTICAL", Lit(foot), Lit(flat and foot or head))
    end
    local border = T.Border(button, edge)
    T.Sheen(button, gold and 0.35 or 0.10)
    T.Lift(button, 8, 0.45)
    local text = T.Text(button, 13, ink, true, "CENTER")
    text:SetPoint("CENTER")
    text:SetText(label)
    button.SetLabel = function(new, warn)
        text:SetText(new)
        text:SetTextColor(unpack(warn and C.red or ink))
    end
    button:SetScript("OnEnter", function()
        Fill(0.06)
        border.Color(kind and edge or C.dim)
    end)
    button:SetScript("OnLeave", function()
        Fill(0)
        border.Color(edge)
    end)
    -- Pressed in: flat, and the label a pixel lower
    button:SetScript("OnMouseDown", function()
        Fill(-0.02, true)
        text:SetPoint("CENTER", 0, -1)
    end)
    button:SetScript("OnMouseUp", function()
        Fill(button:IsMouseOver() and 0.06 or 0)
        text:SetPoint("CENTER", 0, 0)
    end)
    button:SetScript("OnClick", onClick)
    return button
end

function T.IconButton(parent, file, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    T.Gradient(button, "BACKGROUND", 1, "VERTICAL", C.side, 0.85, C.lift, 0.85):SetAllPoints(button)
    local border = T.Border(button, C.raised)
    T.Sheen(button, 0.10)
    T.Lift(button, 8, 0.45)
    local image = T.Image(button, file, size - 4, "ARTWORK", C.dim)
    image:SetPoint("CENTER")
    button:SetScript("OnEnter", function()
        border.Color(C.gold)
        image:SetVertexColor(1, 1, 1, 1)
    end)
    button:SetScript("OnLeave", function()
        border.Color(C.raised)
        image:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 1)
    end)
    button:SetScript("OnClick", onClick)
    return button
end

function T.Search(parent, width, hint, onChange)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, 34)
    T.Inset(box)
    local border = T.Border(box, C.raised)
    local glass = T.Image(box, "IconSearch", 18, "ARTWORK", C.faint)
    glass:SetPoint("LEFT", 9, 0)
    local hintText = T.Text(box, 13, C.faint)
    hintText:SetPoint("LEFT", 36, 0)
    hintText:SetText(hint)
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", 36, 0)
    edit:SetPoint("BOTTOMRIGHT", -10, 0)
    -- The game's own font here: names may have any letter
    edit:SetFont(STANDARD_TEXT_FONT, 13, "")
    edit:SetTextColor(unpack(C.text))
    edit:SetAutoFocus(false)
    edit:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", function() border.Color(C.gold) end)
    edit:SetScript("OnEditFocusLost", function() border.Color(C.raised) end)
    edit:SetScript("OnTextChanged", function(self)
        local value = self:GetText() or ""
        hintText:SetShown(value == "")
        onChange(value)
    end)
    box.edit = edit
    return box
end

-- A key: a click, then the key with whatever is held, or a further button of the
-- mouse. Escape leaves it as it was, a right click takes it away.
local HOLDS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true }
local MOUSE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

-- "ALT-CTRL-F" as "A-C-F": where a key has little room
function T.ShortKey(key)
    key = key:gsub("ALT%-", "A-"):gsub("CTRL%-", "C-"):gsub("SHIFT%-", "S-")
    key = key:gsub("BUTTON(%d+)$", "M%1"):gsub("NUMPAD", "N")
    return key
end

function T.KeyBox(parent, width, get, set)
    local box = CreateFrame("Button", nil, parent)
    box:SetSize(width, 24)
    box:RegisterForClicks("AnyUp")
    T.Inset(box)
    local border = T.Border(box, C.line)
    local value = T.Text(box, 12, C.text, true, "CENTER")
    value:SetPoint("CENTER")
    box.value = value
    local listening, over = false, false
    local function Listen(on)
        listening = on
        -- While it listens the box takes every key, and the game none
        box:EnableKeyboard(on)
        box.Sync()
    end
    -- In the order the game writes what is held
    local function Take(key)
        Listen(false)
        set((IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key)
    end
    box.Sync = function()
        local key = get()
        value:SetText(listening and L["Press a key"] or key ~= "" and key or "-")
        -- A key too wide for the box is written in short, as a pad writes it
        local wide = not listening and key ~= "" and value:GetStringWidth()
        if type(wide) == "number" and wide > width - 8 then value:SetText(T.ShortKey(key)) end
        value:SetTextColor(unpack(listening and C.gold or key ~= "" and C.text or C.faint))
        border.Color((listening or over) and C.gold or C.line)
    end
    box:SetScript("OnClick", function(_, which)
        if which == "RightButton" then
            Listen(false)
            return set("")
        end
        if listening and MOUSE[which] then return Take(MOUSE[which]) end
        Listen(not listening)
    end)
    box:SetScript("OnKeyDown", function(_, key)
        if HOLDS[key] then return end
        if key == "ESCAPE" then return Listen(false) end
        Take(key)
    end)
    box:SetScript("OnEnter", function()
        over = true
        box.Sync()
    end)
    box:SetScript("OnLeave", function()
        over = false
        box.Sync()
    end)
    box:SetScript("OnHide", function()
        if listening then Listen(false) end
    end)
    box:EnableKeyboard(false)
    return box
end

--------------------------------------------------------------------------------------
-- Both teams in one line: the player's own on the left
--------------------------------------------------------------------------------------

local TEAM = { [0] = { L["HORDE"], C.red }, [1] = { L["ALLIANCE"], C.blue } }
local BAR = 76                 -- short enough for "15 ALLIANCE" beside it, of a premade of that many
local HEAD, FOOT = 50, 22      -- the rates above, and under them who plays what
local RISE = 8                 -- the bar so far above the middle, and the ranks so far under it
local ROLE_ORDER = { "heal", "tank", "melee", "ranged", "caster" }
local SLOT = 29                -- the room of one role: its icon and how many
local WIDE = 14                -- more of it for the healers: "1+2", those for sure and those who may be

function T.TeamLine(name, parent)
    local line = T.Panel(parent, name, 380, HEAD + FOOT)
    local head = CreateFrame("Frame", nil, line)
    head:SetSize(380, HEAD)
    head:SetPoint("TOP")
    local foot = T.Solid(line, C.black, "BACKGROUND", -5, 0.35)
    foot:SetPoint("TOPLEFT", 1, -HEAD)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    local rule = T.Solid(line, C.line, "BORDER", 1)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 1, -HEAD)
    rule:SetPoint("TOPRIGHT", -1, -HEAD)
    local ends = {}
    for i, side in ipairs({ "LEFT", "RIGHT" }) do
        local sign = i == 1 and 1 or -1
        local glow = T.Gradient(line, "BACKGROUND", -4, "HORIZONTAL", C.black, 0, C.black, 0)
        glow:SetSize(150, HEAD + FOOT - 2)
        glow:SetPoint(side, sign, 0)
        local edge = T.Solid(line, C.raised, "ARTWORK")
        edge:SetSize(3, HEAD + FOOT - 2)
        edge:SetPoint(side, sign, 0)
        local rate = T.Text(head, 24, C.text, true, side)
        rate:SetPoint(side, 16 * sign, 0)
        local team = T.Text(head, 11, C.text, true, side)
        team:SetPoint("TOP" .. side, 76 * sign, -11)
        local count = T.Text(head, 11, C.dim, false, side)
        count:SetPoint("TOP" .. side, 76 * sign, -27)
        local bar = T.Solid(head, C.raised, "ARTWORK")
        bar:SetHeight(6)
        bar:SetPoint(side, head, "CENTER", -BAR / 2 * sign, 0)
        -- The average PvP rank: under the bar, from its end inwards, beside how many are counted
        local rank = T.Text(head, 11, C.dim, true, side)
        rank:SetPoint(side, head, "CENTER", -BAR / 2 * sign, -RISE)
        -- Who plays what, the healers first: an icon and how many, from the edge inwards
        local slots = {}
        local other = i == 1 and "RIGHT" or "LEFT"
        for n, role in ipairs(ROLE_ORDER) do
            local icon = T.Image(line, ns.ROLES[role].file, 13, "ARTWORK")
            icon:SetPoint("BOTTOM" .. side, (14 + (n - 1) * SLOT + (n > 1 and WIDE or 0)) * sign, 5)
            local number = T.Text(line, 11, C.dim, role == "heal", side)
            number:SetPoint(side, icon, other, 3 * sign, 0)
            slots[role] = { icon = icon, number = number }
        end
        local unknown = T.Text(line, 11, C.faint, false, side)
        unknown:SetPoint("BOTTOM" .. side, (14 + #ROLE_ORDER * SLOT + WIDE) * sign, 6)
        ends[i] = { rate = rate, team = team, count = count, bar = bar, glow = glow, edge = edge, slots = slots, unknown = unknown, rank = rank }
    end
    local middle = T.Solid(head, C.text, "OVERLAY")
    middle:SetSize(2, 14)
    middle:SetPoint("CENTER")
    line.ends = ends

    -- first: the side on the left. data[side] = { rate or nil, counted, players,
    -- roles = { heal = n, maybe = n, ... , unknown = n }, premade = players of one guild or nil,
    -- rank = the average PvP rank or nil }
    function line.Show2(first, data)
        local a, b = data[first], data[1 - first]
        -- With ranks under it the bar is raised, beside the names of the teams
        local rise = (a.rank or b.rank) and RISE or 0
        middle:ClearAllPoints()
        middle:SetPoint("CENTER", 0, rise)
        local share = 0.5
        if a[1] and b[1] and a[1] + b[1] > 0 then share = a[1] / (a[1] + b[1]) end
        for i, side in ipairs({ first, 1 - first }) do
            local e, d = ends[i], data[side]
            local rate = d[1] and math.floor(d[1] + 0.5)
            local color = TEAM[side][2]
            e.rate:SetText(rate and ("|c%s%d%%|r"):format(ns.ColorOf(rate), rate) or "|cff9a928a?|r")
            -- With a dot and a number: so many of one guild, likely a premade
            local group = d.premade and (" |T%sCircle:8:8:0:0:64:64:0:64:0:64:255:209:0|t|cffffd100%d|r"):format(MEDIA, d.premade) or ""
            e.team:SetText(i == 1 and TEAM[side][1] .. group or group:gsub("^ ", "") .. (group ~= "" and " " or "") .. TEAM[side][1])
            e.team:SetTextColor(unpack(color))
            e.count:SetText((L["%d of %d"]):format(d[2], d[3]))
            e.edge:SetColorTexture(color[1], color[2], color[3], 1)
            local strong, none = CreateColor(color[1], color[2], color[3], 0.28), CreateColor(color[1], color[2], color[3], 0)
            e.glow:SetGradient("HORIZONTAL", i == 1 and strong or none, i == 1 and none or strong)
            e.bar:SetColorTexture(color[1], color[2], color[3], 1)
            local sign, outer = i == 1 and 1 or -1, i == 1 and "LEFT" or "RIGHT"
            e.bar:ClearAllPoints()
            e.bar:SetPoint(outer, head, "CENTER", -BAR / 2 * sign, rise)
            e.bar:SetWidth(math.max(1, BAR * (i == 1 and share or 1 - share)))
            -- A team of nobody with a rank has it dim, as a role nobody plays
            local unranked = d.rank == 0
            e.rank:SetText(unranked and "R0" or d.rank and ("R%.1f"):format(d.rank) or "")
            e.rank:SetTextColor(unpack(unranked and C.faint or C.dim))
            local roles = d.roles or {}
            for role, slot in pairs(e.slots) do
                local n = roles[role] or 0
                local maybe = role == "heal" and roles.maybe or 0
                slot.number:SetText(maybe > 0 and ("%d|cff9a928a+%d|r"):format(n, maybe) or tostring(n))
                slot.icon:SetAlpha(n > 0 and 1 or maybe > 0 and 0.6 or 0.3)
                slot.number:SetTextColor(unpack(n == 0 and C.faint or role == "heal" and C.text or C.dim))
            end
            local n = roles.unknown or 0
            e.unknown:SetText(n > 0 and "?" .. n or "")
        end
    end
    return line
end
