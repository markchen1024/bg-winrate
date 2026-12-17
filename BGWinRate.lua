-- Battleground win rate beside the name on every player nameplate.
--
-- Data: the game's own statistics of another player, through
-- SetAchievementComparisonUnit -> INSPECT_ACHIEVEMENT_READY -> GetComparisonStatistic.
-- One player can be asked about at a time, so nameplates wait in a queue and results
-- are cached by name (in a battleground an enemy's name reads but the GUID is secret).
--
--   74% 57      win rate (the colour is its tier) and games: in a battleground of this
--               battleground, elsewhere of all of them
--   68%* 105    of all of them, in a battleground this player has under ten games of
--   ...         waiting     ?  the game did not answer     -  answered, no games
--
-- Names the game draws without a nameplate cannot carry text, so friendly player
-- nameplates are switched on once; /bgwr plates puts the settings back.
--
-- /bgwr          status      /bgwr toggle   on/off      /bgwr clear   forget everything
-- /bgwr options  the settings window (also: the minimap button, see Options.lua)
-- /bgwr plates   friendly nameplates on, or back to how they were
-- /bgwr heal     the player targeted is a healer, or is none after all (see Marks.lua)
-- /bgwr mark     the icon of enemy healers on every nameplate for a while, to look at it
-- /bgwr meter    what the game's damage meter tells of healers, kept to look at (see Marks.lua)
-- /bgwr board    whether the scoreboard put in order tells who heals, kept to look at

local _, ns = ...
local L = ns.L

local QUERY_GAP = 1.0          -- seconds between two queries
local TIMEOUT = 3              -- seconds to wait for an answer
local SETTLE = 0.2             -- seconds between the event and the read
local RETRY = { 10, 30, 120 }  -- seconds before asking again after no answer
local FRESH = 6 * 3600         -- a cached result older than this is asked for again,
local FRESH_BG = 1800          -- in a battleground sooner: there the games are played
local FRESH_EMPTY = 3600       -- the same for an answer without any games
local FRESH_IDLE = 600         -- with nobody left to ask about, results older than this are renewed
local LOW_GAMES = 10           -- with fewer games a win rate says little
local KEEP = 30 * 86400        -- and one older than this is dropped,
local KEEP_EMPTY = 7 * 86400   -- one without any games sooner

local DEFAULTS = {
    games = true,              -- the number of games after the rate
    thisMap = true,            -- in a battleground: this battleground's games, not all of them
    noGames = true,            -- "-" for players without games
    waiting = true,            -- "..." and "?"
    inBG = true, outside = true,   -- where
    friends = true, enemies = true,
    minLevel = 1,              -- players of a lower level are left out
    plates = true,             -- the win rate on nameplates
    tooltip = true,            -- and in the tooltip of a player pointed at
    size = 10, x = 0, y = 0,
    -- Win rates from which the colours start, best first. About a fifth of the players
    -- met (248 with ten games or more, November 2026) falls into each.
    tier1 = 66, tier2 = 59, tier3 = 53, tier4 = 45,
    style = "slab",            -- how the win rate is drawn: one of STYLES
    place = "barLeft",         -- and where it stands: one of PLACES
    lowGrey = true,            -- win rates of fewer than LOW_GAMES games in grey
    teams = true,              -- both teams compared, in a battleground
    ranks = true,              -- with the PvP ranks: the average of each team, and each player's in its list
    markButtons = true,        -- beside the team line: mark the target as a healer, or as the flag carrier
    metChat = true, metTooltip = true,
    healerMark = true,         -- a large icon over the nameplates of enemy healers
    markSize = 64,             -- how large
    healerMaybe = true,        -- a smaller one for who may be a healer: the class can, nothing else is known
    shareMarks = true,         -- healers known are told to teammates with this addon
    meterReset = true,         -- the game's damage meter is emptied when a battleground begins (see Marks.lua)
    teamMark = false,          -- and get the game's own markers, for everybody
    repLine = true,            -- after a game the chat tells what it gave in reputation (see Reputation.lua)
    callouts = true,           -- a key or a click tells the team: in Warsong Gulch where a flag carrier is,
                               -- in Arathi Basin and Darkspear Islands how many come to a node
    calloutPad = true,         -- with its buttons under the team line
    calloutScale = 100,        -- how large the pad is, of a hundred: 60 to 100
    calloutTongue = "",        -- the language of what is sent: one of ns.TONGUES, "" for the one that fits the server
    calloutAt = "",            -- where the pad was dragged to; "" for under the team line (see Callouts.lua)
    -- The key of each button, as the game writes keys: "" for none (see Callouts.lua)
    calloutKey1 = "", calloutKey2 = "", calloutKey3 = "", calloutKey4 = "", calloutKey5 = "",
    calloutKey6 = "", calloutKey7 = "", calloutKey8 = "", calloutKey9 = "", calloutKey10 = "",
    calloutKey11 = "",         -- the last one goes from one base to the other
    -- And of each button of Arathi Basin: the five nodes, then the ten that speak of one (see Nodes.lua)
    arathiKey1 = "", arathiKey2 = "", arathiKey3 = "", arathiKey4 = "", arathiKey5 = "",
    arathiKey6 = "", arathiKey7 = "", arathiKey8 = "", arathiKey9 = "", arathiKey10 = "",
    arathiKey11 = "", arathiKey12 = "", arathiKey13 = "", arathiKey14 = "", arathiKey15 = "",
    -- And of Darkspear Islands: the four bases and the middle, the ten, then the three of the flag
    darkspearKey1 = "", darkspearKey2 = "", darkspearKey3 = "", darkspearKey4 = "", darkspearKey5 = "",
    darkspearKey6 = "", darkspearKey7 = "", darkspearKey8 = "", darkspearKey9 = "", darkspearKey10 = "",
    darkspearKey11 = "", darkspearKey12 = "", darkspearKey13 = "", darkspearKey14 = "", darkspearKey15 = "",
    darkspearKey16 = "", darkspearKey17 = "", darkspearKey18 = "",
    minimap = true, angle = 215,
}

local db
local opt                      -- db.options
local visible = {}             -- [unit token] = { key, guid, enemy, plate, text }
local failed = {}              -- [key] = { n = failures, at = GetTime() of the next try }
local pending                  -- { unit, key, guid, info, ... }
local nextQueryAt = 0
local askedGUIDs = {}          -- readable GUIDs asked about this session
local lateSecretUntil = 0      -- an answer about an enemy may still arrive until then
local blockedAlways, blockedInCombat = false, false
local statIDs                  -- { total = {played, won}, maps = { [name] = {played, won} } }

local frame = CreateFrame("Frame")

--------------------------------------------------------------------------------------
-- Reading the client: any value may be secret, and a secret must not be compared
--------------------------------------------------------------------------------------

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return Plain(a), Plain(b)
end

local function Say(fmt, ...)
    print("|cff66ccffBG WinRate|r " .. fmt:format(...))
end

local function UnitKey(unit)
    local first, surname = Call(UnitName, unit)
    -- A player the client has not loaded yet is called "Unknown", as are all the others
    if type(first) ~= "string" or first == "" or first == UNKNOWNOBJECT then return nil end
    if type(surname) == "string" and surname ~= "" then first = first .. " " .. surname end
    return first:lower()
end

local function Number(v)
    if type(v) == "string" then v = v:gsub("[^%d]", "") end
    return tonumber(v)
end

--------------------------------------------------------------------------------------
-- Which statistics
--------------------------------------------------------------------------------------

-- By number, for clients in other languages. Each map: played, won, instance map.
local KNOWN_TOTAL = { 839, 840 }
local KNOWN_MAPS = {
    ["Alterac Valley"] = { 53, 49, 30 },
    ["Arathi Basin"] = { 55, 51, 529 },
    ["Warsong Gulch"] = { 52, 105, 489 },
    ["Darkspear Islands"] = { 64179, 64176, 2997 },
}

local function StatExists(id)
    local _, name = Call(GetAchievementInfo, id)
    return type(name) == "string"
end

local function FindStats()
    if statIDs then return true end
    local found = { maps = {} }
    local played, won
    for _, category in pairs(GetStatisticsCategoryList()) do
        for i = 1, GetCategoryNumAchievements(category) do
            local _, skip, id = GetStatistic(category, i)
            local name = not skip and id and Plain((select(2, GetAchievementInfo(id))))
            if type(name) == "string" then
                if name == "Battlegrounds played" then played = id end
                if name == "Battlegrounds won" then won = id end
                local map, kind = name:match("^(.+) (battles)$")
                if not map then map, kind = name:match("^(.+) (victories)$") end
                if map then
                    found.maps[map] = found.maps[map] or {}
                    found.maps[map][kind == "battles" and "played" or "won"] = id
                end
            end
        end
    end
    if not (played and won) then
        -- Not an English client
        if not (StatExists(KNOWN_TOTAL[1]) and StatExists(KNOWN_TOTAL[2])) then return false end
        played, won, found.maps = KNOWN_TOTAL[1], KNOWN_TOTAL[2], {}
        for map, ids in pairs(KNOWN_MAPS) do
            if StatExists(ids[1]) and StatExists(ids[2]) then found.maps[map] = { played = ids[1], won = ids[2] } end
        end
    end
    found.total = { played = played, won = won }
    for map, ids in pairs(found.maps) do
        if not (ids.played and ids.won) then found.maps[map] = nil end
    end
    statIDs = found
    return true
end

-- The statistics name of the battleground we are in, or nil
local function CurrentMap()
    local inside, kind = IsInInstance()
    if not inside or kind ~= "pvp" or not FindStats() then return nil end
    local id = Plain((select(8, GetInstanceInfo())))
    for map, ids in pairs(KNOWN_MAPS) do
        if ids[3] == id and statIDs.maps[map] then return map end
    end
    local name = Plain((GetInstanceInfo()))
    if type(name) ~= "string" then return nil end
    for map in pairs(statIDs.maps) do
        if name:find(map, 1, true) then return map end
    end
    return nil
end

local function ReadPair(ids)
    local played = Number((Call(GetComparisonStatistic, ids.played)))
    if not played then return nil end
    return { played, Number((Call(GetComparisonStatistic, ids.won))) or 0 }
end

--------------------------------------------------------------------------------------
-- Display
--------------------------------------------------------------------------------------

local COLORS = { "ff5fe36a", "ffb4dc46", "fff5d24a", "fff59a3c", "fff0554a" }  -- green to red

local function ColorOf(rate)
    for i = 1, 4 do
        if rate >= opt["tier" .. i] then return COLORS[i] end
    end
    return COLORS[5]
end

-- The colour of a win rate: grey when it rests on too few games
local function PairColor(pair)
    if opt.lowGrey and pair[1] < LOW_GAMES then return "ff9a9a9a" end
    return ColorOf(math.floor(pair[2] / pair[1] * 100 + 0.5))
end

-- A win rate in its parts: "74%*", "57" (or "") and the colour
local function Split(pair, mark)
    local rate = math.floor(pair[2] / pair[1] * 100 + 0.5)
    return ("%d%%%s"):format(rate, mark), opt.games and tostring(pair[1]) or "", PairColor(pair)
end

-- The same as one coloured text. gap: what stands between the rate and the games, to
-- set the lines of a list under each other.
local function Colored(pair, mark, gap)
    local rate, games, color = Split(pair, mark)
    local text = ("|c%s%s|r%s"):format(color, rate, gap or "")
    return games ~= "" and ("%s |cffa8a29a%s|r"):format(text, games) or text
end

-- One number for both: a rate in grey is a rate that is not counted
local MIN_GAMES = LOW_GAMES    -- fewer games tell little of a player

-- The games of a player that count, { played, won }, on the nameplate and in the team
-- line alike. In a battleground those of this battleground, unless the setting says all
-- of them; who has too few here is told by all battlegrounds, and then true comes second.
-- own: the player at the keyboard, whose games the game tells at once.
local function GamesOf(row, own)
    local map = opt.thisMap and CurrentMap() or nil
    local total
    if own then total = ns.Own() else total = row and row.total end
    if not map then return total, false end
    local here
    if own then here = ns.Own(map) else here = row and row.maps and row.maps[map] end
    if here and here[1] >= MIN_GAMES then return here, false end
    if total and total[1] >= MIN_GAMES then return total, true end
    if here and here[1] > 0 then return here, false end
    return total, total ~= nil
end
ns.GamesOf, ns.MIN_GAMES = GamesOf, MIN_GAMES

-- What stands on a player's nameplate: rate, games and colour, or a grey text and "" for no rate
local function TextFor(key)
    local row = db.players[key]
    if row then
        local pair, all = GamesOf(row)
        if pair and pair[1] > 0 then return Split(pair, all and "*" or "") end
        return opt.noGames and "|cff808080-|r" or "", ""
    end
    if not opt.waiting then return "", "" end
    return failed[key] and "|cff808080?|r" or "|cff808080...|r", ""
end

--------------------------------------------------------------------------------------
-- The tag: the win rate, the games behind it, and a shape under both
--------------------------------------------------------------------------------------

local MEDIA = "Interface\\AddOns\\BGWinRate\\Media\\"
local STYLES = { "slab", "tag", "plain", "capsule", "elvui", "ellesmere", "plater", "platynator" }
-- Beside the health bar or the name, at either end. Any style stands at any of them.
local PLACES = { "barLeft", "barRight", "nameLeft", "nameRight" }
local SLANT = 0.45             -- how wide a slanted end is, of its height
local DARK = { 0.06, 0.055, 0.05 }

-- Four styles look like the nameplates of an addon that draws its own, after what each is set
-- to at first (read in their sources, December 2026).
--   font       the addon's letters, used where the addon runs; other: those used elsewhere
--   ground     the colour under the text and how much of it is let through; nil for the
--              colour of the rate itself, darker towards the foot
--   edge       the colour of the line around it, `thick` wide
--   left, right, tall   the ground's room beside the text, and over its size
--   mark       where the colour of the rate is: the "number", a "strip" at the left end, a
--              "line" along the foot as long as the rate is high, or the "ground"
local OURS, NARROW = MEDIA .. "BGWR-SemiBold.ttf", "Fonts\\ARIALN.TTF"
local BOXES = {
    elvui = {
        addon = "ElvUI", font = "Interface\\AddOns\\ElvUI\\Game\\Shared\\Media\\Fonts\\PTSansNarrow.ttf", other = NARROW,
        outline = "OUTLINE", ground = { 0.06, 0.06, 0.06, 0.8 }, edge = { 0, 0, 0, 1 }, thick = 1,
        left = 5, right = 5, tall = 5, mark = "number",
    },
    ellesmere = {
        addon = "EllesmereUI", font = "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf", other = OURS,
        outline = "", ground = { 0.12, 0.12, 0.12, 1 }, edge = { 0.067, 0.067, 0.067, 1 }, thick = 1,
        left = 5, right = 5, tall = 7, mark = "line",
    },
    plater = {
        other = NARROW,         -- it has the game's own
        outline = "OUTLINE", ground = { 0.08, 0.08, 0.08, 0.89 }, edge = { 0, 0, 0, 0.834 }, thick = 1,
        left = 6, right = 4, tall = 4, mark = "strip",
    },
    platynator = {
        addon = "Platynator", font = "Interface\\AddOns\\Platynator\\Assets\\RobotoCondensed-Bold.ttf", other = OURS,
        outline = "", edge = { 0, 0, 0, 1 }, thick = 2,
        left = 5, right = 5, tall = 4, mark = "ground",
    },
}
-- [rate font string] = { games = font string, layers = { edge, accent, fill }, shade = texture }
local tags = {}

local function Tag(parent)
    local tag = { layers = {} }
    for sub = 1, 3 do
        local parts = {}
        for i = 1, 3 do parts[i] = parent:CreateTexture(nil, "ARTWORK", nil, sub) end
        tag.layers[sub] = parts
    end
    -- Darker towards the foot: a picture of its own, for no other shape to undo
    tag.shade = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    tag.shade:SetColorTexture(1, 1, 1, 1)
    tag.shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0.56), CreateColor(0, 0, 0, 0))
    tag.shade:Hide()
    tag.games = parent:CreateFontString(nil, "OVERLAY")
    local text = parent:CreateFontString(nil, "OVERLAY")
    tags[text] = tag
    return text
