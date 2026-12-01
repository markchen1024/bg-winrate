-- The battleground we are in: both teams compared, and who was met before.
--
-- The scoreboard's names and factions (0 Horde, 1 Alliance) are never secret, so the
-- whole roster of both teams is known during play, not only the players in sight.
--
-- db.met[key] = { name, at, match, with = { games, won, lost }, vs = { games, won, lost } }
-- "won" and "lost" are the player's own results. A game left early counts as neither.

local _, ns = ...
local L = ns.L

local MIN_COUNTED = 5           -- players a team needs for a match to be logged
local MIN_GAMES = 5            -- players with fewer games are left out of a team's rate
local KEEP_MET = 365 * 86400
local READ_EVERY, ASK_EVERY = 2, 10   -- seconds
local ANNOUNCE_AFTER = 20      -- seconds in the battleground
local NAMES_IN_CHAT = 5

local db, opt
local roster = {}              -- [key] = { name, side } of the last scoreboard read
local ownKey, ownSide
local readAt, askedAt = 0, 0
local hud

local function InBattleground()
    local _, kind = IsInInstance()
    return kind == "pvp"
end

local function MatchOver()
    local state = C_PvP and ns.Call(C_PvP.GetActiveMatchState)
    local states = Enum and Enum.PvPMatchState
    return states ~= nil and (state == states.Complete or state == states.PostRound)
end

--------------------------------------------------------------------------------------
-- Scoreboard
--------------------------------------------------------------------------------------

local function Field(row, key)
    local ok, value = pcall(function() return row[key] end)
    return ok and ns.Plain(value) or nil
end

local function BoardOpen()
    for _, name in ipairs({ "PVPMatchScoreboard", "PVPMatchResults", "WorldStateScoreFrame" }) do
        local frame = _G[name]
        if frame and frame:IsShown() then return true end
    end
    return false
end

-- false when the scoreboard has no rows (it empties soon after the end)
local function ReadBoard()
    local count = ns.Call(GetNumBattlefieldScores)
    if type(count) ~= "number" or count == 0 or not (C_PvP and C_PvP.GetScoreInfo) then return false end
    local read, side = {}, nil
    for i = 1, count do
        local row = ns.Call(C_PvP.GetScoreInfo, i)
        if type(row) == "table" then
            local name, faction = Field(row, "name"), Field(row, "faction")
            if type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT and (faction == 0 or faction == 1) then
                name = name:match("^([^%-]+)") or name     -- without a realm
                local key = name:lower()
                read[key] = { name = name, side = faction }
                if key == ownKey then side = faction end
            end
        end
    end
    if not next(read) then return false end
    -- The scoreboard window can be set to one faction, and then the game hands out only
    -- that one. The other team stays as it was last read, and the filter is taken off
    -- as soon as the window is closed.
    local seen = {}
    for _, player in pairs(read) do seen[player.side] = true end
    if not (seen[0] and seen[1]) then
        for key, player in pairs(roster) do
            if not seen[player.side] then read[key] = read[key] or player end
        end
        if not BoardOpen() and SetBattlefieldScoreFaction then
            ns.Call(SetBattlefieldScoreFaction, -1)
            ns.Call(RequestBattlefieldScoreData)
        end
    end
    roster = read
    if side then
        ownSide = side
    elseif ownSide == nil then
        local faction = ns.Call(UnitFactionGroup, "player")
        ownSide = faction == "Horde" and 0 or faction == "Alliance" and 1 or nil
    end
    return true
end

--------------------------------------------------------------------------------------
-- Players met
--------------------------------------------------------------------------------------

-- Games before the one being played
local function Before(record, kind)
    local pair = record[kind]
    local now = db.match and record.match == db.match.id and record.side == kind and 1 or 0
    return pair[1] - now, pair[2], pair[3]
end

-- Counts everybody on the scoreboard once a match
local function Meet()
    if not db.match or db.match.done or db.match.skip or ownSide == nil then return end
    for key, player in pairs(roster) do
        if key ~= ownKey then
            local record = db.met[key] or { with = { 0, 0, 0 }, vs = { 0, 0, 0 } }
            db.met[key] = record
            record.name, record.at = player.name, time()
            if record.match ~= db.match.id then
                record.match = db.match.id
                record.side = player.side == ownSide and "with" or "vs"
                record[record.side][1] = record[record.side][1] + 1
            end
        end
    end
end

