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
    card = Hex("141212"),
    alt = Hex("191616"),       -- every other row
    raised = Hex("2A2625"),
    line = Hex("2C2725"),
    text = Hex("F2EEE8"),
    dim = Hex("9A928A"),
    faint = Hex("6A635D"),
    gold = Hex("E8B04A"),
    red = Hex("D8483C"),       -- Horde
    blue = Hex("4A86E8"),      -- Alliance
    black = { 0, 0, 0 },
    white = { 1, 1, 1 },
}
local C = T.color

--------------------------------------------------------------------------------------
-- Text and shapes
--------------------------------------------------------------------------------------

local texts = {}

function T.Font(text, size, strong)
    -- Our font has Latin letters only
    if not ns.latin then return text:SetFont(STANDARD_TEXT_FONT, size, "") end
    local file = MEDIA .. (strong and "BGWR-SemiBold.ttf" or "BGWR-Medium.ttf")
    -- A font file added while the game runs is not found until the next start
    if not text:SetFont(file, size, "") then text:SetFont(STANDARD_TEXT_FONT, size, "") end
end

function T.Text(parent, size, color, strong, justify)
    local text = parent:CreateFontString(nil, "OVERLAY")
    T.Font(text, size, strong)
    text:SetTextColor(unpack(color or C.text))
    text:SetJustifyH(justify or "LEFT")
    texts[#texts + 1] = { text = text, size = size }
    return text
end

-- A text the client could not draw in our font is shown in the game's own
function T.CheckTexts()
    for _, entry in ipairs(texts) do
        local shown = ns.Call(entry.text.GetText, entry.text)
        local width = ns.Call(entry.text.GetStringWidth, entry.text)
        if type(shown) == "string" and shown ~= "" and type(width) == "number" and width < 1 then
            entry.text:SetFont(STANDARD_TEXT_FONT, entry.size, "")
        end
    end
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

function T.Card(parent, x, y, width, height)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(width, height)
    card:SetPoint("TOPLEFT", x, y)
    T.Solid(card, C.card, "BACKGROUND", -2):SetAllPoints(card)
    T.Border(card, C.line, "BORDER", 0.7)
    return card
end

-- Label and, under it, what it means
local function Words(row, label, about)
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

--------------------------------------------------------------------------------------
-- Controls: each has Sync(), which shows the stored value
--------------------------------------------------------------------------------------

-- The on/off switch alone: a track and a knob that slides
local function Switch(parent)
    local switch = CreateFrame("Frame", nil, parent)
    switch:SetSize(38, 20)
    local track = {}
    local function Part(file, l, r, anchor, width)
        local tex = switch:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(file)
        if l then tex:SetTexCoord(l, r, 0, 1) end
        tex:SetSize(width, 20)
        tex:SetPoint(anchor)
        track[#track + 1] = tex
    end
    Part(MEDIA .. "Circle", 0, 0.5, "LEFT", 10)
    Part("Interface\\Buttons\\WHITE8X8", nil, nil, "CENTER", 18)
    Part(MEDIA .. "Circle", 0.5, 1, "RIGHT", 10)
    local knob = T.Circle(switch, C.text, 14, "OVERLAY")

    local at, goal                      -- 0 off ... 1 on
    local function Mix(i, from, to) return from[i] + (to[i] - from[i]) * at end
    local function Draw()
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", switch, "LEFT", 10 + 18 * at, 0)
        knob:SetVertexColor(Mix(1, C.dim, C.white), Mix(2, C.dim, C.white), Mix(3, C.dim, C.white), 1)
        for _, tex in ipairs(track) do
            tex:SetVertexColor(Mix(1, C.raised, C.gold), Mix(2, C.raised, C.gold), Mix(3, C.raised, C.gold), 1)
        end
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

function T.Slider(parent, width, height, label, low, high, get, set)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, height)
    Words(row, label)
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(44, 24)
    box:SetPoint("RIGHT", -16, 0)
    T.Solid(box, C.side, "BACKGROUND", 1):SetAllPoints(box)
    T.Border(box, C.line)
    local value = T.Text(box, 13, C.text, true, "CENTER")
    value:SetPoint("CENTER")

    local length = 130
    local slider = CreateFrame("Slider", nil, row)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(length, 20)
    slider:SetPoint("RIGHT", -72, 0)
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    local groove = T.Solid(slider, C.raised, "BACKGROUND", 2)
    groove:SetSize(length, 4)
    groove:SetPoint("LEFT")
    local fill = T.Solid(slider, C.gold, "BORDER")
    fill:SetHeight(4)
    fill:SetPoint("LEFT")
    slider:SetThumbTexture(MEDIA .. "Circle")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(14, 14)
    thumb:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    slider:SetScript("OnEnter", function() thumb:SetVertexColor(1, 1, 1, 1) end)
    slider:SetScript("OnLeave", function() thumb:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1) end)

    row.Sync = function()
        local v = get()
        value:SetText(tostring(v))
        fill:SetWidth(math.max(1, 7 + (length - 14) * (v - low) / (high - low)))
        slider:SetValue(v)
    end
    slider:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        if v ~= get() then set(v) end
    end)
    return row
end