end

-- One layer of the shape, from the text's left to the games' right.
-- caps: "round" or "slant" ends, nil for none.
-- right nil: a strip at the left end only, padRight wide. Layers must not lie on each other
-- more than they need to: a faded nameplate lets the lower one show through.
local function Shape(parts, caps, left, right, padLeft, padRight, height, color, dim)
    local middle = parts[2]
    middle:SetColorTexture(1, 1, 1, 1)
    middle:ClearAllPoints()
    middle:SetPoint("LEFT", left, "LEFT", -padLeft, 0)
    if right then middle:SetPoint("RIGHT", right, "RIGHT", padRight, 0) else middle:SetWidth(padRight) end
    middle:SetHeight(height)
    for i = 1, 3, 2 do
        local cap = parts[i]
        if caps and (right or i == 1) then
            cap:SetTexture(MEDIA .. (caps == "round" and "Circle" or "Slant"))
            if caps == "round" then
                cap:SetTexCoord(i == 1 and 0 or 0.5, i == 1 and 0.5 or 1, 0, 1)
                cap:SetSize(height / 2, height)
            else
                -- The same triangle, turned over for the right end
                cap:SetTexCoord(i == 1 and 0 or 1, i == 1 and 1 or 0, i == 1 and 0 or 1, i == 1 and 1 or 0)
                cap:SetSize(height * SLANT, height)
            end
            cap:ClearAllPoints()
            cap:SetPoint(i == 1 and "RIGHT" or "LEFT", middle, i == 1 and "LEFT" or "RIGHT")
            cap:Show()
        else
            cap:Hide()
        end
    end
    dim = dim or 1
    for _, tex in ipairs(parts) do tex:SetVertexColor(color[1] * dim, color[2] * dim, color[3] * dim, 1) end
    middle:Show()
