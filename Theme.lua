-- The look: colours, text and the controls the window and the team line are built of.

local _, ns = ...

local MEDIA = "Interface\\AddOns\\BGWinRate\\Media\\"
local T = { MEDIA = MEDIA }
ns.Theme = T

local function Hex(hex)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end

T.color = {
    back = Hex("12141A"),
    side = Hex("0E1015"),
    card = Hex("1B1E27"),
    raised = Hex("2A2F3B"),
    line = Hex("2E3340"),
    text = Hex("E9EBF1"),
    dim = Hex("8C93A4"),
    gold = Hex("F2B632"),
    red = Hex("E0463C"),       -- Horde
    blue = Hex("3D7DE8"),      -- Alliance
}
local C = T.color

function T.Text(parent, size, color, strong, justify)
    local text = parent:CreateFontString(nil, "OVERLAY")
    local file = MEDIA .. (strong and "Inter-SemiBold.ttf" or "Inter-Medium.ttf")
    -- A font file added while the game runs is not found until the next start
    if not text:SetFont(file, size, "") then text:SetFont(STANDARD_TEXT_FONT, size, "") end
    text:SetTextColor(unpack(color or C.text))
    text:SetJustifyH(justify or "LEFT")
    return text
end

function T.Solid(parent, color, layer, sub)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    tex:SetColorTexture(color[1], color[2], color[3], 1)
    return tex
end

-- A rectangle with rounded corners; file "Outline" draws its edge only
function T.Round(parent, color, layer, sub, file)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    tex:SetTexture(MEDIA .. (file or "Round"))
    tex:SetTextureSliceMargins(8, 8, 8, 8)
    tex:SetTextureSliceMode(0)
    tex:SetVertexColor(color[1], color[2], color[3], 1)
    return tex
end

local function Circle(parent, color, size, layer)
    local tex = parent:CreateTexture(nil, layer or "ARTWORK")
    tex:SetTexture(MEDIA .. "Circle")
    tex:SetVertexColor(color[1], color[2], color[3], 1)
    tex:SetSize(size, size)
    return tex
end
T.Circle = Circle

function T.Panel(parent, name, width, height)
    local panel = CreateFrame("Frame", name, parent)
    panel:SetSize(width, height)
    local shadow = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetTexture(MEDIA .. "Shadow")
    shadow:SetTextureSliceMargins(48, 48, 48, 48)
    shadow:SetTextureSliceMode(0)
    shadow:SetPoint("TOPLEFT", -24, 24)
    shadow:SetPoint("BOTTOMRIGHT", 24, -24)
    T.Round(panel, C.back, "BACKGROUND", -6):SetAllPoints(panel)
    T.Round(panel, C.line, "BORDER", 0, "Outline"):SetAllPoints(panel)
    return panel
end

function T.Card(parent, x, y, width, height)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(width, height)
    card:SetPoint("TOPLEFT", x, y)
    T.Round(card, C.card, "BACKGROUND", 0):SetAllPoints(card)
    return card
end

--------------------------------------------------------------------------------------
-- Controls: each has Sync(), which shows the stored value
--------------------------------------------------------------------------------------

-- The on/off switch alone: a track and a knob that slides
local function Switch(parent)
    local switch = CreateFrame("Frame", nil, parent)
    switch:SetSize(34, 18)
    local track = {}
    local function Part(file, l, r, anchor, width)
        local tex = switch:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(file)
        if l then tex:SetTexCoord(l, r, 0, 1) end
        tex:SetSize(width, 18)
        tex:SetPoint(anchor)
        track[#track + 1] = tex
    end
    Part(MEDIA .. "Circle", 0, 0.5, "LEFT", 9)
    Part("Interface\\Buttons\\WHITE8X8", nil, nil, "CENTER", 16)
    Part(MEDIA .. "Circle", 0.5, 1, "RIGHT", 9)
    local knob = Circle(switch, C.text, 14, "OVERLAY")

    local at, goal                      -- 0 off ... 1 on
    local function Draw()
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", switch, "LEFT", 9 + 16 * at, 0)
        for _, tex in ipairs(track) do
            tex:SetVertexColor(C.raised[1] + (C.gold[1] - C.raised[1]) * at,
                C.raised[2] + (C.gold[2] - C.raised[2]) * at, C.raised[3] + (C.gold[3] - C.raised[3]) * at, 1)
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

-- A whole clickable row: label on the left, switch on the right
function T.Toggle(parent, x, y, width, label, get, set)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, 32)
    row:SetPoint("TOPLEFT", x, y)
    local hover = T.Round(row, C.raised, "BACKGROUND", 1)
    hover:SetAllPoints(row)
    hover:SetAlpha(0.45)
    hover:Hide()
    local text = T.Text(row, 12)
    text:SetPoint("LEFT", 12, 0)
    text:SetText(label)
    local switch = Switch(row)
    switch:SetPoint("RIGHT", -12, 0)
    row:SetScript("OnEnter", function() hover:Show() end)
    row:SetScript("OnLeave", function() hover:Hide() end)
    row:SetScript("OnClick", function() set(not get()) end)
    row.Sync = function() switch.Show01(get()) end
    return row
