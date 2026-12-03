-- The pages of the settings window. Each is ns.Pages[i] = { group, name, icon, title, about, Build }.
-- Build(page, kit) fills a frame kit.width wide; kit.Add(widget) has widget.Sync() called on every change.

local _, ns = ...
local L = ns.L

local T = ns.Theme
local C = T.color
local FRIEND_PLATES = "nameplateShowFriendlyPlayers"
local MIN_RATED = 10           -- games a player needs to be counted in the charts
local SHORT = {
    ["Alterac Valley"] = "AV", ["Arathi Basin"] = "AB", ["Warsong Gulch"] = "WSG", ["Darkspear Islands"] = "DI",
}

local Pages = {}
ns.Pages = Pages

local function ColorRGB(hex)
    return tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, tonumber(hex:sub(7, 8), 16) / 255
end

local function Percent(pair)
    return pair[2] / pair[1] * 100
end

local function RateText(pair)
    local rate = math.floor(Percent(pair) + 0.5)
    return ("|c%s%d%%|r"):format(ns.PairColor(pair), rate)
end

local function Tier(rate, opt)
    for i = 1, 4 do
        if rate >= opt["tier" .. i] then return i end
    end
    return 5
end

local function TierName(i, opt)
    if i == 1 then return (L["%d%% and up"]):format(opt.tier1) end
    if i == 5 then return (L["under %d%%"]):format(opt.tier4) end
    return (L["%d to %d%%"]):format(opt["tier" .. i], opt["tier" .. (i - 1)] - 1)
end

-- Calls fn with the rounded win rate of every player with enough games
local function EachRated(fn)
    for _, row in pairs(ns.Players()) do
        if row.total and row.total[1] >= MIN_RATED then fn(math.floor(Percent(row.total) + 0.5)) end
    end
end

--------------------------------------------------------------------------------------
-- Building blocks
--------------------------------------------------------------------------------------

local function Caption(page, x, y, label)
    local text = T.Text(page, 11, C.gold, true)
    text:SetPoint("TOPLEFT", x, y)
    text:SetText(label)
end

-- A captioned card of two columns; cells are made by functions (parent, width, height).
-- Returns the y under it.
local function Grid(page, kit, y, caption, height, cells)
    Caption(page, 0, y, caption)
    y = y - 20
    local rows = math.ceil(#cells / 2)
    local half = kit.width / 2
    local card = T.Card(page, 0, y, kit.width, rows * height)
    for r = 1, rows do
        if r % 2 == 0 then
            local stripe = T.Solid(card, C.alt, "BACKGROUND", -1)
            stripe:SetSize(kit.width, height)
            stripe:SetPoint("TOPLEFT", 0, -(r - 1) * height)
        end
    end
    local divider = T.Solid(card, C.line, "BORDER", 1)
    divider:SetSize(1, rows * height)
    divider:SetPoint("TOP")
    for i, make in ipairs(cells) do
        local cell = make(card, half, height)
        cell:SetPoint("TOPLEFT", (i - 1) % 2 * half, -math.floor((i - 1) / 2) * height)
        kit.Add(cell)
    end
    return y - rows * height - 22
end

local function Option(kit, key, label, about)
    return function(parent, width, height)
        return T.Toggle(parent, width, height, label, about, function() return kit.opt[key] end, function(on)
            kit.opt[key] = on
            kit.Changed()
        end)
    end
end

local function Number(kit, key, label, low, high)
    return function(parent, width, height)
        return T.Slider(parent, width, height, label, low, high, function() return kit.opt[key] end, function(v)
            kit.opt[key] = v
            kit.Changed()
        end)
    end
end

-- Acts on the second click
local function SureButton(parent, width, label, action, after)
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
            return after()
        end
        sure = true
        button.SetLabel(L["Click again to clear"], true)
        C_Timer.After(4, function()
            if clicks == mine then Calm() end
        end)
    end, "red")
    return button
end

--------------------------------------------------------------------------------------
-- Overview
--------------------------------------------------------------------------------------

local function Tile(page, kit, i, label, icon, get)
    local gap = 14
    local width = (kit.width - 3 * gap) / 4
    local card = T.Card(page, (i - 1) * (width + gap), 0, width, 84)
    local strip = T.Solid(card, C.gold, "ARTWORK")
    strip:SetSize(width, 2)
    strip:SetPoint("TOP")
    local image = T.Image(card, icon, 26, "ARTWORK", C.faint)
    image:SetPoint("TOPRIGHT", -12, -14)
    local number = T.Text(card, 30, C.text, true)
    number:SetPoint("TOPLEFT", 16, -14)
    local text = T.Text(card, 12, C.dim)
    text:SetPoint("BOTTOMLEFT", 16, 13)
    text:SetText(label)
    kit.Live({ Sync = function() number:SetText(tostring(get())) end })
end