-- One of several: a click shows the next, a right click the one before
function T.Cycle(parent, width, height, label, values, names, get, set)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hover = T.Solid(row, C.white, "BACKGROUND", 1, 0.04)
    hover:SetAllPoints(row)
    hover:Hide()
    Words(row, label)
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(190, 24)
    box:SetPoint("RIGHT", -16, 0)
    T.Solid(box, C.side, "BACKGROUND", 1):SetAllPoints(box)
    local border = T.Border(box, C.line)
    local value = T.Text(box, 13, C.text, true, "CENTER")
    value:SetPoint("CENTER")
    for _, arrow in ipairs({ { "<", "LEFT", 8 }, { ">", "RIGHT", -8 } }) do
        local mark = T.Text(box, 13, C.gold, true, "CENTER")
        mark:SetPoint(arrow[2], arrow[3], 0)
        mark:SetText(arrow[1])
    end
    row:SetScript("OnEnter", function()
        hover:Show()
        border.Color(C.gold)
    end)
    row:SetScript("OnLeave", function()
        hover:Hide()
        border.Color(C.line)
    end)
    row:SetScript("OnClick", function(_, which)
        local at = 1
        for i, v in ipairs(values) do
            if v == get() then at = i end
        end
        at = (at - 1 + (which == "RightButton" and -1 or 1)) % #values + 1
        set(values[at])
    end)
    row.Sync = function() value:SetText(names[get()] or tostring(get())) end
    return row
end

-- kind: nil, "gold" or "red"
function T.Button(parent, width, label, onClick, kind)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 34)
    local edge = kind == "gold" and C.gold or kind == "red" and C.red or C.raised
    local back = T.Solid(button, C.card, "BACKGROUND", 1)
    back:SetAllPoints(button)
    local border = T.Border(button, edge)
    local text = T.Text(button, 13, kind == "gold" and C.gold or C.text, true, "CENTER")
    text:SetPoint("CENTER")
    text:SetText(label)
    button.SetLabel = function(new, warn)
        text:SetText(new)
        text:SetTextColor(unpack(warn and C.red or kind == "gold" and C.gold or C.text))
    end
    button:SetScript("OnEnter", function()
        back:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
        border.Color(kind and edge or C.dim)
    end)
    button:SetScript("OnLeave", function()
        back:SetColorTexture(C.card[1], C.card[2], C.card[3], 1)
        border.Color(edge)
    end)
    button:SetScript("OnMouseDown", function() text:SetPoint("CENTER", 0, -1) end)
    button:SetScript("OnMouseUp", function() text:SetPoint("CENTER", 0, 0) end)
    button:SetScript("OnClick", onClick)
    return button
end

function T.IconButton(parent, file, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    T.Solid(button, C.side, "BACKGROUND", 1, 0.75):SetAllPoints(button)
    local border = T.Border(button, C.raised)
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
    T.Solid(box, C.side, "BACKGROUND", 1):SetAllPoints(box)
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

--------------------------------------------------------------------------------------
-- Both teams in one line: the player's own on the left
--------------------------------------------------------------------------------------

local TEAM = { [0] = { L["HORDE"], C.red }, [1] = { L["ALLIANCE"], C.blue } }
local BAR = 104

function T.TeamLine(name, parent)
    local line = T.Panel(parent, name, 380, 50)
    local ends = {}
    for i, side in ipairs({ "LEFT", "RIGHT" }) do
        local sign = i == 1 and 1 or -1
        local glow = T.Gradient(line, "BACKGROUND", -4, "HORIZONTAL", C.black, 0, C.black, 0)
        glow:SetSize(150, 48)
        glow:SetPoint(side, sign, 0)
        local edge = T.Solid(line, C.raised, "ARTWORK")
        edge:SetSize(3, 48)
        edge:SetPoint(side, sign, 0)
        local rate = T.Text(line, 24, C.text, true, side)
        rate:SetPoint(side, 16 * sign, 0)
        local team = T.Text(line, 11, C.text, true, side)
        team:SetPoint("TOP" .. side, 76 * sign, -11)
        local count = T.Text(line, 11, C.dim, false, side)
        count:SetPoint("TOP" .. side, 76 * sign, -27)
        local bar = T.Solid(line, C.raised, "ARTWORK")
        bar:SetHeight(6)
        bar:SetPoint(side, line, "CENTER", -BAR / 2 * sign, 0)
        ends[i] = { rate = rate, team = team, count = count, bar = bar, glow = glow, edge = edge }
    end
    local middle = T.Solid(line, C.text, "OVERLAY")
    middle:SetSize(2, 14)
    middle:SetPoint("CENTER")
    line.ends = ends

    -- first: the side on the left. data[side] = { rate or nil, counted, players }
    function line.Show2(first, data)
        local a, b = data[first], data[1 - first]
        local share = 0.5
        if a[1] and b[1] and a[1] + b[1] > 0 then share = a[1] / (a[1] + b[1]) end
        for i, side in ipairs({ first, 1 - first }) do
            local e, d = ends[i], data[side]
            local rate = d[1] and math.floor(d[1] + 0.5)
            local color = TEAM[side][2]
            e.rate:SetText(rate and ("|c%s%d%%|r"):format(ns.ColorOf(rate), rate) or "|cff9a928a?|r")
            e.team:SetText(TEAM[side][1])
            e.team:SetTextColor(unpack(color))
            e.count:SetText((L["%d of %d"]):format(d[2], d[3]))
            e.edge:SetColorTexture(color[1], color[2], color[3], 1)
            local strong, none = CreateColor(color[1], color[2], color[3], 0.28), CreateColor(color[1], color[2], color[3], 0)
            e.glow:SetGradient("HORIZONTAL", i == 1 and strong or none, i == 1 and none or strong)
            e.bar:SetColorTexture(color[1], color[2], color[3], 1)
            e.bar:SetWidth(math.max(1, BAR * (i == 1 and share or 1 - share)))
        end
    end
    return line
end