end

local function HideShape(tag)
    for _, parts in ipairs(tag.layers) do
        for _, tex in ipairs(parts) do tex:Hide() end
    end
    tag.shade:Hide()
end

local GAP = 4                  -- between the rate and the games

-- The ground, the edge and the mark of one of the four. share: the rate, 0 to 1.
local function Box(tag, box, text, right, size, tint, share)
    local function Paint(tex, color, dim)
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetVertexColor(color[1] * dim, color[2] * dim, color[3] * dim, color[4] or 1)
        tex:ClearAllPoints()
        tex:Show()
    end
    local ground = tag.layers[1][2]
    Paint(ground, box.ground or tint, box.ground and 1 or 0.66)
    ground:SetPoint("LEFT", text, "LEFT", -box.left, 0)
    ground:SetPoint("RIGHT", right, "RIGHT", box.right, 0)
    ground:SetHeight(size + box.tall)

    -- Around the ground and not under it: where that lets through, the edge would show
    local thick = box.thick
    local head, foot, first, last = tag.layers[3][1], tag.layers[3][2], tag.layers[3][3], tag.layers[2][1]
    for _, edge in ipairs({ head, foot, first, last }) do Paint(edge, box.edge, 1) end
    head:SetPoint("BOTTOMLEFT", ground, "TOPLEFT", -thick, 0)
    head:SetPoint("BOTTOMRIGHT", ground, "TOPRIGHT", thick, 0)
    head:SetHeight(thick)
    foot:SetPoint("TOPLEFT", ground, "BOTTOMLEFT", -thick, 0)
    foot:SetPoint("TOPRIGHT", ground, "BOTTOMRIGHT", thick, 0)
    foot:SetHeight(thick)
    first:SetPoint("TOPRIGHT", ground, "TOPLEFT", 0, 0)
    first:SetPoint("BOTTOMRIGHT", ground, "BOTTOMLEFT", 0, 0)
    first:SetWidth(thick)
    last:SetPoint("TOPLEFT", ground, "TOPRIGHT", 0, 0)
    last:SetPoint("BOTTOMLEFT", ground, "BOTTOMRIGHT", 0, 0)
    last:SetWidth(thick)

    local mark = tag.layers[2][2]
    if box.mark == "strip" then
        Paint(mark, tint, 1)
        mark:SetPoint("TOPLEFT", ground, "TOPLEFT", 0, 0)
        mark:SetPoint("BOTTOMLEFT", ground, "BOTTOMLEFT", 0, 0)
        mark:SetWidth(3)
    elseif box.mark == "line" then
        Paint(mark, tint, 1)
        mark:SetPoint("BOTTOMLEFT", ground, "BOTTOMLEFT", 0, 0)
        mark:SetHeight(2)
        local wide, more = Call(text.GetStringWidth, text), right ~= text and Call(right.GetStringWidth, right)
        if type(wide) == "number" and (right == text or type(more) == "number") then
            wide = box.left + wide + (more and GAP + more or 0) + box.right
            mark:SetWidth(math.max(1, wide * share))
        else
            -- Not measured: along all of the foot
            mark:SetPoint("BOTTOMRIGHT", ground, "BOTTOMRIGHT", 0, 0)
        end
    elseif box.mark == "ground" then
        tag.shade:ClearAllPoints()
        tag.shade:SetPoint("BOTTOMLEFT", ground, "BOTTOMLEFT", 0, 0)
        tag.shade:SetPoint("BOTTOMRIGHT", ground, "BOTTOMRIGHT", 0, 0)
        tag.shade:SetHeight((size + box.tall) * 0.6)
        tag.shade:Show()
    end