-- A label, a bar and two texts to the right of it
local function BarRow(card, i, height, labelWidth)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(card:GetWidth(), height)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * height)
    if i % 2 == 0 then T.Solid(row, C.alt, "BACKGROUND", -1):SetAllPoints(row) end
    local label = T.Text(row, 13)
    label:SetPoint("LEFT", 16, 0)
    local length = card:GetWidth() - labelWidth - 116
    local groove = T.Solid(row, C.raised, "BACKGROUND", 1)
    groove:SetSize(length, 6)
    groove:SetPoint("LEFT", labelWidth, 0)
    local bar = T.Solid(row, C.gold, "ARTWORK")
    bar:SetHeight(6)
    bar:SetPoint("LEFT", labelWidth, 0)
    local main = T.Text(row, 14, C.text, true, "RIGHT")
    main:SetPoint("RIGHT", -56, 0)
    local more = T.Text(row, 12, C.dim, false, "RIGHT")
    more:SetPoint("RIGHT", -14, 0)
    row.Set = function(name, share, r, g, b, mainText, moreText)
        label:SetText(name)
        bar:SetWidth(math.max(1, length * math.min(1, share)))
        bar:SetColorTexture(r, g, b, 1)
        main:SetText(mainText)
        more:SetText(moreText)
    end
    return row
end

local function BuildOverview(page, kit)
    Tile(page, kit, 1, L["players known"], "IconPlayers", function() return (ns.Counts()) end)
    Tile(page, kit, 2, L["with games"], "IconOverview", function() return (select(2, ns.Counts())) end)
    Tile(page, kit, 3, L["on screen now"], "IconPlate", function() return (select(3, ns.Counts())) end)
    Tile(page, kit, 4, L["met in battlegrounds"], "IconFlag", ns.MetCount)

    local width = (kit.width - 14) / 2
    Caption(page, 0, -108, L["YOUR BATTLEGROUNDS"])
    local own = T.Card(page, 0, -128, width, 5 * 44)
    local ownRows = {}
    for i = 1, 5 do ownRows[i] = BarRow(own, i, 44, 138) end
    kit.Add({ Sync = function()
        local list = ns.OwnGames()
        for i, row in ipairs(ownRows) do
            local entry = list[i]
            row:SetShown(entry ~= nil)
            if entry then
                local rate = math.floor(Percent(entry.pair) + 0.5)
                local r, g, b = ColorRGB(ns.ColorOf(rate))
                row.Set(entry.name, rate / 100, r, g, b, RateText(entry.pair), tostring(entry.pair[1]))
            end
        end
    end })

    Caption(page, width + 14, -108, (L["PLAYERS WITH %d GAMES OR MORE"]):format(MIN_RATED))
    local tiers = T.Card(page, width + 14, -128, width, 5 * 44)
    local tierRows = {}
    for i = 1, 5 do tierRows[i] = BarRow(tiers, i, 44, 112) end
    kit.Live({ Sync = function()
        local count, all = { 0, 0, 0, 0, 0 }, 0
        EachRated(function(rate)
            local i = Tier(rate, kit.opt)
            count[i] = count[i] + 1
            all = all + 1
        end)
        for i, row in ipairs(tierRows) do
            local r, g, b = ColorRGB(ns.COLORS[i])
            local share = all > 0 and count[i] / all or 0
            row.Set(TierName(i, kit.opt), share, r, g, b, tostring(count[i]), ("%.0f%%"):format(share * 100))
        end
    end })

    local status = T.Card(page, 0, -372, kit.width, 54)
    local dot = T.Circle(status, C.gold, 10, "ARTWORK")
    dot:SetPoint("LEFT", 18, 0)
    local line = T.Text(status, 13)
    line:SetPoint("LEFT", 40, 0)
    kit.Live({ Sync = function()
        local waiting = ns.Waiting()
        local color = C.gold
        if ns.Blocked() then
            color = C.red
            line:SetText(L["The game blocked the queries. /reload to try again."])
        elseif not ns.IsEnabled() then
            color = C.faint
            line:SetText(L["Switched off. Nobody is asked about."])
        elseif waiting > 0 then
            line:SetText((L["Asking the game about nearby players: %d waiting."]):format(waiting))
        else
            color = { 0.35, 0.8, 0.4 }
            line:SetText(L["Up to date with everybody on screen."])
        end
        dot:SetVertexColor(color[1], color[2], color[3], 1)
    end })
end

--------------------------------------------------------------------------------------
-- Players
--------------------------------------------------------------------------------------

local ROWS, ROW = 11, 31
-- A row of the list reads: faction stripe, class icon, name, and at the right edge of
-- the name's column the talents and the role, each in a place of its own. So the eye
-- finds every kind of icon in one vertical line, whatever the length of the name.
local ICON = 16                -- the icons of class, talents and role in a row
local SMALL = 13               -- what says less: the second tree, and a special build
local LEAD = ICON + 7          -- the room the class icon takes before a name
local SIDE = { Horde = { 0.85, 0.25, 0.22 }, Alliance = { 0.30, 0.55, 0.95 } }