end

function T.Slider(parent, x, y, width, label, low, high, get, set)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 32)
    row:SetPoint("TOPLEFT", x, y)
    local text = T.Text(row, 12)
    text:SetPoint("LEFT", 12, 0)
    text:SetText(label)
    local value = T.Text(row, 12, C.gold, true, "RIGHT")
    value:SetPoint("RIGHT", -12, 0)

    local length = width - 190
    local slider = CreateFrame("Slider", nil, row)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(length, 18)
    slider:SetPoint("LEFT", 130, 0)
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    local groove = T.Solid(slider, C.raised, "BACKGROUND")
    groove:SetSize(length, 4)
    groove:SetPoint("LEFT")
    local fill = T.Solid(slider, C.gold, "BORDER")
    fill:SetHeight(4)
    fill:SetPoint("LEFT")
    slider:SetThumbTexture(MEDIA .. "Circle")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(14, 14)
    thumb:SetVertexColor(C.text[1], C.text[2], C.text[3], 1)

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
    row.slider = slider
    return row
end

function T.Button(parent, width, label, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 30)
    local back = T.Round(button, C.raised, "BACKGROUND", 1)
    back:SetAllPoints(button)
    local text = T.Text(button, 12, C.text, true, "CENTER")
    text:SetPoint("CENTER")
    text:SetText(label)
    button.SetLabel = function(new, warn)
        text:SetText(new)
        text:SetTextColor(unpack(warn and C.red or C.text))
    end
    button:SetScript("OnEnter", function() back:SetVertexColor(C.line[1] * 1.35, C.line[2] * 1.35, C.line[3] * 1.35, 1) end)
    button:SetScript("OnLeave", function() back:SetVertexColor(C.raised[1], C.raised[2], C.raised[3], 1) end)
    button:SetScript("OnClick", onClick)
    return button
end

--------------------------------------------------------------------------------------
-- Both teams in one line: the player's own on the left
--------------------------------------------------------------------------------------

local TEAM = { [0] = { "HORDE", C.red }, [1] = { "ALLIANCE", C.blue } }
local BAR = 92

function T.TeamLine(name, parent)
    local line = T.Panel(parent, name, 336, 42)
    local ends = {}
    for i, side in ipairs({ "LEFT", "RIGHT" }) do
        local sign = i == 1 and 1 or -1
        local rate = T.Text(line, 18, C.text, true, side)
        rate:SetPoint(side, 14 * sign, 0)
        local team = T.Text(line, 9, C.text, true, side)
        team:SetPoint("TOP" .. side, 68 * sign, -9)
        local count = T.Text(line, 9, C.dim, false, side)
        count:SetPoint("TOP" .. side, 68 * sign, -22)
        local bar = T.Solid(line, C.raised, "ARTWORK")
        bar:SetHeight(6)
        bar:SetPoint(side, line, "CENTER", -BAR / 2 * sign, 0)
        ends[i] = { rate = rate, team = team, count = count, bar = bar }
    end
    local middle = T.Solid(line, C.text, "OVERLAY")
    middle:SetSize(2, 12)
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
            e.rate:SetText(rate and ("|c%s%d%%|r"):format(ns.ColorOf(rate), rate) or "|cff8c93a4?|r")
            e.team:SetText(TEAM[side][1])
            e.team:SetTextColor(unpack(TEAM[side][2]))
            e.count:SetText(("%d of %d"):format(d[2], d[3]))
            local color = TEAM[side][2]
            e.bar:SetColorTexture(color[1], color[2], color[3], 1)
            e.bar:SetWidth(math.max(1, BAR * (i == 1 and share or 1 - share)))
        end
    end
    return line
end
