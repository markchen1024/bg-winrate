-- The minimap button and the settings window.

local _, ns = ...

local ICON = "Interface\\AddOns\\BGWinRate\\Media\\Icon"
local FRIEND_PLATES = "nameplateShowFriendlyPlayers"

local opt
local window, button
local widgets = {}             -- each has Sync(), which shows the stored value

--------------------------------------------------------------------------------------
-- Minimap button
--------------------------------------------------------------------------------------

local function Place()
    -- A button collector that took the button keeps it where it put it
    if button:GetParent() ~= Minimap then return end
    local angle = math.rad(opt.angle)
    local radius = Minimap:GetWidth() / 2 + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local x, y = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    if not (x and cx) then return end
    opt.angle = math.deg(math.atan2(cy / scale - y, cx / scale - x)) % 360
    Place()
end

local function ShowTooltip(self)
    local known, games, shown = ns.Counts()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("BG WinRate", 1, 1, 1)
    GameTooltip:AddLine(ns.IsEnabled() and "Shown on nameplates" or "Hidden",
        ns.IsEnabled() and 0.4 or 1, ns.IsEnabled() and 0.9 or 0.4, 0.4)
    GameTooltip:AddLine(("%d players known, %d with games, %d on screen"):format(known, games, shown), 0.6, 0.85, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: settings", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Right-click: show or hide the win rates", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function BuildButton()
    button = CreateFrame("Button", "BGWinRateMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 6, -5)
    icon:SetTexture(ICON)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function(self, which)
        if which == "RightButton" then
            ns.SetEnabled(not ns.IsEnabled())
            ns.SyncOptions()
            ShowTooltip(self)
        else
            ns.ToggleOptions()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        if self:GetParent() == Minimap then self:SetScript("OnUpdate", FollowCursor) end
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Built only when wanted, so a collector never shows a button that was switched off
local function UpdateButton()
    if opt.minimap and not button then BuildButton() end
    if not button then return end
    button:SetShown(opt.minimap)
    button.icon:SetDesaturated(not ns.IsEnabled())
    Place()
end

--------------------------------------------------------------------------------------
-- Settings window
--------------------------------------------------------------------------------------

local T = ns.Theme
local C = T.color

local WIDTH, HEIGHT = 680, 520
local HEADER, SIDE = 58, 156
local PAGE = WIDTH - SIDE - 48         -- width of a page

local pages = {}                       -- { name, frame, tab } in order

local function Changed()
    ns.RefreshAll()
    ns.SyncOptions()
end

local function Add(widget)
    widgets[#widgets + 1] = widget
    return widget
end

local function ShowPage(name)
    for _, page in ipairs(pages) do
        local on = page.name == name
        page.frame:SetShown(on)
        page.tab.Select(on)
    end
end

local function Page(name)
    local frame = CreateFrame("Frame", nil, window)
    frame:SetSize(PAGE, HEIGHT - HEADER - 40)
    frame:SetPoint("TOPLEFT", SIDE + 24, -HEADER - 18)
    frame.y = 0

    local tab = CreateFrame("Button", nil, window)
    tab:SetSize(SIDE - 20, 34)
    tab:SetPoint("TOPLEFT", 10, -HEADER - 14 - 38 * #pages)
    local back = T.Round(tab, C.card, "BACKGROUND", 2)
    back:SetAllPoints(tab)
    local mark = T.Solid(tab, C.gold, "ARTWORK")
    mark:SetSize(3, 16)
    mark:SetPoint("LEFT", 0, 0)
    local text = T.Text(tab, 12, C.dim, true)
    text:SetPoint("LEFT", 14, 0)
    text:SetText(name)
    local selected
    tab.Select = function(on)
        selected = on
        back:SetShown(on)
        mark:SetShown(on)
        text:SetTextColor(unpack(on and C.text or C.dim))
    end
    tab:SetScript("OnEnter", function() text:SetTextColor(unpack(C.text)) end)
    tab:SetScript("OnLeave", function() tab.Select(selected) end)
    tab:SetScript("OnClick", function() ShowPage(name) end)
    pages[#pages + 1] = { name = name, frame = frame, tab = tab }
    return frame
end

-- A captioned card with room for a number of rows
local function Section(page, caption, rows, height)
    local text = T.Text(page, 11, C.dim, true)
    text:SetPoint("TOPLEFT", 2, page.y)
    text:SetText(caption)
    height = height or rows * 32 + 8
    local card = T.Card(page, 0, page.y - 20, PAGE, height)
    card.y = -4
    page.y = page.y - 20 - height - 14
    return card
end

local function Toggle(card, label, get, set)
    local row = T.Toggle(card, 4, card.y, PAGE - 8, label, get, function(on)
        set(on)
        Changed()
    end)
    card.y = card.y - 32
    return Add(row)
end

local function OptionToggle(card, label, key)
    return Toggle(card, label, function() return opt[key] end, function(on) opt[key] = on end)
end

local function OptionSlider(card, label, key, low, high)
    Add(T.Slider(card, 4, card.y, PAGE - 8, label, low, high, function() return opt[key] end, function(v)
        opt[key] = v
        Changed()
    end))
    card.y = card.y - 32
end

-- Acts on the second click
local function SureButton(parent, width, label, action)
    local button, sure, clicks = nil, false, 0
    local function Calm()
        sure = false
        button.SetLabel(label)
    end
    button = T.Button(parent, width, label, function()
        clicks = clicks + 1
        local mine = clicks
        if sure then
            Calm()
            action()
            return ns.SyncOptions()
        end
        sure = true
        button.SetLabel("Click again to clear", true)
        C_Timer.After(4, function()
            if clicks == mine then Calm() end
        end)
    end)
    return button
end

-- Two drawn nameplates with the win rate where it will be
local function Preview(card)
    local samples = { { "Friendly player", C.blue, { 57, 38 } }, { "Enemy player", C.red, { 24, 11 } } }
    for i, sample in ipairs(samples) do
        local x = (PAGE / 2) * (i - 1) + 34
        local edge = T.Solid(card, { 0, 0, 0 }, "ARTWORK", 0)
        edge:SetSize(122, 12)
        edge:SetPoint("TOPLEFT", x - 1, -50)
        local bar = T.Solid(card, sample[2], "ARTWORK", 1)
        bar:SetSize(120, 10)
        bar:SetPoint("TOPLEFT", x, -51)
        local name = T.Text(card, 11, C.text, false, "CENTER")
        name:SetPoint("BOTTOM", bar, "TOP", 0, 4)
        name:SetText(sample[1])
        local rate = card:CreateFontString(nil, "OVERLAY")
        Add({ Sync = function()
            rate:SetFont(STANDARD_TEXT_FONT, opt.size, "OUTLINE")
            rate:ClearAllPoints()
            rate:SetPoint("LEFT", name, "RIGHT", 4 + opt.x, opt.y)
            rate:SetText(ns.Colored(sample[3], ""))
            local shown = ns.IsEnabled()
            if i == 1 then shown = shown and opt.friends else shown = shown and opt.enemies end
            rate:SetShown(shown)
        end })
    end
end

-- The colours as one band from 20 to 90 %, with a handle at every border
local LOW, HIGH = 20, 90

local function Band(card)
    local width = PAGE - 48
    local function X(value)
        return 24 + width * (math.max(LOW, math.min(HIGH, value)) - LOW) / (HIGH - LOW)
    end
    local parts = {}
    for i = 5, 1, -1 do
        local part = card:CreateTexture(nil, "ARTWORK")
        part:SetHeight(18)
        parts[i] = part
    end
    for i = 1, 4 do
        local key = "tier" .. i
        local handle = CreateFrame("Button", nil, card)
        handle:SetSize(22, 46)
        local stem = T.Solid(handle, C.text, "OVERLAY")
        stem:SetSize(2, 24)
        stem:SetPoint("TOP", 0, -5)
        T.Circle(handle, C.text, 12, "OVERLAY"):SetPoint("TOP")
        local text = T.Text(handle, 11, C.text, true, "CENTER")
        text:SetPoint("BOTTOM")
        handle.Drag = function()
            local cursor = GetCursorPosition() / card:GetEffectiveScale()
            local value = LOW + (cursor - card:GetLeft() - 24) / width * (HIGH - LOW)
            value = math.max(LOW, math.min(HIGH, math.floor(value + 0.5)))
            -- A colour starts at least one per cent below the better one
            local above, below = opt["tier" .. (i - 1)], opt["tier" .. (i + 1)]
            if above then value = math.min(value, above - 1) end
            if below then value = math.max(value, below + 1) end
            if value == opt[key] then return end
            opt[key] = value
            Changed()
        end
        handle:SetScript("OnMouseDown", function(self) self:SetScript("OnUpdate", self.Drag) end)
        handle:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
        handle:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        handle.tier = i
        Add(handle).Sync = function()
            handle:ClearAllPoints()
            handle:SetPoint("TOP", card, "TOPLEFT", X(opt[key]), -28)
            text:SetText(tostring(opt[key]))
        end
    end
    Add({ Sync = function()
        for i = 1, 5 do
            local from = i == 5 and 24 or X(opt["tier" .. i])
            local to = i == 1 and 24 + width or X(opt["tier" .. (i - 1)])
            local color = ns.COLORS[i]
            parts[i]:SetColorTexture(tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255,
                tonumber(color:sub(7, 8), 16) / 255, 1)
            parts[i]:SetWidth(math.max(1, to - from))
            parts[i]:ClearAllPoints()
            parts[i]:SetPoint("TOPLEFT", from, -36)
        end
    end })
end

local function Tile(page, x, y, label, get)
    local width = (PAGE - 12) / 2
    local card = T.Card(page, x * (width + 12), y, width, 70)
    local number = T.Text(card, 24, C.text, true)
    number:SetPoint("TOPLEFT", 14, -12)
    local text = T.Text(card, 11, C.dim)
    text:SetPoint("TOPLEFT", 14, -46)
    text:SetText(label)
    return Add({ Sync = function() number:SetText(tostring(get())) end })
end

local function BuildHeader()
    local icon = window:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", 14, -11)
    local title = T.Text(window, 16, C.text, true)
    title:SetPoint("TOPLEFT", 60, -13)
    title:SetText("BG WinRate")
    local under = T.Text(window, 11, C.dim)
    under:SetPoint("TOPLEFT", 60, -34)
    under:SetText("Battleground win rates on nameplates")

    local close = CreateFrame("Button", nil, window)
    close:SetSize(32, 32)
    close:SetPoint("TOPRIGHT", -10, -13)
    local cross = close:CreateTexture(nil, "ARTWORK")
    cross:SetTexture(T.MEDIA .. "Close")
    cross:SetAllPoints(close)
    cross:SetVertexColor(unpack(C.dim))
    close:SetScript("OnEnter", function() cross:SetVertexColor(unpack(C.text)) end)
    close:SetScript("OnLeave", function() cross:SetVertexColor(unpack(C.dim)) end)
    close:SetScript("OnClick", function() window:Hide() end)

    Add(T.Toggle(window, WIDTH - 178, -13, 124, "Enabled", ns.IsEnabled, function(on)
        ns.SetEnabled(on)
        ns.SyncOptions()
    end))

    -- Horde to Alliance, the colours of the icon's banners
    local left = T.Solid(window, { 1, 1, 1 }, "ARTWORK")
    left:SetSize(WIDTH / 2 - 1, 2)
    left:SetPoint("TOPLEFT", 1, -HEADER)
    left:SetGradient("HORIZONTAL", CreateColor(C.red[1], C.red[2], C.red[3], 1), CreateColor(C.gold[1], C.gold[2], C.gold[3], 1))
    local right = T.Solid(window, { 1, 1, 1 }, "ARTWORK")
    right:SetSize(WIDTH / 2 - 1, 2)
    right:SetPoint("TOPRIGHT", -1, -HEADER)
    right:SetGradient("HORIZONTAL", CreateColor(C.gold[1], C.gold[2], C.gold[3], 1), CreateColor(C.blue[1], C.blue[2], C.blue[3], 1))
end

local function BuildWindow()
    window = T.Panel(UIParent, "BGWinRateOptionsWindow", WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:Hide()
    tinsert(UISpecialFrames, "BGWinRateOptionsWindow")   -- Escape closes it
    BuildHeader()

    local side = T.Solid(window, C.side, "BACKGROUND", -5)
    side:SetPoint("TOPLEFT", 1, -HEADER - 2)
    side:SetPoint("BOTTOMRIGHT", window, "BOTTOMLEFT", SIDE, 6)

    local page = Page("Where and who")
    local card = Section(page, "Show win rates", 2)
    OptionToggle(card, "In battlegrounds", "inBG")
    OptionToggle(card, "Outside battlegrounds", "outside")
    card = Section(page, "Players", 2)
    OptionToggle(card, "Friendly players", "friends")
    OptionToggle(card, "Enemy players", "enemies")
    card = Section(page, "Game", 2)
    local plates = Toggle(card, "Friendly player nameplates",
        function() return ns.Call(C_CVar.GetCVar, FRIEND_PLATES) == "1" end,
        function(on)
            if InCombatLockdown() then return ns.Say("not in combat") end
            pcall(C_CVar.SetCVar, FRIEND_PLATES, on and "1" or "0")
        end)
    OptionToggle(card, "Minimap button", "minimap")

    page = Page("Text")
    Preview(Section(page, "Preview", nil, 84))
    card = Section(page, "Place and size", 3)
    OptionSlider(card, "Size", "size", 7, 20)
    OptionSlider(card, "Left or right", "x", -80, 80)
    OptionSlider(card, "Down or up", "y", -40, 40)
    card = Section(page, "Content", 4)
    OptionToggle(card, "Number of games", "games")
    OptionToggle(card, "In a battleground, only its own games", "thisMap")
    OptionToggle(card, "\"-\" for players without games", "noGames")
    OptionToggle(card, "\"...\" while waiting, \"?\" for no answer", "waiting")

    page = Page("Colours")
    Band(Section(page, "Drag the handles: the win rate in % each colour starts at", nil, 92))
    local note = T.Text(page, 11, C.dim)
    note:SetPoint("TOPLEFT", 2, page.y)
    note:SetWidth(PAGE - 4)
    note:SetText("At the default settings, about a fifth of the players you met has each colour.")

    page = Page("Battleground")
    card = Section(page, "Team comparison", nil, 110)
    OptionToggle(card, "Compare the two teams on screen", "teams")
    local sample = T.TeamLine(nil, card)
    sample:SetPoint("TOP", 0, -50)
    Add({ Sync = function() sample.Show2(0, { [0] = { 58, 14, 16 }, [1] = { 52, 15, 15 } }) end })
    card = Section(page, "Players met before", 2)
    OptionToggle(card, "List them in chat when a match starts", "metChat")
    OptionToggle(card, "Games with and against in the tooltip", "metTooltip")
    T.Button(page, 190, "Reset team line position", ns.ResetTeams):SetPoint("TOPLEFT", 0, page.y)

    page = Page("Data")
    local tiles = {
        Tile(page, 0, 0, "players known", function() return (ns.Counts()) end),
        Tile(page, 1, 0, "of them with games", function() return (select(2, ns.Counts())) end),
        Tile(page, 0, -82, "on screen now", function() return (select(3, ns.Counts())) end),
        Tile(page, 1, -82, "met in battlegrounds", ns.MetCount),
    }
    local blocked = T.Text(page, 12, C.red, true)
    blocked:SetPoint("TOPLEFT", 2, -240)
    blocked:SetText("The game blocked the queries. /reload to try again.")
    Add({ Sync = function() blocked:SetShown(ns.Blocked()) end })
    SureButton(page, 150, "Clear win rates", ns.Clear):SetPoint("TOPLEFT", 0, -176)
    SureButton(page, 150, "Clear players met", ns.ClearMet):SetPoint("TOPLEFT", 162, -176)

    T.Button(window, SIDE - 20, "Default settings", function()
        local angle = opt.angle
        for key, value in pairs(ns.DEFAULTS) do opt[key] = value end
        opt.angle = angle
        Changed()
    end):SetPoint("BOTTOMLEFT", 10, 12)

    ShowPage("Where and who")

    -- The counts go on changing while the window is open
    local since = 0
    window:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        for _, tile in ipairs(tiles) do tile.Sync() end
        plates.Sync()
    end)
end

--------------------------------------------------------------------------------------
-- Used by BGWinRate.lua
--------------------------------------------------------------------------------------

function ns.SyncOptions()
    UpdateButton()
    ns.UpdateTeams()
    for _, widget in ipairs(widgets) do widget.Sync() end
end

function ns.ToggleOptions()
    if not window then BuildWindow() end
    window:SetShown(not window:IsShown())
    if window:IsShown() then ns.SyncOptions() end
end

function ns.InitOptions(options)
    opt = options
    UpdateButton()
end