local function Capital(key)
    return (key:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
end

local function BuildPlayers(page, kit)
    local maps = { "Alterac Valley", "Arathi Basin", "Warsong Gulch", "Darkspear Islands" }
    local columns = {
        { "name", L["Player"], 16, 208, "LEFT" },
        { "rate", L["Win rate"], 224, 60, "RIGHT" },
        { "played", L["Games"], 288, 56, "RIGHT" },
        { 1, SHORT[maps[1]], 356, 50, "RIGHT" }, { 2, SHORT[maps[2]], 410, 50, "RIGHT" },
        { 3, SHORT[maps[3]], 464, 50, "RIGHT" }, { 4, SHORT[maps[4]], 518, 50, "RIGHT" },
        -- Battlegrounds played on the same team as this player, and against
        { "with", L["With"], 578, 50, "RIGHT" },
        { "vs", L["Against"], 632, 50, "RIGHT" },
    }
    local list, offset, sortBy, down, search = {}, 0, "played", true, ""
    local onlyFaction, onlyRole    -- the filters: "Horde" or "Alliance", and a role
    local rows, heads = {}, {}
    local found, thumb, bar
    local room = 0                 -- how far down its track the thumb is

    local card = T.Card(page, 0, -46, kit.width, 32 + ROWS * ROW)

    local function Value(entry, key)
        if key == "name" then return entry.key end
        if type(key) == "number" then
            local pair = entry.maps[maps[key]]
            return pair and pair[1] > 0 and Percent(pair) or -1
        end
        return entry[key]
    end

    local function Draw()
        offset = math.max(0, math.min(offset, #list - ROWS))
        for i, row in ipairs(rows) do
            local entry = list[i + offset]
            row:SetShown(entry ~= nil)
            if entry then
                for c, column in ipairs(columns) do
                    local key, text = column[1], row.cells[c]
                    if key == "name" then
                        text:SetText(entry.name)
                        local coords = entry.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[entry.class]
                        row.icon:SetShown(coords ~= nil)
                        if coords then
                            -- Without the frame the game draws around its class icons
                            local l, r, t, b = unpack(coords)
                            row.icon:SetTexCoord(l + 0.02, r - 0.02, t + 0.02, b - 0.02)
                        end
                        local role = entry.role and ns.ROLES[entry.role]
                        row.role:SetShown(role ~= nil)
                        local spec = ns.SpecIcon and ns.SpecIcon(entry.class, entry.spec)
                        row.spec:SetShown(spec ~= nil)
                        if spec then row.spec:SetTexture(spec) end
                        local second = ns.SpecIcon and ns.SpecIcon(entry.class, entry.second)
                        row.second:SetShown(second ~= nil)
                        if second then row.second:SetTexture(second) end
                        local tag = entry.tag and ns.TAGS[entry.tag]
                        row.tag:SetShown(tag ~= nil)
                        if tag then row.tag:SetTexture(tag.icon) end
                        -- Class, talents and role keep their places, known or not. The few
                        -- extras, a second tree and a special build, stand smaller to the
                        -- left of the talents, and the name is cut where the icons begin.
                        local left = column[3] + column[4] - ICON * 2 - 8      -- where the talents stand
                        if not spec then left = left + ICON + (role and 0 or ICON + 8) end
                        if second then
                            left = left - SMALL - 3
                            row.second:SetPoint("LEFT", left, 0)
                        end
                        if tag then
                            left = left - SMALL - 3
                            row.tag:SetPoint("LEFT", left, 0)
                        end
                        text:SetWidth(left - column[3] - LEAD - 8)
                        local side = entry.faction and SIDE[entry.faction]
                        row.side:SetShown(side and true or false)
                        if side then row.side:SetColorTexture(side[1], side[2], side[3], 1) end
                        if role then
                            row.role:SetTexture(T.MEDIA .. role.file)
                            row.role:SetVertexColor(1, 1, 1)
                        end
                    elseif key == "rate" then
                        text:SetText(RateText(entry.pair))
                    elseif type(key) == "number" then
                        local pair = entry.maps[maps[key]]
                        text:SetText(pair and pair[1] > 0 and RateText(pair) or "|cff4a4541-|r")
                    else
                        local number = entry[key]
                        text:SetText(number > 0 and tostring(number) or "|cff4a4541-|r")
                    end
                end
            end
        end
        for i, head in ipairs(heads) do
            head.Mark(columns[i][1] == sortBy)
        end
        found:SetText((L["%d players with games"]):format(#list))
        local track = ROWS * ROW
        local size = #list > ROWS and math.max(40, track * ROWS / #list) or track
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        room = #list > ROWS and (track - size) * offset / (#list - ROWS) or 0
        thumb:SetPoint("TOP", bar, "TOP", 0, -room)
        bar:SetShown(#list > ROWS)
    end

    local function Fill()
        wipe(list)
        local own = ns.Call(UnitFactionGroup, "player")
        own = (own == "Horde" or own == "Alliance") and own or nil
        local other = own == "Horde" and "Alliance" or "Horde"
        local wanted = search:lower()
        -- The search finds names, and guilds, classes and talents too
        local function Has(text)
            return text ~= nil and text:lower():find(wanted, 1, true) ~= nil
        end
        for key, row in pairs(ns.Players()) do
            if row.total and row.total[1] > 0 then
                local met = ns.Met(key)
                local entry = {
                    key = key, name = met and met.name or Capital(key), pair = row.total, maps = row.maps,
                    played = row.total[1], rate = Percent(row.total),
                    class = row.class, spec = row.spec, level = row.level, trees = row.trees,
                    tag = ns.TagOf and ns.TagOf(row.class, row.trees),
                    second = ns.SecondOf and ns.SecondOf(row.class, row.trees),
                    role = ns.RoleOf(row.class, row.spec, row.healer), guild = row.guild,
                    -- Of players seen before factions were kept: who was on our team is of our faction
                    faction = row.faction or met and met.side and own and (met.side == "with" and own or other) or nil, with = met and met.with[1] or 0,
                    vs = met and met.vs[1] or 0,
                }
                if (not onlyFaction or entry.faction == onlyFaction) and (not onlyRole or entry.role == onlyRole)
                    and (wanted == "" or Has(key) or Has(entry.guild) or Has(entry.spec) or Has(entry.class)
                        or Has(entry.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.class])) then
                    list[#list + 1] = entry
                end
            end
        end
        table.sort(list, function(a, b)
            local x, y = Value(a, sortBy), Value(b, sortBy)
            if x ~= y then
                if down then return x > y end
                return x < y
            end
            if a.played ~= b.played then return a.played > b.played end
            return a.key < b.key
        end)
        Draw()
    end

    local box = T.Search(page, 240, L["Search players"], function(value)
        if value == search then return end
        search, offset = value, 0
        Fill()
    end)
    box:SetPoint("TOPLEFT", 0, 0)
    found = T.Text(page, 12, C.dim, false, "RIGHT")
    found:SetPoint("TOPRIGHT", 0, -10)

    -- The filters, beside the search: one faction, and one role. A click on the one
    -- that is on takes it off again.
    local chips = {}
    local function Chip(x, color, file, tip, isOn, toggle)
        local chip = CreateFrame("Button", nil, page)
        chip:SetSize(26, 26)
        chip:SetPoint("TOPLEFT", x, -3)
        T.Solid(chip, C.side, "BACKGROUND", 1, 0.75):SetAllPoints(chip)
        local border = T.Border(chip, C.raised)
        local image
        if file then
            image = T.Image(chip, file, 18, "ARTWORK")          -- a role, painted in its own colours
        else
            image = T.Solid(chip, color, "ARTWORK")
            image:SetSize(12, 12)
        end
        image:SetPoint("CENTER")
        local over = false
        function chip.Refresh()
            local on = isOn()
            border.Color(on and C.gold or over and C.dim or C.raised)
            image:SetAlpha((on or over) and 1 or 0.4)
        end
        chip:SetScript("OnEnter", function()
            over = true
            chip.Refresh()
            GameTooltip:SetOwner(chip, "ANCHOR_TOP")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        chip:SetScript("OnLeave", function()
            over = false
            chip.Refresh()
            GameTooltip:Hide()
        end)
        chip:SetScript("OnClick", function()
            toggle()
            offset = 0
            for _, other in ipairs(chips) do other.Refresh() end
            Fill()
        end)
        chips[#chips + 1] = chip
        chip.Refresh()
        return chip
    end
    local x = 252
    for _, faction in ipairs({ "Horde", "Alliance" }) do
        Chip(x, SIDE[faction], nil, faction == "Horde" and (FACTION_HORDE or "Horde") or (FACTION_ALLIANCE or "Alliance"),
            function() return onlyFaction == faction end,
            function() onlyFaction = onlyFaction ~= faction and faction or nil end)
        x = x + 30
    end
    x = x + 10
    for _, role in ipairs({ "tank", "heal", "melee", "ranged", "caster" }) do
        local info = ns.ROLES[role]
        Chip(x, info.color, info.file, info.label,
            function() return onlyRole == role end,
            function() onlyRole = onlyRole ~= role and role or nil end)
        x = x + 30
    end

    local line = T.Solid(card, C.alt, "BACKGROUND", -1)
    line:SetSize(kit.width, 32)
    line:SetPoint("TOP")
    for i, column in ipairs(columns) do
        local head = CreateFrame("Button", nil, card)
        head:SetSize(column[4], 32)
        head:SetPoint("TOPLEFT", column[3], 0)
        local text = T.Text(head, 11, C.dim, true, column[5])
        text:SetPoint(column[5])
        text:SetText(column[2])
        local on
        head.Mark = function(active)
            on = active
            text:SetTextColor(unpack(active and C.gold or C.dim))
        end
        head:SetScript("OnEnter", function() text:SetTextColor(unpack(C.text)) end)
        head:SetScript("OnLeave", function() head.Mark(on) end)
        head:SetScript("OnClick", function()
            if sortBy == column[1] then
                down = not down
            else
                sortBy, down = column[1], column[1] ~= "name"
            end
            offset = 0
            Fill()
        end)
        heads[i] = head
    end

    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(kit.width, ROW)
        row:SetPoint("TOPLEFT", 0, -32 - (i - 1) * ROW)
        if i % 2 == 0 then T.Solid(row, C.alt, "BACKGROUND", -1):SetAllPoints(row) end
        row.cells = {}
        for c, column in ipairs(columns) do
            local text = T.Text(row, 13, c == 1 and C.text or C.dim, c == 2, column[5])
            -- Names may have letters our font lacks
            if c == 1 then text:SetFont(STANDARD_TEXT_FONT, 13, "") end
            -- The class icon stands before the name
            local lead = c == 1 and LEAD or 0
            text:SetPoint(column[5], row, "LEFT",
                column[5] == "LEFT" and column[3] + lead or column[3] + column[4], 0)
            text:SetWidth(column[4] - lead)
            text:SetWordWrap(false)
            row.cells[c] = text
        end
        local name = columns[1]
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ICON, ICON)
        row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        row.icon:SetPoint("LEFT", name[3], 0)
        row.icon:Hide()
        row.role = row:CreateTexture(nil, "ARTWORK")
        row.role:SetSize(ICON, ICON)
        row.role:SetPoint("LEFT", name[3] + name[4] - ICON, 0)
        row.role:Hide()
        for _, key in ipairs({ "spec", "second", "tag" }) do
            local size = key == "spec" and ICON or SMALL
            row[key] = row:CreateTexture(nil, "ARTWORK")
            row[key]:SetSize(size, size)
            row[key]:SetTexCoord(0.08, 0.92, 0.08, 0.92)      -- without the border of the game's icons
            row[key]:Hide()
        end
        row.spec:SetPoint("LEFT", name[3] + name[4] - ICON * 2 - 8, 0)
        row.second:SetAlpha(0.75)
        -- The faction, as a stripe down the left edge
        row.side = T.Solid(row, C.dim, "ARTWORK")
        row.side:SetSize(3, ROW - 10)
        row.side:SetPoint("LEFT", 5, 0)
        row.side:Hide()
        -- What else is known of the player, in a tooltip
        row:EnableMouse(true)
        row:SetScript("OnEnter", function()
            local entry = list[i + offset]
            if not entry then return end
            local color = entry.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[entry.class]
            GameTooltip:SetOwner(row, "ANCHOR_CURSOR_RIGHT")
            GameTooltip:SetText(entry.name, color and color.r or 1, color and color.g or 1, color and color.b or 1)
            local class = entry.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.class] or entry.class)
            local role = entry.role and ns.ROLES[entry.role]
            for _, pair in ipairs({ { CLASS or "Class", class }, { TALENTS or "Talents", entry.spec and (entry.trees and ("%s%s  %s"):format(entry.spec,
                    entry.second and " / " .. entry.second or "", entry.trees) or entry.spec) },
                { ROLE or "Role", role and role.label },
                { LEVEL or "Level", entry.level }, { GUILD or "Guild", entry.guild },
                { FACTION or "Faction", entry.faction == "Horde" and (FACTION_HORDE or "Horde")
                    or entry.faction == "Alliance" and (FACTION_ALLIANCE or "Alliance") or nil } }) do
                if pair[2] then GameTooltip:AddDoubleLine(pair[1], tostring(pair[2]), 0.66, 0.64, 0.6, 1, 1, 1) end
            end
            local tag = entry.tag and ns.TAGS[entry.tag]
            if tag then GameTooltip:AddLine(ns.IconMark(tag.icon, 14) .. tag.label, 1, 0.82, 0) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = row
    end
    -- The scroll bar: drag the thumb, or click the track to jump there
    bar = CreateFrame("Frame", nil, card)
    bar:SetSize(14, ROWS * ROW)
    bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -32)
    bar:SetFrameLevel(card:GetFrameLevel() + 5)
    bar:EnableMouse(true)
    local groove = T.Solid(bar, C.side, "ARTWORK")
    groove:SetWidth(6)
    groove:SetPoint("TOP")
    groove:SetPoint("BOTTOM")
    thumb = T.Solid(bar, C.dim, "OVERLAY")
    thumb:SetWidth(6)
    local function Tint(color) thumb:SetColorTexture(color[1], color[2], color[3], 1) end
    local grab                     -- where on the thumb the mouse holds it, while dragging
    local function Follow()
        local _, y = GetCursorPosition()
        local down = bar:GetTop() - y / bar:GetEffectiveScale() - grab
        local free = ROWS * ROW - thumb:GetHeight()
        if free <= 0 or #list <= ROWS then return end
        local to = math.floor(math.max(0, math.min(1, down / free)) * (#list - ROWS) + 0.5)
        if to ~= offset then
            offset = to
            Draw()
        end
    end
    local function Let()
        grab = nil
        bar:SetScript("OnUpdate", nil)
        Tint(bar:IsMouseOver() and C.text or C.dim)
    end
    bar:SetScript("OnMouseDown", function()
        local _, y = GetCursorPosition()
        local down = bar:GetTop() - y / bar:GetEffectiveScale()
        local size = thumb:GetHeight()
        -- On the thumb: hold it where it was taken. Beside it: its middle jumps to the mouse.
        grab = down >= room and down <= room + size and down - room or size / 2
        Tint(C.gold)
        bar:SetScript("OnUpdate", Follow)
        Follow()
    end)
    bar:SetScript("OnMouseUp", Let)
    bar:SetScript("OnHide", Let)
    bar:SetScript("OnEnter", function() if not grab then Tint(C.text) end end)
    bar:SetScript("OnLeave", function() if not grab then Tint(C.dim) end end)

    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", function(_, delta)
        -- With Shift a page at a time
        offset = offset - delta * (IsShiftKeyDown() and ROWS or 3)
        Draw()
    end)
    kit.Add({ Sync = function()
        if page:IsShown() then Fill() end
    end })
    page.list, page.Fill = list, Fill
    page:SetScript("OnShow", Fill)
end

--------------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------------

-- Two drawn nameplates with the win rate where it will be
local function Preview(page, kit)
    local card = T.Card(page, 0, 0, kit.width, 112)
    local samples = { { L["Friendly player"], C.blue, { 57, 38 } }, { L["Enemy player"], C.red, { 24, 11 } } }
    local half = kit.width / 2
    for i, sample in ipairs(samples) do
        local glow = T.Gradient(card, "BACKGROUND", -1, "HORIZONTAL", sample[2], i == 1 and 0.18 or 0, sample[2], i == 1 and 0 or 0.18)
        glow:SetSize(half, 110)
        glow:SetPoint(i == 1 and "LEFT" or "RIGHT", i == 1 and 1 or -1, 0)
        local x = half * (i - 1) + 86
        local edge = T.Solid(card, C.black, "ARTWORK", 0)
        edge:SetSize(150, 16)
        edge:SetPoint("TOPLEFT", x - 1, -61)
        local bar = T.Solid(card, sample[2], "ARTWORK", 1)
        bar:SetSize(148, 14)
        bar:SetPoint("TOPLEFT", x, -62)
        local name = card:CreateFontString(nil, "OVERLAY")
        name:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
        name:SetPoint("BOTTOM", bar, "TOP", 0, 5)
        name:SetText(sample[1])
        local rate = ns.Tag(card)
        kit.Add({ Sync = function()
            local opt, games = kit.opt, ns.TagGames(rate)
            rate:ClearAllPoints()
            games:ClearAllPoints()
            if opt.style == "slab" then
                games:SetPoint("RIGHT", bar, "LEFT", -8 + opt.x, opt.y)
                rate:SetPoint("RIGHT", games, "LEFT", -3, 0)
            else
                games:SetPoint("LEFT", rate, "RIGHT", 4, 0)
                rate:SetPoint("LEFT", name, "RIGHT", 4 + ns.TAG_PAD[opt.style] + opt.x, opt.y + ns.TAG_LIFT[opt.style])
            end
            local side = i == 1 and opt.friends or i == 2 and opt.enemies
            if ns.IsEnabled() and side then ns.DrawTag(rate, sample[3]) else ns.HideTag(rate) end
        end })
    end
end

local function BuildVisibility(page, kit)
    Preview(page, kit)
    local y = Grid(page, kit, -128, L["WHERE"], 44, {
        Option(kit, "inBG", L["In battlegrounds"], L["Every player of both teams"]),
        Option(kit, "outside", L["Outside battlegrounds"], L["In the world, cities and dungeons"]),
        Option(kit, "plates", L["On nameplates"], L["Beside the player's name"]),
        Option(kit, "tooltip", L["In the tooltip"], L["Of the player you point at"]),
    })
    y = Grid(page, kit, y, L["WHO"], 44, {
        Option(kit, "friends", L["Friendly players"], L["Your own faction"]),
        Option(kit, "enemies", L["Enemy players"], L["Players you can attack"]),
        Number(kit, "minLevel", L["Lowest level"], 1, GetMaxPlayerLevel and GetMaxPlayerLevel() or 60),
    })
    Grid(page, kit, y, L["GAME"], 44, {
        function(parent, width, height)
            return T.Toggle(parent, width, height, L["Friendly nameplates"], L["The game's setting. Needed to show friends"],
                function() return ns.Call(C_CVar.GetCVar, FRIEND_PLATES) == "1" end,
                function(on)
                    if InCombatLockdown() then return ns.Say(L["not in combat"]) end
                    pcall(C_CVar.SetCVar, FRIEND_PLATES, on and "1" or "0")
                    kit.Changed()
                end)
        end,
        Option(kit, "minimap", L["Minimap button"], L["/bgwr options opens this window too"]),
    })
end

local function BuildNameplate(page, kit)
    Preview(page, kit)
    local y = Grid(page, kit, -134, L["PLACE AND SIZE"], 46, {
        Number(kit, "size", L["Size"], 7, 20),
        Number(kit, "x", L["Left or right"], -80, 80),
        Number(kit, "y", L["Down or up"], -40, 40),
        function(parent, width, height)
            local names = {
                slab = L["Joined to the health bar"], tag = L["Flat tag"], plain = L["Text only"], capsule = L["Capsule"],
            }
            return T.Cycle(parent, width, height, L["Style"], ns.STYLES, names, function() return kit.opt.style end,
                function(style)
                    kit.opt.style = style
                    kit.Changed()
                end)
        end,
    })
    Grid(page, kit, y, L["CONTENT"], 52, {
        Option(kit, "games", L["Number of games"], L["The second, grey number"]),
        Option(kit, "thisMap", L["This battleground only"], L["Not all of them, while inside one"]),
        Option(kit, "noGames", L["Players without games"], L["Shown as -"]),
        Option(kit, "waiting", L["Not known yet"], L["Shown as ... or ?"]),
        Option(kit, "lowGrey", L["Few games in grey"], (L["Under %d games a win rate says little"]):format(ns.LOW_GAMES)),
    })
end

-- A histogram of the players, and under it the colours as one band with a handle at every border
local LOW, HIGH, STEP = 20, 90, 2

local function BuildColours(page, kit)
    local opt = kit.opt
    Caption(page, 0, 0, (L["WIN RATES OF THE PLAYERS WITH %d GAMES OR MORE"]):format(MIN_RATED))
    local card = T.Card(page, 0, -20, kit.width, 262)
    local width = kit.width - 56
    local CHART, BASE = 140, 170

    local function X(value)
        return 28 + width * (math.max(LOW, math.min(HIGH, value)) - LOW) / (HIGH - LOW)
    end

    local bars, n = {}, (HIGH - LOW) / STEP
    for i = 1, n do
        local bar = card:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(width / n - 3)
        bar:SetPoint("BOTTOMLEFT", card, "TOPLEFT", X(LOW + (i - 1) * STEP) + 1, -BASE)
        bars[i] = bar
    end
    local parts = {}
    for i = 1, 5 do
        parts[i] = card:CreateTexture(nil, "ARTWORK")
        parts[i]:SetHeight(14)
    end

    local names, counts = {}, {}
    local gap = 10
    local cell = (kit.width - 4 * gap) / 5
    for i = 1, 5 do
        local box = T.Card(page, (5 - i) * (cell + gap), -298, cell, 74)
        local strip = box:CreateTexture(nil, "ARTWORK")
        strip:SetSize(cell, 3)
        strip:SetPoint("TOP")
        strip:SetColorTexture(ColorRGB(ns.COLORS[i]))
        names[i] = T.Text(box, 15, C.text, true)
        names[i]:SetPoint("TOPLEFT", 14, -18)
        counts[i] = T.Text(box, 12, C.dim)
        counts[i]:SetPoint("TOPLEFT", 14, -44)
    end

    for i = 1, 4 do
        local key = "tier" .. i
        local handle = CreateFrame("Button", nil, card)
        handle:SetSize(26, 56)
        local stem = T.Solid(handle, C.text, "OVERLAY")
        stem:SetSize(2, 22)
        stem:SetPoint("TOP", 0, -4)
        local knob = T.Circle(handle, C.text, 14, "OVERLAY")
        knob:SetPoint("TOP")
        local text = T.Text(handle, 14, C.text, true, "CENTER")
        text:SetPoint("BOTTOM", 0, 8)
        handle:SetScript("OnEnter", function() knob:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1) end)
        handle:SetScript("OnLeave", function() knob:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end)
        handle.Drag = function()
            local cursor = GetCursorPosition() / card:GetEffectiveScale()
            local value = LOW + (cursor - card:GetLeft() - 28) / width * (HIGH - LOW)
            value = math.max(LOW, math.min(HIGH, math.floor(value + 0.5)))
            -- A colour starts at least one per cent below the better one
            local above, below = opt["tier" .. (i - 1)], opt["tier" .. (i + 1)]
            if above then value = math.min(value, above - 1) end
            if below then value = math.max(value, below + 1) end
            if value == opt[key] then return end
            opt[key] = value
            kit.Changed()
        end
        handle:SetScript("OnMouseDown", function(self) self:SetScript("OnUpdate", self.Drag) end)
        handle:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
        handle:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        handle.tier = i
        kit.Add(handle).Sync = function()
            handle:ClearAllPoints()
            handle:SetPoint("TOP", card, "TOPLEFT", X(opt[key]), -BASE - 5)
            text:SetText(tostring(opt[key]))
        end
    end

    kit.Add({ Sync = function()
        local histogram, tierCount, all, most = {}, { 0, 0, 0, 0, 0 }, 0, 1
        EachRated(function(rate)
            local i = math.floor((math.max(LOW, math.min(HIGH - 1, rate)) - LOW) / STEP) + 1
            histogram[i] = (histogram[i] or 0) + 1
            most = math.max(most, histogram[i])
            local t = Tier(rate, opt)
            tierCount[t] = tierCount[t] + 1
            all = all + 1
        end)
        for i, bar in ipairs(bars) do
            bar:SetColorTexture(ColorRGB(ns.ColorOf(LOW + (i - 1) * STEP)))
            bar:SetHeight(math.max(1, CHART * (histogram[i] or 0) / most))
            bar:SetAlpha(histogram[i] and 0.85 or 0.2)
        end
        for i = 1, 5 do
            local from = i == 5 and 28 or X(opt["tier" .. i])
            local to = i == 1 and 28 + width or X(opt["tier" .. (i - 1)])
            parts[i]:SetColorTexture(ColorRGB(ns.COLORS[i]))
            parts[i]:SetWidth(math.max(1, to - from))
            parts[i]:ClearAllPoints()
            parts[i]:SetPoint("TOPLEFT", from, -BASE - 12)
            names[i]:SetText(TierName(i, opt))
            local share = all > 0 and tierCount[i] / all * 100 or 0
            counts[i]:SetText((L["%d players, %.0f%%"]):format(tierCount[i], share))
        end
    end })
    local hint = T.Text(page, 12, C.dim)
    hint:SetPoint("TOPLEFT", 0, -390)
    hint:SetText(L["Drag the handles on the band to move where a colour starts."])
end

local function BuildBattleground(page, kit)
    Caption(page, 0, 0, L["TEAM LINE"])
    local stage = T.Card(page, 0, -20, kit.width, 112)
    T.Gradient(stage, "BACKGROUND", -1, "HORIZONTAL", C.red, 0.16, C.blue, 0.16):SetAllPoints(stage)
    local sample = T.TeamLine(nil, stage)
    sample:SetPoint("CENTER")
    kit.Add({ Sync = function() sample.Show2(0, { [0] = { 58, 14, 16 }, [1] = { 52, 15, 15 } }) end })
    local y = Grid(page, kit, -154, L["IN A MATCH"], 60, {
        Option(kit, "teams", L["Compare the two teams"], L["Average win rate, with the players counted"]),
        Option(kit, "metChat", L["Players met before"], L["Listed in chat when a match starts"]),
        Option(kit, "metTooltip", L["Tooltip history"], L["Games with and against a player"]),
    })
    T.Button(page, 210, L["Reset team line position"], ns.ResetTeams):SetPoint("TOPLEFT", 0, y + 4)
    local record = T.Text(page, 13, C.dim)
    record:SetPoint("TOPLEFT", 0, y - 48)
    record:SetWidth(kit.width)
    kit.Live({ Sync = function()
        local right, all = ns.Accuracy()
        if all > 0 then
            record:SetText((L["So far the team with the higher win rate won %d of %d matches."]):format(right, all))
        else
            record:SetText(L["Finished matches are counted here: how often the higher team wins."])
        end
    end })
end

local function BuildHealers(page, kit)
    local y = Grid(page, kit, 0, L["ON NAMEPLATES"], 60, {
        Option(kit, "healerMark", L["Mark enemy healers"], L["A large icon over their nameplate"]),
        Option(kit, "healerMaybe", L["Possible healers too"], L["Smaller and yellow: the class can heal"]),
        Number(kit, "markSize", L["Icon size"], 32, 96),
    })
    y = Grid(page, kit, y, L["WITH THE TEAM"], 60, {
        Option(kit, "shareMarks", L["Share healer marks"], L["With teammates who use this addon"]),
        Option(kit, "teamMark", L["Team markers on healers"], L["A skull for everybody, when you lead or assist"]),
    })
    T.Button(page, 250, L["Show the icon for 20 seconds"], function() ns.TryMark() end):SetPoint("TOPLEFT", 0, y + 4)
    T.Button(page, 190, L["Mark my target"], function() if ns.MarkUnit then ns.MarkUnit() end end):SetPoint("TOPLEFT", 262, y + 4)
    local about = T.Text(page, 13, C.dim)
    about:SetPoint("TOPLEFT", 0, y - 44)
    about:SetWidth(kit.width)
    about:SetJustifyH("LEFT")
    about:SetText(L["A healer is known by talents, by the healing on the scoreboard, by the spells cast, or because you or a teammate said so. /bgwr heal marks the player you target, and takes the mark off again."])
end

local function BuildData(page, kit)
    local actions = {
        { L["Win rates"], L["What the game answered about every player. Asked for again as you meet them."], L["Clear win rates"], ns.Clear },
        { L["Players met"], L["Who you played with and against, and the results. Cannot be recovered."], L["Clear players met"], ns.ClearMet },
    }
    Caption(page, 0, 0, L["STORED"])
    local card = T.Card(page, 0, -20, kit.width, 2 * 68)
    for i, action in ipairs(actions) do
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(kit.width, 68)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 68)
        if i == 2 then T.Solid(row, C.alt, "BACKGROUND", -1):SetAllPoints(row) end
        local title = T.Text(row, 14)
        title:SetPoint("LEFT", 16, 9)
        title:SetText(action[1])
        local about = T.Text(row, 11, C.dim)
        about:SetPoint("LEFT", 16, -10)
        about:SetText(action[2])
        SureButton(row, 170, action[3], action[4], kit.Changed):SetPoint("RIGHT", -16, 0)
    end

    Caption(page, 0, -178, L["COMMANDS"])
    local commands = {
        { "/bgwr", L["Status and diagnosis in chat"] }, { "/bgwr options", L["This window"] },
        { "/bgwr toggle", L["Show or hide the win rates"] }, { "/bgwr plates", L["Friendly nameplates on, or back to how they were"] },
        { "/bgwr heal", L["The player you target is a healer, or is none after all"] },
    }
    local list = T.Card(page, 0, -198, kit.width, #commands * 38)
    for i, command in ipairs(commands) do
        local row = CreateFrame("Frame", nil, list)
        row:SetSize(kit.width, 38)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 38)
        if i % 2 == 0 then T.Solid(row, C.alt, "BACKGROUND", -1):SetAllPoints(row) end
        local name = T.Text(row, 13, C.gold, true)
        name:SetPoint("LEFT", 16, 0)
        name:SetText(command[1])
        local about = T.Text(row, 13, C.dim)
        about:SetPoint("LEFT", 180, 0)
        about:SetText(command[2])
    end
end

for _, p in ipairs({
    { L["INSIGHT"], L["Overview"], "IconOverview", L["Overview"], L["What the addon knows, and how you are doing."], BuildOverview },
    { L["INSIGHT"], L["Players"], "IconPlayers", L["Players"], L["Everybody the game has answered about."], BuildPlayers },
    { L["SETTINGS"], L["Visibility"], "IconEye", L["Visibility"], L["Where win rates are shown, and whose."], BuildVisibility },
    { L["SETTINGS"], L["Nameplate"], "IconPlate", L["Nameplate"], L["What stands beside the name, and where exactly."], BuildNameplate },
    { L["SETTINGS"], L["Colours"], "IconColours", L["Colours"], L["Which win rates are good, set against real players."], BuildColours },
    { L["SETTINGS"], L["Battleground"], "IconFlag", L["Battleground"], L["The two teams, and players met before."], BuildBattleground },
    { L["SETTINGS"], L["Healers"], "IconHeal", L["Healers"], L["Enemy healers marked, for you and for the team."], BuildHealers },
    { L["SETTINGS"], L["Data"], "IconData", L["Data"], L["What is stored on this computer."], BuildData },
}) do
    Pages[#Pages + 1] = { group = p[1], name = p[2], icon = p[3], title = p[4], about = p[5], Build = p[6] }
end