end

-- box: one of BOXES, whose letters the text gets; nil for our own
local function SetFont(text, size, flags, box)
    local file = box and (box.addon and Call(C_AddOns and C_AddOns.IsAddOnLoaded, box.addon) and box.font or box.other) or OURS
    -- A font file added while the game runs is not found until the next start
    if not text:SetFont(file, size, flags) then text:SetFont(STANDARD_TEXT_FONT, size - 1, flags) end
end

-- Shows a rate (color given) or a grey text (color nil) in the chosen style
local function Draw(text, rate, games, color)
    local tag = tags[text]
    local style, size = opt.style, opt.size
    local box = BOXES[style]
    local outline = box and box.outline or style == "plain" and "OUTLINE" or ""
    SetFont(text, size + (style == "plain" and 2 or 1), outline, box)
    SetFont(tag.games, size - 1, outline, box)
    for _, fs in ipairs({ text, tag.games }) do
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(outline == "" and 1 or 0, outline == "" and -1 or 0)
    end
    -- On the flat tag the colour is in the strip, the number is white
    local white = style == "tag" or box and box.mark ~= "number"
    local share = (tonumber(rate:match("^%d+")) or 0) / 100
    if color and not white then rate = ("|c%s%s|r"):format(color, rate) end
    text:SetTextColor(0.95, 0.93, 0.91)
    text:SetText(rate)
    -- Lighter where nothing dark is under them
    local light = style == "plain" or style == "platynator"
    tag.games:SetTextColor(light and 0.86 or 0.66, light and 0.84 or 0.64, light and 0.8 or 0.6)
    tag.games:SetText(games)
    text:Show()
    tag.games:Show()
    HideShape(tag)
    if not color or style == "plain" then return end

    local tint = { tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255, tonumber(color:sub(7, 8), 16) / 255 }
    local right = games ~= "" and tag.games or text
    local edge, accent, fill = tag.layers[1], tag.layers[2], tag.layers[3]
    if box then
        Box(tag, box, text, right, size, tint, share)
    elseif style == "capsule" then
        -- Like the game's level badge: dark, with a thin edge in the colour of the rate
        Shape(edge, "round", text, right, -2, -2, size + 6, tint, 0.75)
        Shape(fill, "round", text, right, -2, -2, size + 4, DARK)
    elseif style == "tag" then
        Shape(edge, nil, text, right, 8, 5, size + 5, { 0, 0, 0 })
        Shape(accent, nil, text, nil, 7, 3, size + 3, tint)
        Shape(fill, nil, text, right, 5, 4, size + 3, DARK)
    else
        -- A slanted piece; the fill sits a little to the right, so the colour shows along the left edge
        Shape(edge, "slant", text, right, 5, 3, size + 6, { 0, 0, 0 })
        Shape(accent, "slant", text, nil, 4, 3, size + 4, tint)
        Shape(fill, "slant", text, right, 1, 2, size + 4, DARK)
    end
end

local function HideText(text)
    text:Hide()
    tags[text].games:Hide()
    HideShape(tags[text])
end

-- What the shape of the chosen style takes to the left of the text and to the right of it,
-- and how high it is, by the numbers it is drawn with (see Box and Draw)
local function Reach()
    local style, height = opt.style, opt.size + 6
    local box = BOXES[style]
    if box then return box.left + box.thick, box.right + box.thick, opt.size + box.tall + 2 * box.thick end
    if style == "tag" then return 8, 5, height - 1 end
    -- A slanted or a round end is the wider, the larger it is
    if style == "slab" then return 5 + height * SLANT, 3 + height * SLANT, height end
    if style == "capsule" then return height / 2 - 2, height / 2 - 2, height end
    return 1, 1, 0.8 * (opt.size + 2)      -- a text alone: its outline, and its digits
end

local AT_BAR, AT_NAME = 4, 5   -- the room left free beside each
local NAME_TALL = 12           -- a name that cannot be measured

-- Puts the rate and the games behind it where the setting wants them.
-- bar, name: what is seen there, nil for what is not, and one of them is.
-- last: what ends the bar at its right, where that is more than the bar.
-- inside: the name is written in the bar.
local function Place(text, bar, name, last, inside)
    local games, place = tags[text].games, opt.place
    local x, y = opt.x, opt.y
    local before, after, height = Reach()
    -- Without a bar it stands behind the name, and without a name of its own at that side of the bar
    local left = place == "nameLeft" or place == "barLeft" and bar ~= nil
    local to, point, room = name, left and "LEFT" or "RIGHT", AT_NAME
    if bar and (not name or inside or place == "barLeft" or place == "barRight") then
        to, room = not left and last or bar, AT_BAR
    else
        if bar then
            -- Its foot over that of the name, to stay clear of the bar and the level under it
            local tall = Call(name.GetStringHeight, name)
            if type(tall) ~= "number" or tall <= 0 then tall = NAME_TALL end
            y = y + math.max(opt.style == "plain" and 0 or 2, (height - tall) / 2 + 1)
        end
        -- A centred name is narrower than its region: beside the letters, when they can be measured
        local width = Call(name.GetStringWidth, name)
        if type(width) == "number" and width > 0 then point, room = "CENTER", width / 2 + AT_NAME end
    end
    text:ClearAllPoints()
    games:ClearAllPoints()
    if left then
        games:SetPoint("RIGHT", to, point, x - room - after, y)
        text:SetPoint("RIGHT", games, "LEFT", opt.games and -GAP or 0, 0)
    else
        text:SetPoint("LEFT", to, point, x + room + before, y)
        games:SetPoint("LEFT", text, "RIGHT", GAP, 0)
    end
end

local function Seen(region)
    return type(region) == "table" and Call(region.IsVisible, region) == true
end

-- The health bar and the name an addon shows on this nameplate in place of the game's; nil
-- for one that is not shown. To be called with Call: a nameplate may forbid to be looked into.
local function Theirs(plate)
    -- ElvUI and Plater leave word on the nameplate
    local own = plate.unitFrame
    if Seen(own) then
        local bar, name = own.Health or own.healthBar, own.Name or own.unitName
        -- Plater has another text for a name alone
        if Seen(own.ActorNameSpecial) then name = own.ActorNameSpecial end
        return Seen(bar) and bar or nil, Seen(name) and name or nil
    end
    -- EllesmereUI and Platynator lay a frame on it, known by what it is made of
    for _, child in ipairs({ plate:GetChildren() }) do
        if Seen(child) and child.nameplate == plate and child.health then
            return Seen(child.health) and child.health or nil, Seen(child.name) and child.name or nil
        elseif Seen(child) and type(child.widgets) == "table" then
            local bar, name
            for _, widget in ipairs(child.widgets) do
                local kind = type(widget.details) == "table" and widget.details.kind
                if kind == "health" and Seen(widget) then bar = bar or widget end
                if kind == "creatureName" and Seen(widget.text) then name = name or widget.text end
            end
            if bar or name then return bar, name end
        end
    end
end