local function Announce()
    if not opt.metChat or ownSide == nil then return end
    for _, kind in ipairs({ "with", "vs" }) do
        local list = {}
        for key in pairs(roster) do
            local record = db.met[key]
            if key ~= ownKey and record and record.match == db.match.id and record.side == kind then
                local with, withWon = Before(record, "with")
                local vs, vsWon = Before(record, "vs")
                if with + vs > 0 then
                    list[#list + 1] = { n = with + vs, text = (L["%s (with %d won %d, against %d won %d)"]):format(
                        record.name, with, withWon, vs, vsWon) }
                end
            end
        end
        table.sort(list, function(a, b)
            if a.n ~= b.n then return a.n > b.n end
            return a.text < b.text
        end)
        if #list > 0 then
            local names = {}
            for i = 1, math.min(#list, NAMES_IN_CHAT) do names[i] = list[i].text end
            local more = #list - #names
            ns.Say(kind == "with" and L["%d allies met before: %s%s"] or L["%d enemies met before: %s%s"], #list,
                table.concat(names, "; "), more > 0 and (L[" and %d more"]):format(more) or "")
        end
    end
end

local function Complete(winner)
    if not db.match or db.match.done then return end
    ReadBoard()
    Meet()
    winner = ns.Plain(winner)
    if winner ~= 0 and winner ~= 1 then winner = C_PvP and ns.Call(C_PvP.GetActiveMatchWinner) end
    if ownSide ~= nil and (winner == 0 or winner == 1) then
        local slot = winner == ownSide and 2 or 3
        for key in pairs(roster) do
            local record = db.met[key]
            if record and record.match == db.match.id and not db.match.skip then
                record[record.side][slot] = record[record.side][slot] + 1
            end
        end
    end
    if ownSide ~= nil and (winner == 0 or winner == 1) then ns.LogMatch(winner == ownSide) end
    db.match.done = true
end

--------------------------------------------------------------------------------------
-- Team comparison
--------------------------------------------------------------------------------------

-- The average win rate of a team over all battlegrounds, every counted player the same
local function TeamRate(side)
    local sum, counted, players = 0, 0, 0
    for key, player in pairs(roster) do
        if player.side == side then
            players = players + 1
            local row = db.players[key]
            local pair = key == ownKey and ns.Own() or row and row.total
            -- A player whose level was never seen is counted
            local level = key == ownKey and ns.Call(UnitLevel, "player") or row and row.level
            local low = type(level) == "number" and level < opt.minLevel
            if pair and pair[1] >= MIN_GAMES and not low then
                sum = sum + pair[2] / pair[1] * 100
                counted = counted + 1
            end
        end
    end
    return counted > 0 and sum / counted or nil, counted, players
end

-- Keeps what the team line said and how the match ended, to tell what the line is worth
function ns.LogMatch(won)
    local own, ownCounted = TeamRate(ownSide)
    local other, otherCounted = TeamRate(1 - ownSide)
    if not (own and other) or ownCounted < MIN_COUNTED or otherCounted < MIN_COUNTED then return end
    db.log = db.log or {}
    table.insert(db.log, { at = time(), map = db.match.map, own = own, other = other, won = won })
    while #db.log > 300 do table.remove(db.log, 1) end
end

-- In how many of the logged matches the team with the higher rate won, and of how many
function ns.Accuracy()
    local right, all = 0, 0
    for _, match in ipairs(db.log or {}) do
        if match.own ~= match.other then
            all = all + 1
            if (match.own > match.other) == match.won then right = right + 1 end
        end
    end
    return right, all
end

local function PlaceHUD()
    local at = db.teamsAt or { "TOP", 0, -110 }
    hud:ClearAllPoints()
    hud:SetPoint(at[1], UIParent, at[1], at[2], at[3])
end

function ns.ResetTeams()
    db.teamsAt = nil
    if hud then PlaceHUD() end
end

local function BuildHUD()
    hud = ns.Theme.TeamLine("BGWinRateTeams", UIParent)
    hud:SetFrameStrata("MEDIUM")
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForDrag("LeftButton")
    PlaceHUD()
    hud:SetScript("OnDragStart", hud.StartMoving)
    hud:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        db.teamsAt = { point, x, y }
        -- Our own saved place, not the game's layout cache
        self:SetUserPlaced(false)
        PlaceHUD()
    end)
    hud:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("BG WinRate", 1, 1, 1)
        GameTooltip:AddLine(L["Average win rate of each team, over all battlegrounds."], 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine((L["Counted are the players known, with %d games or more."])
            :format(MIN_GAMES), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(L["Drag to move"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    hud:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.UpdateTeams()
    local show = opt.teams and ns.IsEnabled() and db.match ~= nil and InBattleground() and next(roster) ~= nil
    if not show then
        if hud then hud:Hide() end
        return
    end
    if not hud then BuildHUD() end
    -- The player's own team first
    local first = ownSide or 0
    hud.Show2(first, { [0] = { TeamRate(0) }, [1] = { TeamRate(1) } })
    hud:Show()
end

--------------------------------------------------------------------------------------
-- Tooltip
--------------------------------------------------------------------------------------

local function TooltipLine(record, kind, label)
    local games, won, lost = Before(record, kind)
    if games < 1 then return end
    GameTooltip:AddLine((L["%s: %d (won %d, lost %d)"]):format(label, games, won, lost), 0.6, 0.85, 1)
end

-- The win rate as on a nameplate, in one coloured text
local function RateText(key)
    local rate, games, color = ns.RateFor(key)
    if rate == "" then return nil end
    if color then rate = ("|c%s%s|r"):format(color, rate) end
    return games ~= "" and ("%s |cffa8a29a%s|r"):format(rate, games) or rate
end

local tipKey, tipLine          -- the player whose win rate the tooltip shows, and in which line

-- The answer may come while the tooltip is up
function ns.RefreshTooltip()
    if not tipKey then return end
    if not GameTooltip:IsShown() or ns.UnitKey("mouseover") ~= tipKey then
        tipKey = nil
        return
    end
    local line, text = _G["GameTooltipTextRight" .. tipLine], RateText(tipKey)
    if line and text then line:SetText(text) end
end

local function OnUnitTooltip(tooltip)
    if tooltip ~= GameTooltip then return end
    if ns.Call(UnitIsPlayer, "mouseover") ~= true then return end
    local key = ns.UnitKey("mouseover")
    tipKey = nil
    if key and opt.tooltip and ns.Hover() then
        local text = RateText(key)
        if text then
            GameTooltip:AddDoubleLine(L["Win rate"], text, 1, 0.82, 0)
            tipKey, tipLine = key, GameTooltip:NumLines()
        end
    end
    local record = opt.metTooltip and key and db.met[key]
    if not record then return end
    TooltipLine(record, "with", L["Battlegrounds together"])
    TooltipLine(record, "vs", L["Battlegrounds against"])
end

--------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------

local function Tick()
    if not db.match or not InBattleground() then return end
    local now = GetTime()
    if now - askedAt >= ASK_EVERY and not db.match.done then
        askedAt = now
        ns.Call(RequestBattlefieldScoreData)
    end
    if now - readAt >= READ_EVERY then
        readAt = now
        if ReadBoard() then Meet() end
    end
    if not db.match.announced and not db.match.done and next(roster) and time() - db.match.at >= ANNOUNCE_AFTER then
        db.match.announced = true
        Announce()
    end
    ns.UpdateTeams()
end

-- `same`: after a login or a /reload, so still in the match we were in
function ns.EnterWorld(same)
    ownKey = ns.UnitKey("player")
    roster, ownSide = {}, nil
    if not InBattleground() then
        db.match = nil
    else
        local map = ns.Plain((select(8, GetInstanceInfo())))
        if not (same and db.match and db.match.map == map) then
            db.match = nil
            if not MatchOver() then
                db.matches = (db.matches or 0) + 1
                db.match = { id = db.matches, map = map, at = time() }
            end
        end
    end
    ns.UpdateTeams()
end

function ns.MetCount()
    local n = 0
    for _ in pairs(db.met) do n = n + 1 end
    return n
end

function ns.Met(key) return db.met[key] end

function ns.ClearMet()
    wipe(db.met)
    -- Whoever is here now counts again only in the next match
    if db.match then db.match.skip = true end
end

function ns.InitMatch(database, options)
    db, opt = database, options
    db.met = db.met or {}
    for key, record in pairs(db.met) do
        if time() - record.at > KEEP_MET then db.met[key] = nil end
    end
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PVP_MATCH_COMPLETE")
    frame:SetScript("OnEvent", function(_, _, winner) Complete(winner) end)
    C_Timer.NewTicker(1, Tick)
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
    end
end
