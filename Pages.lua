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

local STRIP = 2                -- the coloured line along the head of a tile
local ROWH = 50                -- a row with a switch and a line that explains it
local GAP = 22                 -- between one block of a page and the next

local function Caption(page, x, y, label)
    local text = T.Text(page, 11, C.gold, true)
    text:SetPoint("TOPLEFT", x, y)
    text:SetText(label)
end

-- A captioned card of two columns, or of `columns`; cells are made by functions
-- (parent, width, height), and false stands for a place left empty. Returns the y under it.
-- x, width: where it begins and how wide it is, for one that does not take all of the page.
local function Grid(page, kit, y, caption, height, cells, columns, x, width)
    columns, x, width = columns or 2, x or 0, width or kit.width
    Caption(page, x, y, caption)
    y = y - 20
    local rows = math.ceil(#cells / columns)
    local wide = width / columns
    local card = T.Card(page, x, y, width, rows * height)
    for r = 1, rows do
        if r % 2 == 0 then
            local stripe = T.Stripe(card)
            stripe:ClearAllPoints()
            stripe:SetSize(width - 2, height)
            stripe:SetPoint("TOPLEFT", 1, -(r - 1) * height)
        end
    end
    for c = 1, columns - 1 do
        local divider = T.Solid(card, C.line, "BORDER", 1)
        divider:SetSize(1, rows * height)
        divider:SetPoint("TOP", (c - columns / 2) * wide, 0)
    end
    for i, make in ipairs(cells) do
        if make then
            local cell = make(card, wide, height)
            cell:SetPoint("TOPLEFT", (i - 1) % columns * wide, -math.floor((i - 1) / columns) * height)
            kit.Add(cell)
        end
    end
    return y - rows * height - GAP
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

-- Under a list: which page of it is shown, and a button to either side to turn it.
-- Returns Set(page, pages).
local function Pager(page, y, onTurn)
    local forth = T.Button(page, 30, ">", function() onTurn(1) end, nil, 26)
    forth:SetPoint("TOPRIGHT", 0, y)
    local label = T.Text(page, 12, C.dim, false, "CENTER")
    label:SetWidth(130)
    label:SetPoint("RIGHT", forth, "LEFT", -4, 0)
    local back = T.Button(page, 30, "<", function() onTurn(-1) end, nil, 26)
    back:SetPoint("RIGHT", label, "LEFT", -4, 0)
    return function(at, of)
        of = math.max(1, of)
        label:SetText((L["Page %d of %d"]):format(at, of))
        back:SetAlpha(at > 1 and 1 or 0.35)
        forth:SetAlpha(at < of and 1 or 0.35)
    end
end

-- Where a list of so many entries may start, one page after the other
local function PageStart(offset, count, rows)
    return math.max(0, math.min(math.floor(offset / rows) * rows, math.floor((count - 1) / rows) * rows))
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
    local strip = T.Gradient(card, "ARTWORK", 0, "HORIZONTAL", C.goldLight, 1, C.goldDeep, 1)
    strip:SetSize(width, STRIP)
    strip:SetPoint("TOP")
    local glow = T.Gradient(card, "BACKGROUND", -1, "VERTICAL", C.gold, 0, C.gold, 0.07)      -- its light on the card
    glow:SetSize(width - 2, 40)
    glow:SetPoint("TOP", 0, -2)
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
    if i % 2 == 0 then T.Stripe(row) end
    local label = T.Text(row, 13)
    label:SetPoint("LEFT", 16, 0)
    local length = card:GetWidth() - labelWidth - 116
    T.Groove(row, length, 6):SetPoint("LEFT", labelWidth, 0)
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
    local top = 84 + GAP
    Caption(page, 0, -top, L["YOUR BATTLEGROUNDS"])
    local own = T.Card(page, 0, -top - 20, width, 5 * 44)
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

    Caption(page, width + 14, -top, (L["PLAYERS WITH %d GAMES OR MORE"]):format(MIN_RATED))
    local tiers = T.Card(page, width + 14, -top - 20, width, 5 * 44)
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

    local status = T.Card(page, 0, -top - 20 - 5 * 44 - GAP, kit.width, 54)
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
            color = C.green
            line:SetText(L["Up to date with everybody on screen."])
        end
        dot:SetVertexColor(color[1], color[2], color[3], 1)
    end })
end

--------------------------------------------------------------------------------------
-- Reputation
--------------------------------------------------------------------------------------