-- Finds what is on this nameplate, and puts the rate there
local function Anchor(text, plate)
    local bar, name = Call(Theirs, plate)
    if bar or name then return Place(text, bar, name) end
    local unitFrame = plate.UnitFrame
    if unitFrame then
        bar, name = not unitFrame.showOnlyName and unitFrame.HealthBarsContainer or nil, unitFrame.name
    end
    if bar or name then
        local styles = NamePlateConstants and NamePlateConstants.NAME_ANCHOR_STYLES
        local style = NamePlateSetupOptions and NamePlateSetupOptions.unitNameAnchorStyle
        -- The game has the level to the right of the bar
        local level = unitFrame.PlayerLevelDiffFrame
        return Place(text, bar, name, Seen(level) and level or nil, styles and style == styles.InsideHealthBar)
    end
    local games = tags[text].games
    text:ClearAllPoints()
    games:ClearAllPoints()
    text:SetPoint("BOTTOM", plate, "TOP", opt.x, 2 + opt.y)
    games:SetPoint("LEFT", text, "RIGHT", GAP, 0)
end

-- Is this player shown here? One whose side is secret counts as both sides.
local function Wanted(info)
    local _, kind = IsInInstance()
    if kind == "pvp" and not opt.inBG or kind ~= "pvp" and not opt.outside then return false end
    if info.level and info.level < opt.minLevel then return false end
    if info.hover and not opt.tooltip then return false end
    if info.enemy == nil then return true end
    if info.enemy then return opt.enemies end
    return opt.friends
end

local MARK_MAYBE = 0.5         -- the icon over one who only may be a healer, against opt.markSize
local marks = {}               -- [plate] = { icon, flag }, plates are reused
local holders = {}             -- [plate] = the frame our pieces of it are on
local tryMarkUntil = 0          -- /bgwr mark: until then every nameplate has the icon

-- Healers are marked in battlegrounds only: in the world, on a server where everybody
-- can be attacked, half the players around would carry an icon.
local function InBattleground()
    local inside, kind = IsInInstance()
    return inside and kind == "pvp" or false
end
ns.InBattleground = InBattleground

-- An enemy: the game says so, the scoreboard does, or the faction
local function Hostile(info)
    if info.enemy == true then return true end
    local other = info.key and ns.Opponent and ns.Opponent(info.key)
    if other ~= nil then return other end
    local row = info.key and db.players[info.key]
    local theirs = info.faction or row and row.faction
    local mine = Call(UnitFactionGroup, "player")
    return theirs ~= nil and mine ~= nil and theirs ~= mine
end

local CAN_HEAL = { PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true }

-- A healer by talents, by having healed in the last match, or because one of us said so
local function Heals(info)
    if not (info.key and ns.RoleOf) then return false end
    local marked, mine = nil, false
    if ns.MarkOf then marked, mine = ns.MarkOf(info.key) end
    if mine then return marked end
    if marked then return true end
    -- In this match: healed more than they hit, or did not, by the scoreboard and the meter
    local now = nil
    if ns.RankHealer then now = ns.RankHealer(info.key) end
    if now ~= nil then return now, false end
    local row = db.players[info.key]
    local board = ns.BoardInfo and ns.BoardInfo(info.key)
    local met = ns.Met and ns.Met(info.key)
    local class = info.class or board and board.class or row and row.class or met and met.class
    local healer = row and row.healer
    if healer == nil and met then healer = met.healer end
    local spec = row and row.spec or board and board.spec
    if ns.RoleOf(class, spec, healer) == "heal" then return true end
    -- A class that can heal, and neither talents nor a match played tell what this one does
    local open = spec == nil and healer == nil and marked == nil and CAN_HEAL[class or ""] or false
    return false, open
end

