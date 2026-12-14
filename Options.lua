-- The minimap button and the settings window.

local _, ns = ...
local L = ns.L

local ICON = "Interface\\AddOns\\BGWinRate\\Media\\Icon"

local opt
local window, button
local widgets = {}             -- each has Sync(), which shows the stored value
local live = {}                -- of them, those that change on their own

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
    GameTooltip:AddLine(ns.IsEnabled() and L["Shown on nameplates"] or L["Hidden"],
        ns.IsEnabled() and 0.4 or 1, ns.IsEnabled() and 0.9 or 0.4, 0.4)
    GameTooltip:AddLine((L["%d players known, %d with games, %d on screen"]):format(known, games, shown), 0.6, 0.85, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Left-click: settings"], 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L["Right-click: show or hide the win rates"], 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L["Drag: move around the minimap"], 0.7, 0.7, 0.7)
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

local WIDTH, HEIGHT = 1000, 700
local SIDE, HERO, FOOT, PAD = 216, 124, 74, 32

local built = {}               -- [i] = { frame, nav }
local title, about
local current

local function Changed()
    ns.RefreshAll()
    ns.SyncOptions()
end

local kit = { width = WIDTH - SIDE - 2 * PAD, Changed = Changed }

function kit.Add(widget)
    widgets[#widgets + 1] = widget
    return widget
end

function kit.Live(widget)
    live[#live + 1] = widget
    return kit.Add(widget)
end

local function ShowPage(i)
    current = i
    for j, page in ipairs(built) do
        page.frame:SetShown(i == j)
        page.nav.Select(i == j)
    end
    title:SetText(ns.Pages[i].title)
    about:SetText(ns.Pages[i].about)
end

local function NavButton(i, page, y)
    local nav = CreateFrame("Button", nil, window)
    nav:SetSize(SIDE - 1, 40)
    nav:SetPoint("TOPLEFT", 1, y)
    local back = T.Gradient(nav, "BACKGROUND", 1, "HORIZONTAL", C.gold, 0.16, C.gold, 0.03)
    back:SetPoint("TOPLEFT")
    back:SetPoint("BOTTOMRIGHT", -1, 0)
    local hover = T.Solid(nav, C.white, "BACKGROUND", 0, 0.025)
    hover:SetPoint("TOPLEFT")
    hover:SetPoint("BOTTOMRIGHT", -1, 0)
    hover:Hide()
    local mark = T.Solid(nav, C.gold, "ARTWORK")
    mark:SetSize(3, 40)
    mark:SetPoint("LEFT")
    local icon = T.Image(nav, page.icon, 22, "ARTWORK", C.dim)
    icon:SetPoint("LEFT", 24, 0)
    local text = T.Text(nav, 14, C.dim, true)
    text:SetPoint("LEFT", 60, 0)
    text:SetText(page.name)
    nav.Select = function(on)
        back:SetShown(on)
        mark:SetShown(on)
        text:SetTextColor(unpack(on and C.text or C.dim))
        local color = on and C.gold or C.dim
        icon:SetVertexColor(color[1], color[2], color[3], 1)
    end
    nav:SetScript("OnEnter", function()
        hover:Show()
        text:SetTextColor(unpack(C.text))
        if current ~= i then icon:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end
    end)
    nav:SetScript("OnLeave", function()
        hover:Hide()
        nav.Select(current == i)
    end)
    nav:SetScript("OnClick", function() ShowPage(i) end)
    return nav
end

local function BuildSide()
    local back = T.Solid(window, C.side, "BACKGROUND", -5)
    back:SetPoint("TOPLEFT", 1, -1)
    back:SetPoint("BOTTOMRIGHT", window, "BOTTOMLEFT", SIDE, 1)
    local glow = T.Gradient(window, "BACKGROUND", -4, "VERTICAL", C.gold, 0.05, C.gold, 0)
    glow:SetSize(SIDE - 1, 200)
    glow:SetPoint("BOTTOMLEFT", 1, 1)
    local edge = T.Solid(window, C.line, "BORDER", 1)
    edge:SetSize(1, HEIGHT - 2)
    edge:SetPoint("TOPLEFT", SIDE, -1)

    local icon = T.Image(window, "Icon", 56, "ARTWORK")
    icon:SetPoint("TOPLEFT", 22, -26)
    local name = T.Text(window, 21, C.text, true)
    name:SetPoint("TOPLEFT", 90, -34)
    name:SetText("BG WinRate")
    local version = T.Text(window, 12, C.gold)
    version:SetPoint("TOPLEFT", 90, -60)
    local number = ns.Call(C_AddOns and C_AddOns.GetAddOnMetadata, "BGWinRate", "Version")
    -- Not packaged: the placeholder is still in the TOC
    if type(number) ~= "string" or number:find("@", 1, true) then number = "dev" end
    version:SetText(L["Version"] .. " " .. (number:gsub("^v", "")))

    local y, group = -112, nil
    for i, page in ipairs(ns.Pages) do
        if page.group ~= group then
            if group then y = y - 14 end
            group = page.group
            local text = T.Text(window, 11, C.faint, true)
            text:SetPoint("TOPLEFT", 24, y)
            text:SetText(group)
            y = y - 22
        end
        built[i] = { nav = NavButton(i, page, y) }
        y = y - 42
    end

    local card = T.Card(window, 16, -HEIGHT + 74, SIDE - 32, 54)
    local master = T.Toggle(card, SIDE - 32, 54, L["Enabled"], nil, ns.IsEnabled, function(on)
        ns.SetEnabled(on)
        ns.SyncOptions()
    end)
    master:SetPoint("TOPLEFT")
    kit.Add(master)
end

local function BuildHero()
    local art = T.Image(window, "Hero", nil, "BACKGROUND")
    art:SetDrawLayer("BACKGROUND", -4)
    art:SetSize(WIDTH - SIDE - 2, HERO)
    art:SetPoint("TOPRIGHT", -1, -1)
    local fade = T.Gradient(window, "BACKGROUND", -3, "VERTICAL", C.back, 1, C.back, 0)
    fade:SetSize(WIDTH - SIDE - 2, 46)
    fade:SetPoint("TOPRIGHT", -1, -HERO + 45)
    title = T.Text(window, 30, C.text, true)
    title:SetPoint("TOPLEFT", SIDE + PAD, -34)
    title:SetShadowColor(0, 0, 0, 0.9)
    title:SetShadowOffset(0, -2)
    about = T.Text(window, 14, C.dim)
    about:SetPoint("TOPLEFT", SIDE + PAD, -74)
    about:SetShadowColor(0, 0, 0, 0.9)          -- it lies on the picture
    about:SetShadowOffset(0, -1)
    local close = T.IconButton(window, "Close", 32, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", -16, -16)

    -- Horde to Alliance, the colours of the icon's banners
    local half = (WIDTH - SIDE - 2) / 2
    local left = T.Gradient(window, "ARTWORK", 1, "HORIZONTAL", C.red, 1, C.gold, 1)
    left:SetSize(half, 2)
    left:SetPoint("TOPLEFT", SIDE + 1, -HERO)
    local right = T.Gradient(window, "ARTWORK", 1, "HORIZONTAL", C.gold, 1, C.blue, 1)
    right:SetSize(half, 2)
    right:SetPoint("TOPRIGHT", -1, -HERO)
end

local function BuildFoot()
    local line = T.Solid(window, C.line, "BORDER", 1)
    line:SetSize(WIDTH - SIDE - 2, 1)
    line:SetPoint("BOTTOMRIGHT", -1, FOOT)
    -- The foot is a bar of its own: a shade darker than the page, under a line
    local bar = T.Solid(window, C.side, "BACKGROUND", -3)
    bar:SetSize(WIDTH - SIDE - 2, FOOT - 1)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    -- Acts on the second click
    local reset, sure, clicks = nil, false, 0
    reset = T.Button(window, 170, L["Default settings"], function()
        clicks = clicks + 1
        local mine = clicks
        if not sure then
            sure = true
            reset.SetLabel(L["Click again to reset"], true)
            return C_Timer.After(4, function()
                if clicks ~= mine then return end
                sure = false
                reset.SetLabel(L["Default settings"])
            end)
        end
        sure = false
        reset.SetLabel(L["Default settings"])
        local angle = opt.angle
        for key, value in pairs(ns.DEFAULTS) do opt[key] = value end
        opt.angle = angle
        Changed()
    end)
    reset:SetPoint("BOTTOMLEFT", SIDE + PAD, 20)
    T.Button(window, 120, L["Close"], function() window:Hide() end, "gold"):SetPoint("BOTTOMRIGHT", -PAD, 20)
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
    T.Corners(window, 14)
    kit.opt = opt

    BuildSide()
    BuildHero()
    BuildFoot()
    for i, page in ipairs(ns.Pages) do
        local frame = CreateFrame("Frame", nil, window)
        frame:SetSize(kit.width, HEIGHT - HERO - FOOT - 28)
        frame:SetPoint("TOPLEFT", SIDE + PAD, -HERO - 22)
        frame:Hide()
        built[i].frame = frame
        page.Build(frame, kit)
    end
    ShowPage(1)

    -- The counts go on changing while the window is open
    local since = 0
    window:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        for _, widget in ipairs(live) do widget.Sync() end
        -- A page turned to, a pad chosen: a text may come to the screen at any time
        T.CheckTexts("window")
    end)
end

--------------------------------------------------------------------------------------
-- Used by BGWinRate.lua
--------------------------------------------------------------------------------------

function ns.SyncOptions()
    UpdateButton()
    ns.UpdateTeams()
    if ns.UpdateCallouts then ns.UpdateCallouts() end
    for _, kind in ipairs(ns.NodePads or {}) do kind.Update() end
    for _, widget in ipairs(widgets) do widget.Sync() end
end

function ns.ToggleOptions()
    if not window then BuildWindow() end
    window:SetShown(not window:IsShown())
    if not window:IsShown() then return end
    ns.SyncOptions()
    -- Once everything has been drawn
    C_Timer.After(0.1, function() T.CheckTexts("open") end)
end

function ns.InitOptions(options)
    opt = options
    UpdateButton()
end