-- A row for each battleground: its faction, the standing over a bar that fills to Exalted,
-- what a game gives under it, and at the right the games left. The bar wears the colour of
-- the game's own bar at that standing, deeper at its foot and lighter at its head, as the
-- light falls on a card; gold where the game tells no standing.
local function BuildReputation(page, kit)
    local COUNT, HIGH = 4, 72
    local LEFT, LENGTH = 214, 320
    local DEEP, LIGHT = 0.8, 0.35       -- of the colour at the foot; of the way to white at the head
    local function Wear(row, r, g, b)
        if row.r == r and row.g == g and row.b == b then return end
        row.r, row.g, row.b = r, g, b
        row.bar:SetGradient("VERTICAL", CreateColor(r * DEEP, g * DEEP, b * DEEP, 1),
            CreateColor(r + (1 - r) * LIGHT, g + (1 - g) * LIGHT, b + (1 - b) * LIGHT, 1))
    end
    Caption(page, 0, 0, L["REPUTATION IN THE BATTLEGROUNDS"])
    local card = T.Card(page, 0, -20, kit.width, COUNT * HIGH)
    local rows = {}
    for i = 1, COUNT do
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(kit.width, HIGH)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * HIGH)
        if i % 2 == 0 then T.Stripe(row) end
        row.place = T.Text(row, 14, C.text, true)
        row.place:SetPoint("TOPLEFT", 16, -17)
        row.name = T.Text(row, 12, C.dim)
        row.name:SetPoint("TOPLEFT", 16, -40)
        row.standing = T.Text(row, 13)
        row.standing:SetPoint("TOPLEFT", LEFT, -14)
        T.Groove(row, LENGTH, 6):SetPoint("TOPLEFT", LEFT, -36)
        row.bar = T.Solid(row, C.white, "ARTWORK")
        row.bar:SetHeight(6)
        row.bar:SetPoint("TOPLEFT", LEFT, -36)
        row.gives = T.Text(row, 11, C.dim)
        row.gives:SetPoint("TOPLEFT", LEFT, -49)
        row.left = T.Text(row, 24, C.gold, true, "RIGHT")
        row.left:SetPoint("TOPRIGHT", -18, -12)
        row.under = T.Text(row, 11, C.dim, false, "RIGHT")
        row.under:SetPoint("TOPRIGHT", -18, -45)
        rows[i] = row
    end
    kit.Live({ Sync = function()
        local list = ns.Reputations()
        for i, row in ipairs(rows) do
            local info = list[i]
            row:SetShown(info ~= nil)
            if info then
                row.place:SetText(info.place)
                row.name:SetText(info.name or "")
                local share, standing, gives, left, under = 0, "", "", "", ""
                if not info.value then
                    standing = (L["%s: the game does not tell the reputation."]):format(info.place)
                elseif info.exalted then
                    share, standing = 1, ns.RepStanding(info)
                else
                    share = math.max(0, info.value) / (info.value + info.need)
                    standing = ns.RepStanding(info) .. " " .. ns.RepMissing(info)
                    if info.games then
                        gives = (ns.RepGives(info) or "") .. " " .. (L["%d games measured"]):format(info.games)
                    end
                    left = info.left and tostring(info.left) or "?"
                    under = info.left and L["games to Exalted"] or L["not measured yet"]
                end
                row.standing:SetText(standing)
                row.gives:SetText(gives)
                row.left:SetText(left)
                row.under:SetText(under)
                row.bar:SetWidth(math.max(1, LENGTH * math.min(1, share)))
                local r, g, b = ns.RepColor(info)
                if not r then r, g, b = C.gold[1], C.gold[2], C.gold[3] end
                Wear(row, r, g, b)
            end
        end
    end })

    local y = -20 - COUNT * HIGH - 10
    local legend = T.Text(page, 12, C.dim)
    legend:SetPoint("TOPLEFT", 0, y)
    legend:SetWidth(kit.width)
    legend:SetJustifyH("LEFT")
    legend:SetText(L["What a game gives is listed nowhere, so it is measured: your reputation when you enter a battleground and when you leave it, of every game played to its end. A lost game gives some too, so the games are counted as you win and lose them. Reputation from quests and Marks of Honor is not counted: with it, fewer games are needed."])

    local switch = T.Card(page, 0, y - 58, kit.width, 54)
    local toggle = Option(kit, "repLine", L["Tell after each game"], L["A line in the chat: what the game gave, and how many games are left"])(switch, kit.width, 54)
    toggle:SetPoint("TOPLEFT", 0, 0)
    kit.Add(toggle)
end

--------------------------------------------------------------------------------------
-- Players
--------------------------------------------------------------------------------------

local ROWS, ROW = 11, 31
-- A row of the list reads: faction stripe, class icon, name, the talents at the right
-- edge of the name's column, and the role in a column of its own. So the eye finds
-- every kind of icon in one vertical line, whatever the length of the name.
local ICON = 16                -- the icons of class, talents and role in a row
local SMALL = 13               -- what says less: the second tree, and a special build
local ROLE_ORDER = { tank = 5, heal = 4, melee = 3, ranged = 2, caster = 1 }  -- sorted by, unknown last
local LEAD = ICON + 7          -- the room the class icon takes before a name
local SIDE = { Horde = C.red, Alliance = C.blue }