-- The large icon over an enemy healer, so that the team sees whom to attack first
local function Mark(info)
    local plate = info.plate
    if not plate then return end
    local mark = marks[plate]
    local sure, maybe = GetTime() < tryMarkUntil, false
    if not sure and db.enabled and opt.healerMark and InBattleground() and Hostile(info) then
        sure, maybe = Heals(info)
        maybe = maybe and opt.healerMaybe
    end
    -- Whom one of us marked as carrying the flag has a banner as well
    local carries = db.enabled and info.key ~= nil and ns.Carries ~= nil and InBattleground() and ns.Carries(info.key) or nil
    if not (sure or maybe or carries) then
        if mark then mark.icon:Hide() mark.flag:Hide() end
        return
    end
    if not mark then
        local holder = holders[plate]
        -- The icon alone: it is painted with a dark edge of its own
        mark = { icon = holder:CreateTexture(nil, "OVERLAY", nil, 2), flag = holder:CreateTexture(nil, "OVERLAY", nil, 2) }
        mark.icon:SetTexture(MEDIA .. "RoleHeal")
        mark.flag:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        marks[plate] = mark
    end
    if sure or maybe then
        -- One icon for both: who only may be a healer has it smaller and fainter
        local size = sure and opt.markSize or math.floor(opt.markSize * MARK_MAYBE)
        mark.icon:SetAlpha(sure and 1 or 0.55)
        mark.icon:SetSize(size, size)
        mark.icon:ClearAllPoints()
        mark.icon:SetPoint("BOTTOM", plate, "TOP", 0, 14)
        mark.icon:Show()
    else
        mark.icon:Hide()
    end
    if carries then
        -- The banner of the side whose flag it is
        mark.flag:SetTexture(carries == "Horde" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02")
        local size = math.floor(opt.markSize * 0.7)
        mark.flag:SetSize(size, size)
        mark.flag:ClearAllPoints()
        if sure or maybe then
            mark.flag:SetPoint("BOTTOMLEFT", mark.icon, "BOTTOMRIGHT", 4, 0)
        else
            mark.flag:SetPoint("BOTTOM", plate, "TOP", 0, 14)
        end
        mark.flag:Show()
    else
        mark.flag:Hide()
    end
end

local function Refresh(unit)
    local info = visible[unit]
    if not info then return end
    Mark(info)
    local text = info.text
    if not text then return end
    if not db.enabled or not opt.plates or not info.key or not Wanted(info) then return HideText(text) end
    Anchor(text, info.plate)
    Draw(text, TextFor(info.key))
end

local function RefreshAll()
    for unit in pairs(visible) do Refresh(unit) end
    if ns.RefreshTooltip then ns.RefreshTooltip() end
end

local texts = {}               -- [plate] = our font string, plates are reused

local function TextOn(plate)
    if not texts[plate] then
        local holder = CreateFrame("Frame", nil, plate)
        holder:SetAllPoints(plate)
        holder:SetFrameLevel(plate:GetFrameLevel() + 10)
        holders[plate] = holder
        texts[plate] = Tag(holder)
    end
    return texts[plate]
end

-- A level the game hides (a skull) comes as -1, and counts as unknown
local function LevelOf(unit)
    local level = Plain(Call(UnitLevel, unit))
    return type(level) == "number" and level >= 1 and level or nil
end

-- The class token ("MAGE"). Of an enemy in a battleground the game keeps it secret:
-- there the scoreboard tells.
local function ClassOf(unit)
    local _, class = Call(UnitClass, unit)
    return type(class) == "string" and class ~= "" and class or nil
end

-- The guild, when the game tells: nil both for a player without one and for one kept secret
local function GuildOf(unit)
    local guild = Call(GetGuildInfo, unit)
    return type(guild) == "string" and guild ~= "" and guild or nil
end

-- "Horde" or "Alliance"
local function FactionOf(unit)
    local faction = Call(UnitFactionGroup, unit)
    return (faction == "Horde" or faction == "Alliance") and faction or nil
end

-- What was just seen of a player goes to the row kept of them
local function Note(info)
    local known = info.key and db.players[info.key]
    if not known then return end
    if info.level then known.level = info.level end
    if info.class then known.class = info.class end
    if info.guild then known.guild = info.guild end
    if info.faction then known.faction = info.faction end
end

local function Forget(unit)
    local info = visible[unit]
    if info and info.text then HideText(info.text) end
    local mark = info and info.plate and marks[info.plate]
    if mark then mark.icon:Hide() mark.flag:Hide() end
    visible[unit] = nil
end

local function Track(unit)
    Forget(unit)
    if Call(UnitIsPlayer, unit) ~= true or Call(UnitIsUnit, unit, "player") == true then return end
    local plate = Call(C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) ~= "table" or (plate.IsForbidden and plate:IsForbidden()) then return end
    local level = LevelOf(unit)
    visible[unit] = {
        key = UnitKey(unit), guid = Call(UnitGUID, unit), enemy = Call(UnitCanAttack, "player", unit),
        plate = plate, text = TextOn(plate), level = level, class = ClassOf(unit),
        guild = GuildOf(unit), faction = FactionOf(unit),
    }
    Note(visible[unit])
    Refresh(unit)
    -- The game may lay its own plate out after our handler ran
    C_Timer.After(0, function() Refresh(unit) end)
end

-- The player under the mouse is asked about like one with a nameplate, and first.
-- True when that player's win rate belongs in the tooltip.
local function Hover()
    local unit = "mouseover"
    local key = Call(UnitIsPlayer, unit) == true and Call(UnitIsUnit, unit, "player") ~= true and UnitKey(unit) or nil
    local info = visible[unit]
    if not key then
        visible[unit] = nil
        return false
    end
    if not (info and info.key == key) then
        info = { key = key, guid = Call(UnitGUID, unit), enemy = Call(UnitCanAttack, "player", unit),
            level = LevelOf(unit), class = ClassOf(unit), guild = GuildOf(unit), faction = FactionOf(unit), hover = true }
        visible[unit] = info
        Note(info)
    end
    return db.enabled and Wanted(info)
end

-- Plates whose event was missed, or whose player had no name yet
local function Scan()
    if visible.mouseover then Hover() end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        local info = visible[unit]
        if not UnitExists(unit) then
            if info then Forget(unit) end
        elseif not (info and info.key) then
            Track(unit)
        end
    end
end

--------------------------------------------------------------------------------------
-- Asking
--------------------------------------------------------------------------------------

local function Diagnose(query, result)
    local side = query.enemy == nil and "unknown" or query.enemy and "enemy" or "friend"
    local id = ("%s %s %s"):format(query.pvp and "bg" or "world", side, query.combat and "combat" or "calm")
    local d = db.diag[id] or {}
    db.diag[id] = d
    d[result] = (d[result] or 0) + 1
end

local function Release()
    pending = nil
    nextQueryAt = GetTime() + QUERY_GAP
    Call(ClearAchievementComparisonUnit)
end

local function Fail(query, why)
    Diagnose(query, why)
    local lateAnswer = why == "silent" and not query.guid
    local f = failed[query.key] or { n = 0 }
    f.n = f.n + 1
    f.at = GetTime() + RETRY[math.min(f.n, #RETRY)]
    failed[query.key] = f
    Release()
    -- Nothing tells two secret answers apart, so a late one gets time to pass by
    if lateAnswer then
        lateSecretUntil = GetTime() + 10
        nextQueryAt = GetTime() + 4
    end
    RefreshAll()
end

local function Store(query)
    -- The plate may have gone, or its token moved to another player, while we waited.
    -- The mouse moves on all the time: its answer is kept, being about who was asked.
    if visible[query.unit] ~= query.info and not query.info.hover then
        Diagnose(query, "gone")
        return Release()
    end
    local row = { at = time(), total = ReadPair(statIDs.total), maps = {} }
    for map, ids in pairs(statIDs.maps) do row.maps[map] = ReadPair(ids) end
    local old = db.players[query.key]
    -- Nobody loses games: an empty answer about a known player is a failed one
    if not row.total and old and old.total then return Fail(query, "empty") end
    Diagnose(query, row.total and "data" or "empty")
    local board = ns.BoardInfo and ns.BoardInfo(query.key)
    row.level = query.info.level or old and old.level
    row.class = query.info.class or board and board.class or old and old.class
    row.spec = board and board.spec or old and old.spec
    if old then
        row.healer, row.trees, row.specAt, row.specPoints = old.healer, old.trees, old.specAt, old.specPoints
    end
    row.faction = query.info.faction or board and (board.side == 0 and "Horde" or "Alliance") or old and old.faction
    row.guild = query.info.guild or old and old.guild
    db.players[query.key] = row
    failed[query.key] = nil
    Release()
    RefreshAll()
end

local function IsStale(row)
    return time() - row.at > (row.total and (CurrentMap() and FRESH_BG or FRESH) or FRESH_EMPTY)
end

-- The visible player most worth asking about: never asked first, then the stalest
local function Pick()
    local best, bestAt
    local hover = visible.mouseover
    if hover and Wanted(hover) then
        local row, f = db.players[hover.key], failed[hover.key]
        if (not row or IsStale(row)) and not (f and f.at > GetTime()) then return "mouseover" end
    end
    for unit, info in pairs(visible) do
        local key = info.key
        local f = key and failed[key]
        if key and Wanted(info) and not (f and f.at > GetTime()) then
            local row = db.players[key]
            local at = row and row.at or (f and 0 or -1)
            if (not row or IsStale(row)) and (not bestAt or at < bestAt) then
                best, bestAt = unit, at
            end
        end
    end
    if best then return best end
    -- Everybody is known: the idle time goes to the oldest result on screen
    for unit, info in pairs(visible) do
        local key = info.key
        local row, f = key and db.players[key], key and failed[key]
        if row and Wanted(info) and not (f and f.at > GetTime()) and time() - row.at > FRESH_IDLE
            and (not bestAt or row.at < bestAt) then
            best, bestAt = unit, row.at
        end
    end
    return best
end

local function ComparisonInUse()
    return AchievementFrameComparison and AchievementFrameComparison:IsShown()
end

local function Ask()
    if pending or not db.enabled or blockedAlways or GetTime() < nextQueryAt then return end
    local combat = InCombatLockdown() and true or false
    if (combat and blockedInCombat) or ComparisonInUse() then return end
    local unit = Pick()
    if not unit or not FindStats() then return end

    local info = visible[unit]
    local _, kind = IsInInstance()
    local query = {
        unit = unit, key = info.key, guid = info.guid, info = info,
        pvp = kind == "pvp", combat = combat, enemy = Call(UnitCanAttack, "player", unit),
    }
    pending = query
    if query.guid then askedGUIDs[query.guid] = true end
    Call(ClearAchievementComparisonUnit)
    local ok = pcall(SetAchievementComparisonUnit, unit)
    if pending ~= query then return end
    if not ok then return Fail(query, "error") end
    C_Timer.After(TIMEOUT, function()
        if pending == query and not query.ready then Fail(query, "silent") end
    end)
end

local function OnReady(guid)
    local query = pending
    if not query or query.ready then return end
    guid = Plain(guid)
    -- A late answer about somebody else must not be taken for this player's
    if guid and query.guid then
        if guid ~= query.guid then return end
    elseif guid then
        if askedGUIDs[guid] then return end
    elseif query.guid and GetTime() < lateSecretUntil then
        return
    end
    query.ready = true
    C_Timer.After(SETTLE, function()
        if pending == query then Store(query) end
    end)
end

local function OnBlocked(addon, what)
    if Plain(addon) ~= "BGWinRate" then return end
    local combat = InCombatLockdown()
    -- Setting a marker is another matter than asking for win rates
    if ns.markingAt and GetTime() - ns.markingAt < 0.3 then
        ns.markingAt = nil
        return ns.TeamMarkBlocked(combat)
    end
    -- So is a callout, or setting its keys: several calls, and the game may tell of each
    if ns.callingAt and GetTime() - ns.callingAt < 0.3 then
        return ns.CalloutBlocked(tostring(Plain(what)))
    end
    -- Said once: the game goes on telling for every call
    local known = combat and blockedInCombat or not combat and blockedAlways
    if combat then blockedInCombat = true else blockedAlways = true end
    db.blocked = { what = tostring(Plain(what)), combat = combat and true or false }
    if not known then
        Say("the game blocked %s%s", tostring(Plain(what)), combat and " in combat" or ", queries are off")
    end
    if pending then Fail(pending, "blocked") end
end

--------------------------------------------------------------------------------------
-- The game's nameplate settings
--------------------------------------------------------------------------------------

local PLATE_CVARS = { "nameplateShowAll", "nameplateShowFriendlyPlayers" }
local ONLY_NAME = "nameplateShowOnlyNameForFriendlyPlayerUnits"

-- true when the plates were switched on; waits for the end of combat
local function PlatesOn()
    if InCombatLockdown() then return false end
    local before = {}
    for _, cvar in ipairs(PLATE_CVARS) do
        before[cvar] = Call(C_CVar.GetCVar, cvar)
        if before[cvar] ~= nil then pcall(C_CVar.SetCVar, cvar, "1") end
    end
    db.platesBefore, db.platesDone = before, true
    Say(L["friendly player nameplates are on. /bgwr plates puts your settings back."])
    return true
end

-- Version 0.1 hid the health bars of friendly players: back to the player's own setting
local function HealthBarsBack()
    local value = db.platesBefore and db.platesBefore[ONLY_NAME]
    if value == nil or InCombatLockdown() then return end
    pcall(C_CVar.SetCVar, ONLY_NAME, value)
    db.platesBefore[ONLY_NAME] = nil
    Say("friendly health bars are back")
end

local function PlatesBack()
    for cvar, value in pairs(db.platesBefore) do pcall(C_CVar.SetCVar, cvar, value) end
    db.platesBefore = nil
    Say("nameplate settings are back to how they were")
end

--------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------

local function Init()
    BGWinRateDB = BGWinRateDB or {}
    db = BGWinRateDB
    if db.enabled == nil then db.enabled = true end
    db.players = db.players or {}
    db.diag = db.diag or {}
    db.texts = db.texts or {}
    db.options = db.options or {}
    opt = db.options
    -- Before 0.7 there was a switch between one shape and plain text
    if opt.badge == false and opt.style == nil then opt.style = "plain" end
    opt.badge = nil
    -- Before 0.14 each of these three had its place, beside the name
    if opt.place == nil and (opt.style == "tag" or opt.style == "plain" or opt.style == "capsule") then opt.place = "nameRight" end
    for key, value in pairs(DEFAULTS) do
        if opt[key] == nil then opt[key] = value end
    end
    for key, row in pairs(db.players) do
        if time() - row.at > (row.total and KEEP or KEEP_EMPTY) then db.players[key] = nil end
    end
    C_Timer.NewTicker(0.25, Ask)
    C_Timer.NewTicker(1, Scan)
    if ns.InitMatch then ns.InitMatch(db, opt) end
    if ns.InitReputation then ns.InitReputation(opt) end
    if ns.InitTalents then ns.InitTalents() end
    if ns.InitMarks then ns.InitMarks(db, opt) end
    if ns.InitCallouts then ns.InitCallouts(opt) end
    for _, kind in ipairs(ns.NodePads or {}) do kind.Init(opt) end
    if not (ns.InitCallouts and ns.NodePads and ns.InitReputation) then
        -- A file that came with an update while the game ran: /reload does not find a new file
        Say("this version brought new files: quit the game and start it again for the quick callouts and the reputation")
    end
    -- The scoreboard, a match's end and teammates tell of healers at any time
    C_Timer.NewTicker(1, function() for _, info in pairs(visible) do Mark(info) end end)
    if ns.InitOptions then ns.InitOptions(opt) end
    -- What is found of texts the game draws as nothing is kept, to be read
    if ns.Theme and ns.Theme.KeepTexts then ns.Theme.KeepTexts(db.texts) end
end

for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT",
    "NAME_PLATE_UNIT_REMOVED", "INSPECT_ACHIEVEMENT_READY", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    frame:RegisterEvent(event)
end

frame:SetScript("OnEvent", function(_, event, arg, arg2)
    if event == "ADDON_LOADED" then
        if arg == "BGWinRate" then Init() end
    elseif not db then
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        Track(arg)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        Forget(arg)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        Hover()
    elseif event == "INSPECT_ACHIEVEMENT_READY" then
        OnReady(arg)
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(failed)
        if ns.EnterWorld then ns.EnterWorld(arg == true or arg2 == true) end
        if InCombatLockdown() then frame:RegisterEvent("PLAYER_REGEN_ENABLED") end
        if not db.platesDone then PlatesOn() end
        HealthBarsBack()
        RefreshAll()
    elseif event == "PLAYER_REGEN_ENABLED" then
        frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if not db.platesDone then PlatesOn() end
        HealthBarsBack()
    else
        OnBlocked(arg, arg2)
    end
end)

function ns.SetEnabled(on)
    db.enabled = on and true or false
    RefreshAll()
end

function ns.IsEnabled() return db.enabled end

function ns.Clear()
    wipe(db.players)
    wipe(db.diag)
    wipe(failed)
    db.blocked = nil
    RefreshAll()
end

-- Players known, of them with games, nameplates shown now
function ns.Counts()
    local known, games, shown = 0, 0, 0
    for _, row in pairs(db.players) do
        known = known + 1
        if row.total and row.total[1] > 0 then games = games + 1 end
    end
    for _, info in pairs(visible) do
        if not info.hover then shown = shown + 1 end
    end
    return known, games, shown
end

-- The player's own games, as another player's are stored: { played, won }. Of one
-- battleground when it is named, else of all of them.
function ns.Own(map)
    if not FindStats() then return nil end
    local ids = statIDs.total
    if map then ids = statIDs.maps[map] end
    if not ids then return nil end
    local played = Number((Call(GetStatistic, ids.played)))
    return played and { played, Number((Call(GetStatistic, ids.won))) or 0 }
end

-- The battleground whose games count where we are, as on the nameplates; nil for all of them
function ns.MapHere() return opt.thisMap and CurrentMap() or nil end

-- A battleground's name in the client's language
function ns.MapName(map)
    local ids = KNOWN_MAPS[map]
    local name = ids and Call(GetRealZoneText, ids[3])
    return type(name) == "string" and name ~= "" and name or map
end

-- The number the game gives the instance of a battleground
function ns.MapID(map)
    return KNOWN_MAPS[map] and KNOWN_MAPS[map][3]
end

-- The same of the number the game gives an instance
function ns.MapNameOf(id)
    for map, ids in pairs(KNOWN_MAPS) do
        if ids[3] == id then return ns.MapName(map) end
    end
    return nil
end

-- The player's own games: of all battlegrounds, then of each, most played first
function ns.OwnGames()
    local total = ns.Own()
    if not total or total[1] < 1 then return {} end
    local list = {}
    for map, ids in pairs(statIDs.maps) do
        local played = Number((Call(GetStatistic, ids.played)))
        if played and played > 0 then
            list[#list + 1] = { name = ns.MapName(map), pair = { played, Number((Call(GetStatistic, ids.won))) or 0 } }
        end
    end
    table.sort(list, function(a, b) return a.pair[1] > b.pair[1] end)
    table.insert(list, 1, { name = L["All"], pair = total })
    return list
end

function ns.Players() return db.players end
ns.Hover = Hover
ns.Visible = visible
-- The icon on every nameplate for a while, to look at it
function ns.TryMark()
    tryMarkUntil = GetTime() + 20
    RefreshAll()
    C_Timer.After(20.1, RefreshAll)
end
function ns.IsHealer(key) return (Heals({ key = key })) end
-- A healer for sure, and whether one who only may be: what the nameplates mark, for the team line
function ns.HealerState(key)
    local sure, maybe = Heals({ key = key })
    return sure, maybe and opt.healerMaybe or false
end
function ns.EnemyHealer(info) return Hostile(info) and (Heals(info)) end
function ns.Asking() return pending ~= nil end
function ns.RateFor(key) return TextFor(key) end

-- Players on screen still to be asked about
function ns.Waiting()
    local n = 0
    for _, info in pairs(visible) do
        if info.key and Wanted(info) and not db.players[info.key] and not failed[info.key] then n = n + 1 end
    end
    return n
end

function ns.Blocked() return blockedAlways end

-- Why the game has told nothing of a player yet, for the list of a team. enemy: whether
-- they are of the other team, nil when that is not known.
--   "off"      the settings leave them out
--   "silent"   the game was asked and did not answer, or blocked the queries
--   "waiting"  near, and in the queue
--   "far"      not near: only a player with a nameplate on the screen, or under the
--              mouse, can be asked about
function ns.Unasked(key, enemy)
    local near, wanted = false, false
    for _, info in pairs(visible) do
        if info.key == key then near, wanted = true, wanted or Wanted(info) end
    end
    if not near then wanted = Wanted({ enemy = enemy }) end
    if not wanted then return "off" end
    if blockedAlways or failed[key] then return "silent" end
    return near and "waiting" or "far"
end

ns.PairColor, ns.LOW_GAMES, ns.STYLES, ns.PLACES = PairColor, LOW_GAMES, STYLES, PLACES
ns.Tag, ns.HideTag, ns.PlaceTag = Tag, HideText, Place

function ns.TagGames(text) return tags[text].games end

-- Draws a pair of { played, won } as it would be on a nameplate
function ns.DrawTag(text, pair) Draw(text, Split(pair, "")) end
ns.RefreshAll, ns.Colored, ns.ColorOf, ns.COLORS, ns.DEFAULTS = RefreshAll, Colored, ColorOf, COLORS, DEFAULTS
ns.Say, ns.Call, ns.Plain, ns.UnitKey = Say, Call, Plain, UnitKey

SLASH_BGWINRATE1 = "/bgwr"
SlashCmdList.BGWINRATE = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "toggle" then
        ns.SetEnabled(not db.enabled)
        if ns.SyncOptions then ns.SyncOptions() end
        return Say(db.enabled and "on" or "off")
    elseif msg == "options" then
        if ns.ToggleOptions then ns.ToggleOptions() end
        return
    elseif msg == "plates" then
        if InCombatLockdown() then return Say(L["not in combat"]) end
        if db.platesBefore then PlatesBack() else PlatesOn() end
        return
    elseif msg == "heal" then
        return ns.MarkUnit()
    elseif msg == "mark" then
        ns.TryMark()
        return Say("the healer icon is on every nameplate for 20 seconds")
    elseif msg == "meter" then
        return ns.Meter()
    elseif msg == "board" then
        return ns.Board()
    elseif msg == "flag" then
        return ns.Flag()
    elseif msg == "say" or msg == "say test" then
        if not ns.CalloutStatus then return Say("the callouts are not loaded: quit the game and start it again") end
        if msg == "say" then
            ns.CalloutStatus()
            for _, kind in ipairs(ns.NodePads or {}) do kind.Status() end
            return
        end
        ns.TestCallouts(not ns.TestingCallouts())
        return Say(ns.TestingCallouts() and "the callout pad is on the screen to be tried: nothing is sent. /bgwr say test again takes it off"
            or "the callout pad is off the screen again")
    elseif msg:match("^say test %a+$") then
        -- The pad of another battleground, by its word: ab for Arathi Basin, di for Darkspear Islands
        local word = msg:match("%a+$")
        if not ns.NodePads then return Say("the callouts of that battleground are not loaded: quit the game and start it again") end
        for _, kind in ipairs(ns.NodePads) do
            if kind.word == word then
                kind.Test(not kind.Testing())
                return Say(kind.Testing() and "the callout pad of %s is on the screen to be tried: nothing is sent. /bgwr say test %s again takes it off"
                    or "the callout pad of %s is off the screen again", kind.map, word)
            end
        end
        return Say("no pad is called %s: /bgwr say test ab is that of Arathi Basin, di that of Darkspear Islands", word)
    elseif msg == "rep" then
        if not ns.RepTell then return Say("the reputation is not loaded: quit the game and start it again") end
        return ns.RepTell()
    elseif msg == "texts" or msg:match("^texts %a+$") then
        if not (ns.Theme and ns.Theme.TellTexts) then return Say("the look is not loaded") end
        return ns.Theme.TellTexts(msg:match("^texts (%a+)$"))
    elseif msg == "clear" then
        ns.Clear()
        return Say("cleared")
    end
    local known, _, shown = ns.Counts()
    Say("%s, %d player nameplates, %d players known, statistics %s, battleground %s",
        db.enabled and "on" or "off", shown, known, FindStats() and "found" or "NOT FOUND", CurrentMap() or "none")
    for id, d in pairs(db.diag) do
        local parts = {}
        for result, n in pairs(d) do parts[#parts + 1] = result .. " " .. n end
        Say("  %s: %s", id, table.concat(parts, ", "))
    end
    local cvars = {}
    for _, cvar in ipairs({ PLATE_CVARS[1], PLATE_CVARS[2], ONLY_NAME }) do
        cvars[#cvars + 1] = cvar .. "=" .. tostring(Call(C_CVar.GetCVar, cvar))
    end
    Say("  %s", table.concat(cvars, ", "))
    if db.blocked then Say("  blocked: %s, in combat %s", db.blocked.what, tostring(db.blocked.combat)) end
end
