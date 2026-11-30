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

local function Changed()
    ns.RefreshAll()
    ns.SyncOptions()
end

-- Controls are laid out downwards from here
local column, y

local function Column(x)
    column, y = x, -64
end

local function Heading(label)
    y = y - 8
    local text = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    text:SetPoint("TOPLEFT", column, y)
    text:SetText(label)
    y = y - 16
end

local function Checkbox(label, get, set)
    local check = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", column - 2, y)
    y = y - 24
    local text = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("LEFT", check, "RIGHT", 4, 0)
    text:SetText(label)
    check:SetHitRectInsets(0, -230, 0, 0)
    check:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Changed()
    end)
    check.Sync = function() check:SetChecked(get()) end
    widgets[#widgets + 1] = check
    return check
end

local function OptionCheckbox(label, key)
    return Checkbox(label, function() return opt[key] end, function(on) opt[key] = on end)
end

-- limit(value) returns the value allowed instead
local function Slider(label, key, low, high, limit)
    y = y - 4
    local text = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("TOPLEFT", column + 4, y)
    local slider = CreateFrame("Slider", nil, window, "UISliderTemplate")
    slider:SetSize(140, 17)
    slider:SetPoint("TOPLEFT", column + 130, y + 2)
    y = y - 22
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider.Sync = function()
        text:SetText(("%s: |cffffd100%d|r"):format(label, opt[key]))
        slider:SetValue(opt[key])
    end
    slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value == opt[key] then return end
        opt[key] = limit and limit(value) or value
        Changed()
    end)
    widgets[#widgets + 1] = slider
end

-- A colour starts at least one per cent below the better one
local function TierSlider(label, i)
    Slider(label, "tier" .. i, 1, 99, function(value)
        local above, below = opt["tier" .. (i - 1)], opt["tier" .. (i + 1)]
        if above then value = math.min(value, above - 1) end
        if below then value = math.max(value, below + 1) end
        return value
    end)
end

local function Button(x, label, onClick)
    local b = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    b:SetSize(184, 24)
    b:SetPoint("BOTTOMLEFT", x, 14)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

-- Acts on the second click
local function SureButton(x, label, action)
    local clicks, b = 0, nil
    b = Button(x, label, function()
        clicks = clicks + 1
        local mine = clicks
        if b.sure then
            b.sure = nil
            b:SetText(label)
            action()
            return ns.SyncOptions()
        end
        b.sure = true
        b:SetText("Click again to clear")
        C_Timer.After(4, function()
            if clicks ~= mine then return end
            b.sure = nil
            b:SetText(label)
        end)
    end)
end

local function BuildWindow()
    window = CreateFrame("Frame", "BGWinRateOptionsWindow", UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(610, 500)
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

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("BG WinRate")

    local preview = window:CreateFontString(nil, "ARTWORK")
    preview:SetPoint("TOP", 0, -40)
    preview.Sync = function()
        preview:SetFont(STANDARD_TEXT_FONT, opt.size, "OUTLINE")
        local samples = {}
        for i = 1, 4 do samples[i] = ns.Colored({ 100, opt["tier" .. i] }, "") end
        samples[5] = ns.Colored({ 100, opt.tier4 - 1 }, "")
        preview:SetText(table.concat(samples, "    "))
    end
    widgets[#widgets + 1] = preview

    Column(16)
    Checkbox("Show win rates on nameplates", ns.IsEnabled, ns.SetEnabled)
    OptionCheckbox("Show minimap button", "minimap")
    Heading("Where")
    OptionCheckbox("In battlegrounds", "inBG")
    OptionCheckbox("Outside battlegrounds", "outside")
    Heading("Who")
    OptionCheckbox("Friendly players", "friends")
    OptionCheckbox("Enemy players", "enemies")
    local plates = Checkbox("Game's friendly player nameplates",
        function() return ns.Call(C_CVar.GetCVar, FRIEND_PLATES) == "1" end,
        function(on)
            if InCombatLockdown() then return ns.Say("not in combat") end
            pcall(C_CVar.SetCVar, FRIEND_PLATES, on and "1" or "0")
        end)
    Heading("What")
    OptionCheckbox("Number of games", "games")
    OptionCheckbox("In a battleground: only its own games", "thisMap")
    OptionCheckbox("\"-\" for players without games", "noGames")
    OptionCheckbox("\"...\" waiting and \"?\" no answer", "waiting")

    Column(316)
    Heading("Text")
    Slider("Size", "size", 7, 20)
    Slider("Right", "x", -80, 80)
    Slider("Up", "y", -40, 40)
    Heading("Colours start at (%)")
    TierSlider("|cff20ff20Green|r", 1)
    TierSlider("|cffa0e030Lime|r", 2)
    TierSlider("|cffffe040Yellow|r", 3)
    TierSlider("|cffff9020Orange|r", 4)
    Heading("In a battleground")
    OptionCheckbox("Compare the two teams", "teams")
    OptionCheckbox("Chat: players met before", "metChat")
    OptionCheckbox("Tooltip: games with and against", "metTooltip")

    local status = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetPoint("BOTTOM", 0, 46)
    status.Sync = function()
        local known, games, shown = ns.Counts()
        local line = ("%d players known, %d with games, %d on screen, %d met in battlegrounds"):format(
            known, games, shown, ns.MetCount())
        if ns.Blocked() then line = line .. "   |cffff4040The game blocked the queries|r" end
        status:SetText(line)
    end
    widgets[#widgets + 1] = status

    Button(16, "Default settings", function()
        local angle = opt.angle
        for key, value in pairs(ns.DEFAULTS) do opt[key] = value end
        opt.angle = angle
        Changed()
    end)
    SureButton(212, "Clear win rates", ns.Clear)
    SureButton(408, "Clear players met", ns.ClearMet)

    -- The counts go on changing while the window is open
    local since = 0
    window:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        status.Sync()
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