local function Capital(key)
    return (key:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
end

local function BuildPlayers(page, kit)
    local maps = { "Alterac Valley", "Arathi Basin", "Warsong Gulch", "Darkspear Islands" }
    local columns = {
        { "name", L["Player"], 16, 176, "LEFT" },
        -- The role has a column of its own: it is what the list is filtered and sorted by
        { "role", ROLE or "Role", 196, 28, "CENTER" },
        -- The PvP rank when last met in a battleground: the scoreboard told it
        { "rank", L["Rank"], 228, 42, "RIGHT" },
        { "rate", L["Win rate"], 274, 52, "RIGHT" },
        { "played", L["Games"], 330, 44, "RIGHT" },
        { 1, SHORT[maps[1]], 382, 42, "RIGHT" }, { 2, SHORT[maps[2]], 430, 42, "RIGHT" },
        { 3, SHORT[maps[3]], 478, 42, "RIGHT" }, { 4, SHORT[maps[4]], 526, 42, "RIGHT" },
        -- Battlegrounds played on the same team as this player, and against
        { "with", L["With"], 576, 50, "RIGHT" },
        { "vs", L["Against"], 632, 50, "RIGHT" },
    }
    local list, offset, sortBy, down, search = {}, 0, "played", true, ""
    local onlyFaction, onlyRole    -- the filters: "Horde" or "Alliance", and a role
    local rows, heads = {}, {}
    local found, pager

    local card = T.Card(page, 0, -46, kit.width, 32 + ROWS * ROW)

    local function Value(entry, key)
        if key == "name" then return entry.key end
        if type(key) == "number" then
            local pair = entry.maps[maps[key]]
            return pair and pair[1] > 0 and Percent(pair) or -1
        end
        if key == "role" then return ROLE_ORDER[entry.role or ""] or 0 end
        if key == "rank" then return entry.rank or -1 end
        return entry[key]
    end

    local function Draw()
        offset = PageStart(offset, #list, ROWS)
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
                        -- Class and talents keep their places, known or not. The few
                        -- extras, a second tree and a special build, stand smaller to the
                        -- left of the talents, and the name is cut where the icons begin.
                        local left = column[3] + column[4] - ICON      -- where the talents stand
                        if not spec then left = left + ICON end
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
                    elseif key == "role" then
                        text:SetText("")          -- the icon says it
                    elseif key == "rank" then
                        -- None is told apart from never told
                        text:SetText(not entry.rank and "|cff4a4541-|r"
                            or ("|cff%sR%d|r"):format(entry.rank > 0 and "d8b48c" or "6b665f", entry.rank))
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
        pager(offset / ROWS + 1, math.ceil(#list / ROWS))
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
                    vs = met and met.vs[1] or 0, rank = met and met.rank,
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
        chip:SetPoint("TOPLEFT", x, -4)
        -- A small button: raised, and lit in gold while it filters
        T.Gradient(chip, "BACKGROUND", 1, "VERTICAL", C.card, 1, C.lift, 1):SetAllPoints(chip)
        local lit = T.Solid(chip, C.gold, "BACKGROUND", 2, 0.18)
        lit:SetAllPoints(chip)
        local border = T.Border(chip, C.raised)
        T.Sheen(chip, 0.10)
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
            lit:SetShown(on)
            image:SetAlpha((on or over) and 1 or 0.55)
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

    -- The head of the list: darker than the rows, with a line under it
    local head = T.Solid(card, C.black, "BACKGROUND", -1, 0.28)
    head:SetSize(kit.width - 2, 31)
    head:SetPoint("TOP", 0, -1)
    local line = T.Solid(card, C.line, "BORDER", 1)
    line:SetSize(kit.width - 2, 1)
    line:SetPoint("TOP", 0, -32)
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
        if i % 2 == 0 then T.Stripe(row) end
        row.cells = {}
        for c, column in ipairs(columns) do
            local text = T.Text(row, 13, c == 1 and C.text or C.dim, column[1] == "rate", column[5])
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
        row.role:SetPoint("LEFT", columns[2][3] + (columns[2][4] - ICON) / 2, 0)
        row.role:Hide()
        for _, key in ipairs({ "spec", "second", "tag" }) do
            local size = key == "spec" and ICON or SMALL
            row[key] = row:CreateTexture(nil, "ARTWORK")
            row[key]:SetSize(size, size)
            row[key]:SetTexCoord(0.08, 0.92, 0.08, 0.92)      -- without the border of the game's icons
            row[key]:Hide()
        end
        row.spec:SetPoint("LEFT", name[3] + name[4] - ICON, 0)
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
    local function Turn(by)
        offset = offset + by * ROWS
        Draw()
    end
    pager = Pager(page, -46 - 32 - ROWS * ROW - 10, Turn)
    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", function(_, delta) Turn(-delta) end)
    kit.Add({ Sync = function()
        if page:IsShown() then Fill() end
    end })
    page.list, page.Fill = list, Fill
    page:SetScript("OnShow", Fill)
end

--------------------------------------------------------------------------------------
-- Matches
--------------------------------------------------------------------------------------

local LOG_ROWS = 8
local LOG_TOP = 84 + 16 + 26 + 10          -- under the tiles and the filters

-- "-" where nothing can be said
local function Share(right, all)
    return all > 0 and ("%.0f%%"):format(right / all * 100) or "-"
end

-- A filter with a word on it: lit while it is on
local function TextChip(page, x, y, label, isOn, toggle)
    local chip = CreateFrame("Button", nil, page)
    chip:SetPoint("TOPLEFT", x, y)
    T.Gradient(chip, "BACKGROUND", 1, "VERTICAL", C.card, 1, C.lift, 1):SetAllPoints(chip)
    local lit = T.Solid(chip, C.gold, "BACKGROUND", 2, 0.18)
    lit:SetAllPoints(chip)
    local border = T.Border(chip, C.raised)
    T.Sheen(chip, 0.10)
    local text = T.Text(chip, 12, C.dim, true, "CENTER")
    text:SetPoint("CENTER")
    text:SetText(label)
    local width = ns.Call(text.GetStringWidth, text)
    chip:SetSize(math.max(44, math.floor((type(width) == "number" and width or 60) + 24)), 26)
    local over = false
    function chip.Refresh()
        local on = isOn()
        border.Color(on and C.gold or over and C.dim or C.raised)
        lit:SetShown(on)
        text:SetTextColor(unpack((on or over) and C.text or C.dim))
    end
    chip:SetScript("OnEnter", function()
        over = true
        chip.Refresh()
    end)
    chip:SetScript("OnLeave", function()
        over = false
        chip.Refresh()
    end)
    chip:SetScript("OnClick", toggle)
    chip.Refresh()
    return chip
end

local function BuildMatches(page, kit)
    -- The filters: one battleground, and won or lost. A click on the one that is on
    -- takes it off again. The numbers above the list are of the matches listed.
    local onlyMap, onlyWon
    local function Listed()
        local log = ns.Log()
        if onlyMap == nil and onlyWon == nil then return log end
        local list = {}
        for _, match in ipairs(log) do
            if (onlyMap == nil or match.map == onlyMap) and (onlyWon == nil or match.won == onlyWon) then
                list[#list + 1] = match
            end
        end
        return list
    end
    local function Won()
        local won, all = 0, 0
        for _, match in ipairs(Listed()) do
            all = all + 1
            if match.won then won = won + 1 end
        end
        return Share(won, all)
    end
    -- How often the team with more healers won
    local function Healers()
        local right, all = 0, 0
        for _, match in ipairs(Listed()) do
            local heal = match.heal
            if heal and heal[1] ~= heal[2] then
                all = all + 1
                if (heal[1] > heal[2]) == match.won then right = right + 1 end
            end
        end
        return Share(right, all)
    end
    Tile(page, kit, 1, L["matches played"], "IconHistory", function() return #Listed() end)
    Tile(page, kit, 2, L["won"], "IconFlag", Won)
    Tile(page, kit, 3, L["higher win rate won"], "IconOverview", function() return Share(ns.Accuracy(Listed())) end)
    Tile(page, kit, 4, L["more healers won"], "IconHeal", Healers)

    local columns = {
        { L["When"], 20, 96, "LEFT" }, { L["Battleground"], 124, 170, "LEFT" }, { L["Result"], 300, 70, "LEFT" },
        { L["Own team"], 370, 76, "RIGHT" }, { L["Enemy team"], 452, 90, "RIGHT" },
        { L["Healers"], 548, 62, "RIGHT" }, { L["Length"], 616, 52, "RIGHT" },
    }
    local card = T.Card(page, 0, -LOG_TOP, kit.width, 32 + LOG_ROWS * 31)
    local head = T.Solid(card, C.black, "BACKGROUND", -1, 0.28)
    head:SetSize(kit.width - 2, 31)
    head:SetPoint("TOP", 0, -1)
    local rule = T.Solid(card, C.line, "BORDER", 1)
    rule:SetSize(kit.width - 2, 1)
    rule:SetPoint("TOP", 0, -32)
    for _, column in ipairs(columns) do
        local text = T.Text(card, 11, C.dim, true, column[4])
        text:SetPoint(column[4], card, "TOPLEFT", column[4] == "LEFT" and column[2] or column[2] + column[3], -16)
        text:SetText(column[1])
    end
    local none = T.Text(card, 13, C.dim, false, "CENTER")
    none:SetPoint("CENTER", 0, -16)

    local rows, offset = {}, 0
    for i = 1, LOG_ROWS do
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(kit.width, 31)
        row:SetPoint("TOPLEFT", 0, -32 - (i - 1) * 31)
        if i % 2 == 0 then T.Stripe(row) end
        row.side = T.Solid(row, C.dim, "ARTWORK")
        row.side:SetSize(3, 21)
        row.side:SetPoint("LEFT", 5, 0)
        row.cells = {}
        for c, column in ipairs(columns) do
            local text = T.Text(row, 13, c == 2 and C.text or C.dim, c == 3, column[4])
            -- The game's name of a battleground may have letters our font lacks
            if c == 2 then text:SetFont(STANDARD_TEXT_FONT, 13, "") end
            text:SetPoint(column[4], row, "LEFT", column[4] == "LEFT" and column[2] or column[2] + column[3], 0)
            text:SetWidth(column[3])
            text:SetWordWrap(false)
            row.cells[c] = text
        end
        rows[i] = row
    end
    local pager
    local function Rate(rate)
        if not rate then return "|cff4a4541-|r" end
        rate = math.floor(rate + 0.5)
        return ("|c%s%d%%|r"):format(ns.ColorOf(rate), rate)
    end
    local function Draw()
        local log = Listed()
        offset = PageStart(offset, #log, LOG_ROWS)
        none:SetShown(#log == 0)
        none:SetText(#ns.Log() == 0 and L["No finished matches yet. They are listed here as you play."] or L["No match fits the filters."])
        pager(offset / LOG_ROWS + 1, math.ceil(#log / LOG_ROWS))
        for i, row in ipairs(rows) do
            local match = log[#log - offset - i + 1]          -- the last played first
            row:SetShown(match ~= nil)
            if match then
                local color = match.won and C.green or C.red
                row.side:SetColorTexture(color[1], color[2], color[3], 1)
                local cells = row.cells
                cells[1]:SetText(date("%m-%d %H:%M", match.at))
                cells[2]:SetText(match.name or ns.MapNameOf(match.map) or "-")
                cells[3]:SetText(match.won and L["Won"] or L["Lost"])
                cells[3]:SetTextColor(unpack(color))
                cells[4]:SetText(Rate(match.own))
                -- A dot and a number before the rate: so many enemies were of one guild
                local group = match.premade and ("|T%sCircle:8:8:0:0:64:64:0:64:0:64:255:209:0|t|cffffd100%d|r  "):format(T.MEDIA, match.premade) or ""
                cells[5]:SetText(group .. Rate(match.other))
                local heal = match.heal
                cells[6]:SetText(heal and ("|cff%s%d|r |cff6a635d:|r |cff%s%d|r"):format(heal[1] >= heal[2] and "f2eee8" or "9a928a", heal[1],
                    heal[2] >= heal[1] and "f2eee8" or "9a928a", heal[2]) or "|cff4a4541-|r")
                cells[7]:SetText(match.len and ("%d:%02d"):format(math.floor(match.len / 60), match.len % 60) or "|cff4a4541-|r")
            end
        end
    end
    local function Turn(by)
        offset = offset + by * LOG_ROWS
        Draw()
    end
    pager = Pager(page, -LOG_TOP - 32 - LOG_ROWS * 31 - 10, Turn)
    local chips, x = {}, 0
    local function Chip(label, isOn, toggle)
        local chip = TextChip(page, x, -84 - 16, label, isOn, function()
            toggle()
            offset = 0
            for _, other in ipairs(chips) do other.Refresh() end
            ns.SyncOptions()
        end)
        chips[#chips + 1] = chip
        x = x + chip:GetWidth() + 6
    end
    for _, map in ipairs({ "Alterac Valley", "Arathi Basin", "Warsong Gulch", "Darkspear Islands" }) do
        local id = ns.MapID(map)
        if id then
            Chip(ns.MapName(map), function() return onlyMap == id end, function() onlyMap = onlyMap ~= id and id or nil end)
        end
    end
    x = x + 10
    for _, won in ipairs({ true, false }) do
        Chip(won and L["Won"] or L["Lost"], function() return onlyWon == won end, function()
            if onlyWon == won then onlyWon = nil else onlyWon = won end
        end)
    end
    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", function(_, delta) Turn(-delta) end)
    kit.Add({ Sync = function()
        if page:IsShown() then Draw() end
    end })
    page:SetScript("OnShow", Draw)
end

--------------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------------

-- Two drawn nameplates with the win rate where it will be
local function Preview(page, kit, height)
    local card = T.Card(page, 0, 0, kit.width, height)
    local top = math.floor(height / 2) + 6       -- of the health bars
    local samples = { { L["Friendly player"], C.blue, { 57, 38 } }, { L["Enemy player"], C.red, { 24, 11 } } }
    local half = kit.width / 2
    for i, sample in ipairs(samples) do
        local glow = T.Gradient(card, "BACKGROUND", -1, "HORIZONTAL", sample[2], i == 1 and 0.18 or 0, sample[2], i == 1 and 0 or 0.18)
        glow:SetSize(half, height - 2)
        glow:SetPoint(i == 1 and "LEFT" or "RIGHT", i == 1 and 1 or -1, 0)
        -- Room for the largest win rate at either end: to the left of the bar, and past the level
        local x, wide = half * (i - 1) + 100, 124
        local edge = T.Solid(card, C.black, "ARTWORK", 0)
        edge:SetSize(wide + 2, 16)
        edge:SetPoint("TOPLEFT", x - 1, -top + 1)
        local bar = T.Solid(card, sample[2], "ARTWORK", 1)
        bar:SetSize(wide, 14)
        bar:SetPoint("TOPLEFT", x, -top)
        -- The level, where the game has it
        local level = T.Solid(card, C.black, "ARTWORK", 0)
        level:SetSize(28, 18)
        level:SetPoint("LEFT", bar, "RIGHT", 5, 0)
        local ground = T.Solid(card, C.card, "ARTWORK", 1)
        ground:SetSize(26, 16)
        ground:SetPoint("CENTER", level, "CENTER", 0, 0)
        local number = card:CreateFontString(nil, "OVERLAY")
        number:SetFont(STANDARD_TEXT_FONT, 10, "")
        number:SetPoint("CENTER", level, "CENTER", 0, 0)
        number:SetText("60")
        local name = card:CreateFontString(nil, "OVERLAY")
        name:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
        name:SetPoint("BOTTOM", bar, "TOP", 0, 5)
        name:SetText(sample[1])
        local rate = ns.Tag(card)
        kit.Add({ Sync = function()
            local opt = kit.opt
            ns.PlaceTag(rate, bar, name, level)
            local side = i == 1 and opt.friends or i == 2 and opt.enemies
            if ns.IsEnabled() and side then ns.DrawTag(rate, sample[3]) else ns.HideTag(rate) end
        end })
    end
end

local function BuildVisibility(page, kit)
    Preview(page, kit, 88)
    local y = Grid(page, kit, -88 - 16, L["WHERE"], ROWH, {
        Option(kit, "inBG", L["In battlegrounds"], L["Every player of both teams"]),
        Option(kit, "outside", L["Outside battlegrounds"], L["In the world, cities and dungeons"]),
        Option(kit, "plates", L["On nameplates"], L["Beside the player's name"]),
        Option(kit, "tooltip", L["In the tooltip"], L["Of the player you point at"]),
    })
    y = Grid(page, kit, y, L["WHO"], ROWH, {
        Option(kit, "friends", L["Friendly players"], L["Your own faction"]),
        Option(kit, "enemies", L["Enemy players"], L["Players you can attack"]),
        Number(kit, "minLevel", L["Lowest level"], 1, GetMaxPlayerLevel and GetMaxPlayerLevel() or 60),
    })
    Grid(page, kit, y, L["GAME"], ROWH, {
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

-- A cell with a list to choose one value of an option from
local function List(kit, key, label, values, names)
    return function(parent, width, height)
        return T.Choice(parent, width, height, label, values, names, function() return kit.opt[key] end,
            function(value)
                kit.opt[key] = value
                kit.Changed()
            end)
    end
end

local function BuildNameplate(page, kit)
    Preview(page, kit, 112)
    -- Two cards side by side: how it looks, and where it stands
    local top, half = -112 - 16, (kit.width - 14) / 2
    Grid(page, kit, top, L["LOOK"], ROWH, {
        List(kit, "style", L["Style"], ns.STYLES, {
            slab = L["Slanted tag"], tag = L["Flat tag"], plain = L["Text only"], capsule = L["Capsule"],
            -- After the addons whose nameplates they look like: names, the same in every language
            elvui = "ElvUI", ellesmere = "EllesmereUI", plater = "Plater", platynator = "Platynator",
        }),
        Number(kit, "size", L["Size"], 7, 20),
        Option(kit, "lowGrey", L["Few games in grey"], (L["Under %d games a win rate says little"]):format(ns.LOW_GAMES)),
    }, 1, 0, half)
    local y = Grid(page, kit, top, L["POSITION"], ROWH, {
        List(kit, "place", L["Place"], ns.PLACES, {
            barLeft = L["Left of the health bar"], barRight = L["Right of the health bar"],
            nameLeft = L["Left of the name"], nameRight = L["Right of the name"],
        }),
        Number(kit, "x", L["Left or right"], -80, 80),
        Number(kit, "y", L["Down or up"], -40, 40),
    }, 1, half + 14, half)
    Grid(page, kit, y, L["CONTENT"], ROWH, {
        Option(kit, "games", L["Number of games"], L["The second, grey number"]),
        Option(kit, "thisMap", L["This battleground only"], L["Not all of them, while inside one"]),
        Option(kit, "noGames", L["Players without games"], L["Shown as -"]),
        Option(kit, "waiting", L["Not known yet"], L["Shown as ... or ?"]),
    })
end

-- A histogram of the players, and under it the colours as one band with a handle at every border
local LOW, HIGH, STEP = 20, 90, 2

local function BuildColours(page, kit)
    local opt = kit.opt
    Caption(page, 0, 0, (L["WIN RATES OF THE PLAYERS WITH %d GAMES OR MORE"]):format(MIN_RATED))
    local card = T.Card(page, 0, -20, kit.width, 244)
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
        parts[i]:SetHeight(10)
    end

    local names, counts = {}, {}
    local gap = 10
    local cell = (kit.width - 4 * gap) / 5
    for i = 1, 5 do
        local box = T.Card(page, (5 - i) * (cell + gap), -280, cell, 74)
        local strip = box:CreateTexture(nil, "ARTWORK")
        strip:SetSize(cell, STRIP)
        strip:SetPoint("TOP")
        strip:SetColorTexture(ColorRGB(ns.COLORS[i]))
        names[i] = T.Text(box, 15, C.text, true)
        names[i]:SetPoint("TOPLEFT", 14, -18)
        counts[i] = T.Text(box, 12, C.dim)
        counts[i]:SetPoint("TOPLEFT", 14, -44)
    end

    -- Where the band begins and ends
    for _, edge in ipairs({ { LOW, "LEFT" }, { HIGH, "RIGHT" } }) do
        local text = T.Text(card, 11, C.faint, false, edge[2])
        text:SetPoint("TOP" .. edge[2], card, "TOPLEFT", X(edge[1]), -BASE - 36)
        text:SetText(edge[1] .. "%")
    end

    for i = 1, 4 do
        local key = "tier" .. i
        local handle = CreateFrame("Button", nil, card)
        handle:SetSize(26, 50)
        -- The knob sits on the middle of the band, like the one of a slider
        local knob = T.Image(handle, "Knob", 24, "OVERLAY", C.text)
        knob:SetPoint("TOP", 0, -1)
        local text = T.Text(handle, 14, C.text, true, "CENTER")
        text:SetPoint("BOTTOM", 0, 4)
        handle:SetScript("OnEnter", function() knob:SetVertexColor(C.goldLight[1], C.goldLight[2], C.goldLight[3], 1) end)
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
            handle:SetPoint("TOP", card, "TOPLEFT", X(opt[key]), -BASE - 6)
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
            parts[i]:SetPoint("TOPLEFT", from, -BASE - 14)
            names[i]:SetText(TierName(i, opt))
            local share = all > 0 and tierCount[i] / all * 100 or 0
            counts[i]:SetText((L["%d players, %.0f%%"]):format(tierCount[i], share))
        end
    end })
    local hint = T.Text(page, 12, C.dim)
    hint:SetPoint("TOPLEFT", 0, -372)
    hint:SetText(L["Drag the handles on the band to move where a colour starts."])
end

local function BuildBattleground(page, kit)
    local STAGE, LEGEND = 112, 30
    Caption(page, 0, 0, L["TEAM LINE"])
    local stage = T.Card(page, 0, -20, kit.width, STAGE)
    T.Gradient(stage, "BACKGROUND", -1, "HORIZONTAL", C.red, 0.16, C.blue, 0.16):SetAllPoints(stage)
    local sample = T.TeamLine(nil, stage)
    -- With its two buttons, the pair in the middle
    sample:SetPoint("CENTER", -19, 0)
    local healButton, flagButton = ns.MarkButtons(sample)
    kit.Add({ Sync = function()
        local ranks = kit.opt.ranks or nil
        sample.Show2(0, {
            [0] = { 58, 14, 16, rank = ranks and 6.4, roles = { heal = 3, tank = 1, melee = 5, ranged = 2, caster = 4, unknown = 1 } },
            [1] = { 52, 15, 15, rank = ranks and 4.9, roles = { heal = 1, maybe = 2, tank = 2, melee = 5, ranged = 2, caster = 3, unknown = 0 }, premade = 5 },
        })
        healButton:SetShown(kit.opt.markButtons)
        flagButton:SetShown(kit.opt.markButtons)
    end })
    local legend = T.Text(page, 12, C.dim)
    legend:SetPoint("TOPLEFT", 0, -20 - STAGE - 8)
    legend:SetWidth(kit.width)
    legend:SetJustifyH("LEFT")
    legend:SetText(L["1+2 healers: one for sure and two who may be, as their nameplates are marked. ?: role not known. The dot: a group of one guild."])
    local y = Grid(page, kit, -20 - STAGE - 8 - LEGEND - GAP, L["IN A MATCH"], ROWH, {
        Option(kit, "teams", L["Compare the two teams"], L["Average win rate, with the players counted"]),
        Option(kit, "metChat", L["Players met before"], L["Listed in chat when a match starts"]),
        Option(kit, "metTooltip", L["Tooltip history"], L["Games with and against a player"]),
        Option(kit, "markButtons", L["Mark buttons"], L["Beside the team line: healer, and flag carrier in Warsong Gulch"]),
        Option(kit, "ranks", L["PvP ranks"], L["The average of each team, and each player's in its list"]),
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
    local y = Grid(page, kit, 0, L["ON NAMEPLATES"], ROWH, {
        Option(kit, "healerMark", L["Mark enemy healers"], L["A large icon over their nameplate"]),
        Option(kit, "healerMaybe", L["Possible healers too"], L["Smaller and fainter: the class can heal"]),
        Option(kit, "meterReset", L["Find healers during the match"], L["Empties the game's damage meter when a battleground begins"]),
        Number(kit, "markSize", L["Icon size"], 32, 96),
    })
    y = Grid(page, kit, y, L["WITH THE TEAM"], ROWH, {
        Option(kit, "shareMarks", L["Share healer marks"], L["With teammates who use this addon"]),
        Option(kit, "teamMark", L["Team markers on healers"], L["A skull for everybody, when you lead or assist"]),
    })
    T.Button(page, 250, L["Show the icon for 20 seconds"], function() ns.TryMark() end):SetPoint("TOPLEFT", 0, y + 4)
    T.Button(page, 190, L["Mark my target"], function() if ns.MarkUnit then ns.MarkUnit() end end):SetPoint("TOPLEFT", 262, y + 4)
    local about = T.Text(page, 13, C.dim)
    about:SetPoint("TOPLEFT", 0, y - 44)
    about:SetWidth(kit.width)
    about:SetJustifyH("LEFT")
    about:SetSpacing(3)
    about:SetText((L["How a healer is found. The first of these that tells, wins:\n1. You marked them, or a teammate did: the button beside the team line, or /bgwr heal.\n2. In this match they healed more than they hit: at least %d healing, and told once healing and damage reach %d together. Looked at every %d seconds, out of a fight.\n3. Their talents. These are read of your own faction only: the game lets nobody inspect the other.\n4. In a match before they healed more than they hit.\n5. None of these, and the class can heal: the smaller, fainter icon."]):format(ns.HEAL_RULES[1], ns.HEAL_RULES[2], ns.HEAL_RULES[3]))
end

local function BuildCallouts(page, kit)
    local STAGE, LEGEND, KEYH = 124, 30, 28
    -- A battleground each: its pad, how that is used, and its keys. One is shown at a time.
    local kinds = { {
        map = "Warsong Gulch", caption = L["IN WARSONG GULCH"], Pad = ns.CalloutPad, height = ns.CALLOUT_HEIGHT,
        legend = L["Both bases, as on the map. Click a place: their flag carrier is there. Right-click: ours goes there. The keys speak of the marked base: click the other's name, or press the switch key, for the other. Click a box and press a key to set it, right-click to clear."],
        -- Under a pad with both bases on it there is room for three rows of keys: four across,
        -- in boxes that leave the longest name its room
        Name = ns.CalloutName, option = "calloutKey", SetKey = ns.SetCalloutKey, columns = 4, box = 68,
        Try = ns.TryCallouts, Test = ns.TestCallouts, Testing = ns.TestingCallouts,
        -- One of its sentences, to hear a language by
        Sentence = function() return ns.CalloutText(1, false, nil, "theirs") end,
        -- The switch between the bases, the places, the phrases
        order = { ns.CALLOUT_SWITCH },
    } }
    for slot = 1, ns.CALLOUT_SLOTS do
        if slot ~= ns.CALLOUT_SWITCH then table.insert(kinds[1].order, slot) end
    end
    -- The battlegrounds of nodes. Nodes.lua is a file new in its version: not found until
    -- the game starts again
    for _, pad in ipairs(ns.NodePads or {}) do
        local kind = {
            map = pad.map, caption = pad.caption, Pad = pad.Pad, legend = pad.legend,
            Name = pad.Name, option = pad.option, SetKey = pad.SetKey, columns = math.ceil(pad.slots / 5), height = pad.height,
            Try = pad.Try, Test = pad.Test, Testing = pad.Testing,
            Sentence = function() return pad.Text(1, 3) end,
            -- A column of five each: the nodes, those that tell how many come, and the
            -- rest that speak of a node. Where a flag is carried, a column more for the
            -- three of the flag: under them it is empty
            order = {},
        }
        -- Four columns leave a box less room than three
        kind.box = kind.columns > 3 and 80 or 130
        for row = 1, 5 do
            for column = 0, kind.columns - 1 do
                local slot = column * 5 + row
                table.insert(kind.order, slot <= pad.slots and slot or false)
            end
        end
        kinds[#kinds + 1] = kind
    end

    local y = 0
    page.views = {}
    for i, kind in ipairs(kinds) do
        local view = CreateFrame("Frame", nil, page)
        view:SetAllPoints(page)
        kind.view, page.views[i] = view, view
        Caption(view, 0, 0, kind.caption)
        -- As high as the highest pad needs, and no lower than the others
        local high = math.max(STAGE, (kind.height or 0) + 10)
        local stage = T.Card(view, 0, -20, kit.width, high)
        T.Gradient(stage, "BACKGROUND", -1, "HORIZONTAL", C.red, 0.16, C.blue, 0.16):SetAllPoints(stage)
        -- The pad as it stands under the team line. Its buttons work here too.
        local sample = kind.Pad(stage)
        sample:SetPoint("CENTER")
        kit.Add(sample)
        view.stage, view.sample = stage, sample
        local legend = T.Text(view, 12, C.dim)
        legend:SetPoint("TOPLEFT", 0, -20 - high - 8)
        legend:SetWidth(kit.width)
        legend:SetJustifyH("LEFT")
        legend:SetText(kind.legend)
        local cells = {}
        for c, slot in ipairs(kind.order) do
            cells[c] = slot and function(parent, width, height)
                local row = CreateFrame("Frame", nil, parent)
                row:SetSize(width, height)
                T.Words(row, kind.Name(slot))
                local box = T.KeyBox(row, kind.box, function() return kit.opt[kind.option .. slot] end, function(key)
                    kind.SetKey(slot, key)
                    kit.Changed()
                end)
                box:SetPoint("RIGHT", -16, 0)
                row.Sync = box.Sync
                return row
            end
        end
        -- The page is full to its foot: 474 high, and the longest of them ends there
        y = math.min(y, Grid(view, kit, -20 - high - 8 - LEGEND - 12, L["KEYS"], KEYH, cells, kind.columns))
    end

    -- On the stage, beside the pad. At its left: which battleground. At its right: the pad
    -- itself on the screen, here and now, to be tried without a match.
    local chosen, open = 1, false
    local chips, try = {}, nil
    local function Label()
        try.SetLabel(kinds[chosen].Testing() and L["End the test"] or L["Try it on the screen"])
    end
    -- While the page is open the keys of the battleground shown work anywhere, to be tried
    local function Choose(i)
        chosen = i
        for k, kind in ipairs(kinds) do
            kind.view:SetShown(k == i)
            kind.Try(open and k == i)
        end
        for _, chip in ipairs(chips) do chip.Refresh() end
        Label()
    end
    try = T.Button(page, 150, "", function()
        local kind = kinds[chosen]
        kind.Test(not kind.Testing())
        Label()
    end)
    -- With the size and the language under it, the three in the middle of the lowest
    -- stage's height: the button 34 high, the size 34, the language 24, and 8 between them
    local top = (STAGE - (34 + 8 + 34 + 8 + 24)) / 2
    try:SetPoint("RIGHT", page, "TOPLEFT", kit.width - 10, -20 - top - 17)
    try:SetFrameLevel(page:GetFrameLevel() + 10)
    page.try = try
    -- How large the pad is, on the screen and here
    local size = T.Gauge(page, 150, L["Size"], ns.CALLOUT_SMALLEST, 100, 5,
        function() return math.floor(ns.CalloutScale() * 100 + 0.5) end,
        function(v)
            kit.opt.calloutScale = v
            kit.Changed()
        end,
        function(v) return v .. "%" end)
    size:SetPoint("TOPRIGHT", page, "TOPLEFT", kit.width - 10, -20 - top - 34 - 8)
    size:SetFrameLevel(page:GetFrameLevel() + 10)
    size.slider:SetFrameLevel(page:GetFrameLevel() + 11)
    kit.Add(size)
    kit.Add({ Sync = function()
        for _, view in ipairs(page.views) do
            view.sample:SetScale(ns.CalloutScale())
            view.sample.Grow(ns.CalloutGrow())
            view.sample.Plain(ns.CalloutPlain())
        end
    end })
    page.size = size
    -- What language goes to the chat: each by its own name, in its own letters. Chosen, the
    -- sample says a sentence of it
    local tongue = T.Choice(page, 150, 24, L["Language"], ns.TONGUES, ns.TONGUE_NAMES, ns.CalloutTongue, function(code)
        ns.SetCalloutTongue(code)
        kit.Changed()
        local kind = kinds[chosen]
        kind.view.sample.Tell((L["Not sent here: %s"]):format(kind.Sentence()), "shown")
    end, true, ns.latin and T.STRONG or STANDARD_TEXT_FONT)
    tongue:SetPoint("TOPRIGHT", page, "TOPLEFT", kit.width - 10, -20 - top - 34 - 8 - 34 - 8)
    tongue:SetFrameLevel(page:GetFrameLevel() + 10)
    tongue.box:SetFrameLevel(page:GetFrameLevel() + 11)
    tongue:HookScript("OnEnter", function()
        if tongue.list:IsShown() then return end
        GameTooltip:SetOwner(tongue, "ANCHOR_TOP")
        GameTooltip:SetText(L["Language"], 1, 1, 1)
        GameTooltip:AddLine(L["What the callouts write in the chat. The buttons keep the language of the game."], 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    tongue:HookScript("OnLeave", function() GameTooltip:Hide() end)
    tongue:HookScript("OnClick", function() GameTooltip:Hide() end)
    kit.Add(tongue)
    page.tongue = tongue
    if #kinds > 1 then
        -- One under the other, 26 high and 6 apart, in the middle of the stage's height
        local first = (STAGE - (#kinds * 32 - 6)) / 2
        for i, kind in ipairs(kinds) do
            local chip = TextChip(page, 10, -20 - first - (i - 1) * 32, ns.MapName(kind.map),
                function() return chosen == i end, function() Choose(i) end)
            chip:SetFrameLevel(page:GetFrameLevel() + 10)
            chips[i] = chip
        end
        -- One under the other they are of one width: that of the longest name
        local wide = 0
        for _, chip in ipairs(chips) do wide = math.max(wide, chip:GetWidth()) end
        for _, chip in ipairs(chips) do chip:SetWidth(wide) end
    end
    page.chips = chips
    -- The test also ends by the button beside the pad, by /bgwr say test, by a loading screen
    kit.Live({ Sync = Label })

    Grid(page, kit, y, L["ON THE SCREEN"], ROWH, {
        Option(kit, "callouts", L["Quick callouts"], L["The pad and its keys, in each battleground that has one"]),
        Option(kit, "calloutPad", L["Show the pad"], L["Under the team line. The keys work without it"]),
    })
    page:SetScript("OnShow", function()
        open = true
        Choose(chosen)
    end)
    page:SetScript("OnHide", function()
        open = false
        Choose(chosen)
    end)
    Choose(1)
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
        if i == 2 then T.Stripe(row) end
        T.Words(row, action[1], action[2])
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
        if i % 2 == 0 then T.Stripe(row) end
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
    { L["INSIGHT"], L["Matches"], "IconHistory", L["Matches"], L["The battlegrounds you played, and how they ended."], BuildMatches },
    { L["INSIGHT"], L["Reputation"], "IconRep", L["Reputation"], L["What a game gives with its faction, and how many games are left to Exalted."], BuildReputation },
    { L["SETTINGS"], L["Visibility"], "IconEye", L["Visibility"], L["Where win rates are shown, and whose."], BuildVisibility },
    { L["SETTINGS"], L["Nameplate"], "IconPlate", L["Nameplate"], L["What stands beside the name, and where exactly."], BuildNameplate },
    { L["SETTINGS"], L["Colours"], "IconColours", L["Colours"], L["Which win rates are good, set against real players."], BuildColours },
    { L["SETTINGS"], L["Battleground"], "IconFlag", L["Battleground"], L["The two teams, and players met before."], BuildBattleground },
    { L["SETTINGS"], L["Healers"], "IconHeal", L["Healers"], L["Enemy healers marked, for you and for the team."], BuildHealers },
    { L["SETTINGS"], L["Callouts"], "IconSay", L["Callouts"], L["One key tells the team where a flag carrier is, or how many come to a node."], BuildCallouts },
    { L["SETTINGS"], L["Data"], "IconData", L["Data"], L["What is stored on this computer."], BuildData },
}) do
    -- A file new in this version is not found until the game starts again: after an
    -- update while it runs there are no callouts yet nor reputation, and no page for them
    if (p[6] ~= BuildCallouts or ns.CalloutPad) and (p[6] ~= BuildReputation or ns.Reputations) then
        Pages[#Pages + 1] = { group = p[1], name = p[2], icon = p[3], title = p[4], about = p[5], Build = p[6] }
    end
end
