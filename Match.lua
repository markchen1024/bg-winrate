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
local MIN_GAMES = ns.MIN_GAMES           -- players with fewer games are left out of a team's rate
local KEEP_MET = 365 * 86400
local READ_EVERY, ASK_EVERY = 2, 10   -- seconds
local ANNOUNCE_AFTER = 20      -- seconds in the battleground
local NAMES_IN_CHAT = 5
local GROUP_MIN = 3            -- players of one guild on a team that make a premade
local OWN_MIN = 2              -- and of our own guild, with us: two are no chance there
local RANK_ICON = 14           -- how large the icon of a PvP rank is in the list of a team

local db, opt
local roster = {}              -- [key] = { name, side, class, spec, rank } of the last scoreboard read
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
local function IsClassName(text, class)
    if not class then return false end
    local male = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    local female = LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[class]
    return text == male or text == female or text:upper():gsub("%s", "") == class
end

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
                -- Class and talents of everybody, enemies too, are on the scoreboard
                local class, spec = Field(row, "classToken"), Field(row, "talentSpec")
                class = type(class) == "string" and class ~= "" and class or nil
                spec = type(spec) == "string" and spec ~= "" and spec or nil
                -- This game has no named talents: the scoreboard repeats the class there
                if spec and IsClassName(spec, class) then spec = nil end
                -- In this game the honor level on the scoreboard is the PvP rank, 1 to 14, and 0
                -- for none. Never secret, and of everybody, however far away
                local rank = Field(row, "honorLevel")
                rank = type(rank) == "number" and rank or nil
                read[key] = { name = name, side = faction, class = class, spec = spec, rank = rank }
                local known = db.players[key]
                if known then
                    known.class, known.spec = class or known.class, spec or known.spec
                    known.faction = faction == 0 and "Horde" or "Alliance"
                end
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

-- Whether a player healed in their last match: from the row kept of them, or, for the
-- many without one, from the record of having met them
local function Healed(key, row)
    if row and row.healer ~= nil then return row.healer end
    local record = db.met[key]
    return record and record.healer
end

-- Counts everybody on the scoreboard once a match
local function Meet()
    if not db.match or db.match.done or db.match.skip or ownSide == nil then return end
    for key, player in pairs(roster) do
        if key ~= ownKey then
            local record = db.met[key] or { with = { 0, 0, 0 }, vs = { 0, 0, 0 } }
            db.met[key] = record
            record.name, record.at = player.name, time()
            record.class = player.class or record.class
            if record.match ~= db.match.id then
                record.match = db.match.id
                record.side = player.side == ownSide and "with" or "vs"
                record[record.side][1] = record[record.side][1] + 1
            end
        end
    end
end

--------------------------------------------------------------------------------------
-- Premades: several players of one guild on one team. The guild is read from a player
-- whenever one is seen, in a battleground or not, and kept.
--------------------------------------------------------------------------------------

local groupsOf = {}            -- [kind] = { at, match, of = { [key] = number of the group }, list = { { guild, names } } }

-- [key] = true: who of our team is of our own guild. Asked of the raid, and not only read
-- from nameplates: a guildmate may not have been near yet.
local function Guildmates()
    local mates = {}
    for i = 1, 40 do
        local unit = "raid" .. i
        if ns.Call(UnitIsInMyGuild, unit) == true then
            local key = ns.UnitKey(unit)
            if key then mates[key] = true end
        end
    end
    return mates
end

local function Groups(kind)
    local cached = groupsOf[kind]
    if cached and cached.match == db.match.id and GetTime() - cached.at < 5 then return cached end
    local own = ownSide
    local guilds, order = {}, {}
    -- Our own guild the game tells at once; we are asked about by nobody
    local mine = kind == "with" and ns.Call(GetGuildInfo, "player") or nil
    if type(mine) ~= "string" or mine == "" then mine = nil end
    local mates = mine and Guildmates() or {}
    for key, player in pairs(roster) do
        local row = db.players[key]
        local guild = row and row.guild
        if key == ownKey or mates[key] then guild = mine end
        if guild and own ~= nil and (player.side == own) == (kind == "with") then
            if not guilds[guild] then
                guilds[guild] = {}
                order[#order + 1] = guild
            end
            table.insert(guilds[guild], key)
        end
    end
    table.sort(order, function(a, b)
        if #guilds[a] ~= #guilds[b] then return #guilds[a] > #guilds[b] end
        return a < b
    end)
    local result = { at = GetTime(), match = db.match.id, of = {}, list = {}, mine = mine }
    for _, guild in ipairs(order) do
        local keys = guilds[guild]
        if #keys >= (guild == mine and OWN_MIN or GROUP_MIN) then
            local names = {}
            for i, key in ipairs(keys) do
                result.of[key] = #result.list + 1
                names[i] = roster[key].name
            end
            table.sort(names)
            result.list[#result.list + 1] = { guild = guild, names = names }
        end
    end
    groupsOf[kind] = result
    return result
end
ns.Groups = Groups

local GROUP_COLORS = { { 255, 209, 0 }, { 80, 200, 255 }, { 255, 120, 200 }, { 160, 255, 120 } }

-- A dot in the colour of the group, to stand after a name
local function GroupMark(n)
    local color = GROUP_COLORS[(n - 1) % #GROUP_COLORS + 1]
    return (" |TInterface\\AddOns\\BGWinRate\\Media\\Circle:8:8:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(unpack(color))
end

-- "With 2 won 1 lost": the wins in green, the losses in red, and none of either in grey
local function Record(label, won, lost)
    local function Tint(text, n, color)
        return ("|cff%s%s|r"):format(n > 0 and color or "6b665f", text:format(n))
    end
    return ("|cffa8a29a%s|r %s %s"):format(label, Tint(L["%d won"], won, "6fcf7a"), Tint(L["%d lost"], lost, "e0705a"))
end

-- The players of one team met before, in chat: a heading, then a line each
local function SayMet(kind)
    local list = {}
    for key, player in pairs(roster) do
        local record = db.met[key]
        if key ~= ownKey and record and record.match == db.match.id and record.side == kind then
            local with, withWon, withLost = Before(record, "with")
            local vs, vsWon, vsLost = Before(record, "vs")
            -- Only the sides played on are named
            local parts = {}
            if with > 0 then parts[#parts + 1] = Record(L["With"], withWon, withLost) end
            if vs > 0 then parts[#parts + 1] = Record(L["Against"], vsWon, vsLost) end
            if #parts > 0 then
                local row = db.players[key]
                local class = player.class or row and row.class
                local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                local name = color and ("|cff%02x%02x%02x%s|r"):format(math.floor(color.r * 255),
                    math.floor(color.g * 255), math.floor(color.b * 255), record.name) or record.name
                list[#list + 1] = { n = with + vs, name = record.name,
                    text = ("   %s%s%s  %s"):format(ns.RoleMark(ns.RoleOf(class, player.spec or row and row.spec, Healed(key, row)), 12),
                        ns.Marks and ns.Marks(class, row) or "",
                        name, table.concat(parts, "  |cff6b665f/|r  ")) }
            end
        end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)
    ns.Say("|cffffd100" .. (kind == "with" and L["Allies met before: %d"] or L["Enemies met before: %d"]) .. "|r", #list)
    for i = 1, math.min(#list, NAMES_IN_CHAT) do print(list[i].text) end
    local more = #list - NAMES_IN_CHAT
    if more > 0 then print("   |cffa8a29a" .. (L[" and %d more"]):format(more):gsub("^%s+", "") .. "|r") end
end

-- Each team is named once, as soon as the scoreboard has it: the enemy team often
-- comes later than our own.
local function Announce()
    if ownSide == nil then return end
    local said = db.match.announced
    if type(said) ~= "table" then
        said = said and { with = true, vs = true } or {}
        db.match.announced = said
    end
    local here = {}
    for _, player in pairs(roster) do here[player.side == ownSide and "with" or "vs"] = true end
    for _, kind in ipairs({ "with", "vs" }) do
        if here[kind] and not said[kind] then
            said[kind] = true
            if opt.metChat then SayMet(kind) end
        end
    end
    -- An enemy premade is told of once for each guild, whenever it shows: guilds are
    -- learned as the players come near
    if here.vs then
        said.guilds = said.guilds or {}
        for _, group in ipairs(Groups("vs").list) do
            if not said.guilds[group.guild] then
                said.guilds[group.guild] = true
                if opt.metChat then
                    ns.Say("|cffff6060" .. L["Likely an enemy premade: %d players of <%s>"] .. "|r  |cffffffff%s|r",
                        #group.names, group.guild, table.concat(group.names, ", "))
                end
            end
        end
    end
end

-- Who healed: with no talents to read, the numbers of a finished match tell the
-- healers from the rest. During a match the game keeps them secret.
local HEALER_ROLE = 4           -- roleAssigned of a healer, where the game assigns roles

-- What the scoreboard lets an addon read, kept to be looked at: db.board.live while a
-- match runs, db.board.done after it. Each field: its type, or "secret".
local function Probe(row)
    local which = db.match and db.match.done and "done" or "live"
    db.board = db.board or {}
    if db.board[which] and db.board[which].match == (db.match and db.match.id) then return end
    local seen = { match = db.match and db.match.id, sort = type(SortBattlefieldScoreData) }
    for _, key in ipairs({ "name", "classToken", "faction", "damageDone", "healingDone", "roleAssigned", "talentSpec", "killingBlows", "honorLevel" }) do
        local ok, value = pcall(function() return row[key] end)
        seen[key] = not ok and "error" or issecretvalue and issecretvalue(value) and "secret" or type(value)
    end
    seen.role = Field(row, "roleAssigned")
    db.board[which] = seen
end

-- Who heals: more healing than damage on the scoreboard, or the role the game gave.
-- While a match runs the game may keep the numbers secret; then only its end tells.
local function ReadHealers()
    local count = ns.Call(GetNumBattlefieldScores)
    if type(count) ~= "number" or not (C_PvP and C_PvP.GetScoreInfo) then return end
    local changed = false
    for i = 1, count do
        local row = ns.Call(C_PvP.GetScoreInfo, i)
        if type(row) == "table" then
            if i == 1 then Probe(row) end
            local name, damage, healing = Field(row, "name"), Field(row, "damageDone"), Field(row, "healingDone")
            local heals
            if Field(row, "roleAssigned") == HEALER_ROLE then
                heals = true
            elseif type(damage) == "number" and type(healing) == "number" and damage + healing > 0 then
                heals = healing > damage
            end
            if type(name) == "string" and heals ~= nil then
                local key = (name:match("^([^%-]+)") or name):lower()
                local known = db.players[key]
                if known then known.healer = heals end
                -- Most enemies have no win rate kept, and so no row: the record of
                -- having met them remembers it as well
                local record = db.met[key]
                if record then
                    changed = changed or record.healer ~= heals
                    record.healer = heals
                end
            end
        end
    end
    if changed and ns.RefreshAll then ns.RefreshAll() end
end

local function Complete(winner)
    if not db.match or db.match.done then return end
    ReadBoard()
    Meet()
    -- The scoreboard of the end takes a few seconds to fill
    ReadHealers()
    C_Timer.After(3, ReadHealers)
    C_Timer.After(10, ReadHealers)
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
    if ownSide ~= nil and (winner == 0 or winner == 1) then
        local entry, id = ns.LogMatch(winner == ownSide), db.match.id
        -- Who healed is told best by the scoreboard of the end, read a little later
        local function Recount()
            if entry and db.match and db.match.id == id and next(roster) then entry.heal = ns.HealerCount() end
        end
        C_Timer.After(4, Recount)
        C_Timer.After(11, Recount)
    end
    db.match.done = true
end

--------------------------------------------------------------------------------------
-- Team comparison
--------------------------------------------------------------------------------------

-- The games of a player that the team line counts: the same as on the nameplates
local function GamesOf(key, row) return ns.GamesOf(row, key == ownKey) end

-- The average win rate of a team, every counted player the same
local function TeamRate(side)
    local sum, counted, players = 0, 0, 0
    for key, player in pairs(roster) do
        if player.side == side then
            players = players + 1
            local row = db.players[key]
            local pair = GamesOf(key, row)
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

-- The average PvP rank of a team: who has none counts as 0. nil when the scoreboard tells
-- of nobody's
local function TeamRank(side)
    if not opt.ranks then return nil end
    local sum, told = 0, 0
    for _, player in pairs(roster) do
        if player.side == side and player.rank then sum, told = sum + player.rank, told + 1 end
    end
    return told > 0 and sum / told or nil
end

-- How a team is made up: the players of each role, and those whose role cannot be told
local function TeamRoles(side)
    -- maybe: who the nameplates mark as one who may heal, counted beside the healers
    local roles = { heal = 0, maybe = 0, tank = 0, melee = 0, ranged = 0, caster = 0, unknown = 0 }
    for key, player in pairs(roster) do
        if player.side == side then
            local row = db.players[key]
            local sure, maybe = false, false
            if ns.HealerState then sure, maybe = ns.HealerState(key) end
            local role = sure and "heal" or maybe and "maybe"
                or ns.RoleOf(player.class or row and row.class, player.spec or row and row.spec, Healed(key, row)) or "unknown"
            roles[role] = roles[role] + 1
        end
    end
    return roles
end

-- { healers of our team, healers of the other }
function ns.HealerCount()
    if ownSide == nil then return nil end
    return { TeamRoles(ownSide).heal, TeamRoles(1 - ownSide).heal }
end

-- Every finished match is kept: when, where, how it ended, what the team line said, the
-- healers of both teams and the largest group of one guild among the enemies.
-- db.log[i] = { at, map, name, won, len, own, other, heal = { ours, theirs }, premade }
-- own and other, the average win rates, are kept only of teams with enough players counted;
-- here = true when they were of that battleground's games, not of all battlegrounds.
function ns.LogMatch(won)
    local seen = {}
    for _, player in pairs(roster) do seen[player.side] = true end
    if not (seen[0] and seen[1]) then return end
    local own, ownCounted = TeamRate(ownSide)
    local other, otherCounted = TeamRate(1 - ownSide)
    if not (own and other) or ownCounted < MIN_COUNTED or otherCounted < MIN_COUNTED then own, other = nil, nil end
    local group = Groups("vs").list[1]
    local name = ns.Plain((GetInstanceInfo()))
    local entry = { at = time(), map = db.match.map, name = type(name) == "string" and name or nil, won = won,
        len = time() - db.match.at, own = own, other = other, here = ns.MapHere() and true or nil, heal = ns.HealerCount(), premade = group and #group.names or nil }
    db.log = db.log or {}
    table.insert(db.log, entry)
    while #db.log > 300 do table.remove(db.log, 1) end
    return entry
end

function ns.Log() return db.log or {} end

-- In how many of the logged matches, or of those given, the team with the higher rate
-- won, and of how many. Only matches whose rates were counted as they are now: of one
-- battleground or of all of them.
function ns.Accuracy(list)
    local right, all = 0, 0
    local here = opt.thisMap and true or false
    for _, match in ipairs(list or db.log or {}) do
        if (match.here or false) == here and match.own and match.other and match.own ~= match.other then
            all = all + 1
            if (match.own > match.other) == match.won then right = right + 1 end
        end
    end
    return right, all
end

--------------------------------------------------------------------------------------
-- Roles: tank, healer, melee, ranged and caster, told from class and talents
--------------------------------------------------------------------------------------

local MEDIA = "Interface\\AddOns\\BGWinRate\\Media\\"
ns.ROLES = {
    tank = { file = "RoleTank", color = { 0.36, 0.61, 0.84 }, label = TANK or "Tank" },
    heal = { file = "RoleHeal", color = { 0.44, 0.81, 0.48 }, label = HEALER or "Healer" },
    melee = { file = "RoleMelee", color = { 0.88, 0.44, 0.35 }, label = MELEE or "Melee" },
    ranged = { file = "RoleRanged", color = { 0.88, 0.69, 0.31 }, label = RANGED or "Ranged" },
    caster = { file = "RoleCaster", color = { 0.69, 0.51, 0.90 }, label = SPELLS or "Spells" },
}
-- Who deals damage does so from afar in these classes: with a bow, or with spells.
-- So do these talents of classes that can do something else too.
local FAR_CLASS = { HUNTER = "ranged", MAGE = "caster", WARLOCK = "caster", EVOKER = "caster" }
local CASTER_SPEC = { [102] = true, [258] = true, [262] = true }     -- Balance, Shadow, Elemental
-- By English name, for a client that tells no roles
local NAMED = {
    ["WARRIOR/Protection"] = "tank", ["PALADIN/Protection"] = "tank", ["DRUID/Guardian"] = "tank",
    ["DEATHKNIGHT/Blood"] = "tank", ["MONK/Brewmaster"] = "tank", ["DEMONHUNTER/Vengeance"] = "tank",
    ["PRIEST/Holy"] = "heal", ["PRIEST/Discipline"] = "heal", ["PALADIN/Holy"] = "heal",
    ["DRUID/Restoration"] = "heal", ["SHAMAN/Restoration"] = "heal", ["MONK/Mistweaver"] = "heal",
    ["EVOKER/Preservation"] = "heal",
    ["PRIEST/Shadow"] = "caster", ["DRUID/Balance"] = "caster", ["SHAMAN/Elemental"] = "caster",
}
local HEALS = { PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true, MONK = true, EVOKER = true }
local roles                    -- [class .. "/" .. name of the talents, as the client writes it] = role

local function ReadRoles()
    roles = {}
    if not (GetNumClasses and GetClassInfo and GetSpecializationInfoForClassID) then return end
    for classID = 1, ns.Call(GetNumClasses) or 0 do
        local _, class = ns.Call(GetClassInfo, classID)
        for i = 1, 5 do
            local ok, id, name, _, _, role = pcall(GetSpecializationInfoForClassID, classID, i)
            if ok and type(class) == "string" and type(name) == "string" and not (issecretvalue and issecretvalue(name)) then
                roles[class .. "/" .. name] = role == "TANK" and "tank" or role == "HEALER" and "heal"
                    or FAR_CLASS[class] or CASTER_SPEC[id] and "caster" or role == "DAMAGER" and "melee" or nil
            end
        end
    end
end

-- The icons of a player's talents and of a special build, to stand in a text
function ns.Marks(class, row)
    if not (row and ns.SpecIcon) then return "" end
    local tag = ns.TagOf(class, row.trees)
    return ns.IconMark(ns.SpecIcon(class, row.spec), 12) .. ns.IconMark(ns.SpecIcon(class, ns.SecondOf(class, row.trees)), 12)
        .. (tag and ns.IconMark(ns.TAGS[tag].icon, 12) or "")
end

-- "tank", "heal", "melee", "ranged" or "caster"; nil when it cannot be told
function ns.RoleOf(class, spec, healer)
    if not class then return nil end
    -- The talents tell best
    if spec then
        if not roles then ReadRoles() end
        local role = NAMED[class .. "/" .. spec] or roles[class .. "/" .. spec]
        if role then return role end
        -- One of the trees we name ourselves that is in no table: it fights, from afar or not
        if ns.TREES and ns.TREES[class] then return FAR_CLASS[class] or "melee" end
    end
    -- Without them, who healed in the last match is a healer
    if HEALS[class] then
        if healer then return "heal" end
        -- Who can heal and does not: a priest casts, a paladin fights; druids and shamans do either
        if healer == false then return class == "PRIEST" and "caster" or class == "PALADIN" and "melee" or nil end
    end
    if FAR_CLASS[class] then return FAR_CLASS[class] end
    if class == "ROGUE" or class == "WARRIOR" then return "melee" end
    return nil
end

-- The icon of a role, to stand in a text
function ns.RoleMark(role, size)
    local info = role and ns.ROLES[role]
    if not info then return "" end
    return ("|T%s%s:%d:%d|t "):format(MEDIA, info.file, size, size)       -- painted in its own colours
end

-- The healer's icon, dimmed: one who only may heal
local function MaybeMark(size)
    return ("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:120:120:120|t "):format(MEDIA, ns.ROLES.heal.file, size, size)
end

-- The width of a text in the tooltip's letters
local measure
local function Width(text)
    if not measure then
        measure = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipText")
        measure:Hide()
    end
    measure:SetText(text)
    local width = measure:GetStringWidth()
    return type(width) == "number" and width or 0
end

-- Nothing, so many pixels wide: a clear corner of the circle
local function Space(width)
    width = math.floor(width + 0.5)
    if width < 1 then return "" end
    return ("|T%sCircle:1:%d:0:0:64:64:0:1:0:1|t"):format(MEDIA, width)
end

-- The icon of a PvP rank, to stand in a text
local function RankIcon(rank)
    return ("|A:%s:%d:%d|a"):format(ns.Theme.RankAtlas(rank), RANK_ICON, RANK_ICON)
end

-- Beside a player the game has told nothing of: why, and where in the list they stand
local UNASKED = {
    waiting = { 3, L["waiting"] }, silent = { 4, L["no answer"] },
    far = { 5, L["not nearby"] }, off = { 6, L["off in settings"] },
}

-- The players of one team for the tooltip of the team line: who is counted, who has
-- too few games, and of whom nothing is known yet, with the reason.
local function TeamList(side)
    local list = {}
    local enemy = nil
    if ownSide ~= nil then enemy = side ~= ownSide end
    for key, player in pairs(roster) do
        if player.side == side then
            local row = db.players[key]
            local pair, all = GamesOf(key, row)
            local level = key == ownKey and ns.Call(UnitLevel, "player") or row and row.level
            local low = type(level) == "number" and level < opt.minLevel
            local entry = { key = key, name = player.name, class = player.class or row and row.class, rank = player.rank or 0 }
            entry.role = ns.RoleOf(entry.class, player.spec or row and row.spec, Healed(key, row))
            -- As the team line counts them, and as the nameplates mark them
            local sure, maybe = false, false
            if ns.HealerState then sure, maybe = ns.HealerState(key) end
            if sure then entry.role = "heal" elseif maybe then entry.role, entry.maybe = nil, true end
            entry.marks = ns.Marks and ns.Marks(entry.class, row) or ""
            if key ~= ownKey and not row then
                entry.why = ns.Unasked(key, enemy)                              -- nothing known yet
                entry.order, entry.text = UNASKED[entry.why][1], "|cff808080" .. UNASKED[entry.why][2] .. "|r"
            elseif not pair or pair[1] == 0 then
                entry.order, entry.text = 2, "|cff808080" .. L["no games"] .. "|r"
            elseif pair[1] < MIN_GAMES or low then
                entry.order, entry.pair, entry.star = 2, pair, all              -- left out
            else
                entry.order, entry.rate, entry.pair, entry.star = 1, pair[2] / pair[1], pair, all
            end
            list[#list + 1] = entry
        end
    end
    -- Rates under rates and games under games: the text is set to the right as one piece,
    -- so the shorter numbers of games and the missing stars are made up for
    local digits, stars, highest = 0, false, 0
    for _, entry in ipairs(list) do
        highest = math.max(highest, entry.rank)
        if entry.pair then
            digits = math.max(digits, #tostring(entry.pair[1]))
            stars = stars or entry.star
        end
    end
    local digit, star = Width("0"), stars and Width("*") or 0
    -- The ranks are a column before the names, with room left for who has none; of a team
    -- of nobody with a rank there is none
    local places = #tostring(highest)
    for _, entry in ipairs(list) do
        if not opt.ranks or highest == 0 then
            entry.badge = ""
        elseif entry.rank == 0 then
            entry.badge = Space(RANK_ICON + places * digit) .. " "
        else
            entry.badge = ("%s%s|cffd8b48c%d|r "):format(RankIcon(entry.rank), Space((places - #tostring(entry.rank)) * digit), entry.rank)
        end
        local pair = entry.pair
        if pair then
            local gap = Space((entry.star and 0 or star) + (opt.games and (digits - #tostring(pair[1])) * digit or 0))
            local mark = entry.star and "*" or ""
            if entry.order == 2 then
                entry.text = ("|cff808080%d%%%s%s%s|r"):format(math.floor(pair[2] / pair[1] * 100 + 0.5), mark, gap,
                    opt.games and " " .. pair[1] or "")
            else
                entry.text = ns.Colored(pair, mark, gap)
            end
        end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.rate ~= b.rate then return (a.rate or 0) > (b.rate or 0) end
        return a.name < b.name
    end)
    return list
end

-- Behind the list: the game's tooltip lets through what lies under it, and under the team
-- line lies the pad of the callouts, whose words would then stand among the names. A ground
-- of the tooltip's own, under its texts and within its border, that goes when the tooltip does.
local ground
local function Ground()
    if not ground then
        ground = GameTooltip:CreateTexture(nil, "BACKGROUND", nil, -8)
        ground:SetColorTexture(0.05, 0.045, 0.04, 1)
        ground:SetPoint("TOPLEFT", 4, -4)
        ground:SetPoint("BOTTOMRIGHT", -4, 4)
        GameTooltip:HookScript("OnHide", function() ground:Hide() end)
    end
    ground:Show()
end

-- The half of the line the mouse is over tells which team is listed
local function TeamTip(self)
    local first = ownSide or 0
    local x = GetCursorPosition() / self:GetEffectiveScale()
    local side = x > (self:GetCenter()) and 1 - first or first
    local list = TeamList(side)
    local counted, asked, far = 0, 0, false
    for _, entry in ipairs(list) do
        if entry.order == 1 then counted = counted + 1 end
        if entry.order < 3 then asked = asked + 1 end
        far = far or entry.why == "far"
    end
    local r, g, b = 1, 0.3, 0.3
    if side == 1 then r, g, b = 0.35, 0.6, 1 end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddDoubleLine(side == 0 and (FACTION_HORDE or "Horde") or (FACTION_ALLIANCE or "Alliance"),
        (L["%d of %d"]):format(asked, #list), r, g, b, 0.8, 0.8, 0.8)
    local rank = TeamRank(side)
    if rank and rank > 0 then
        GameTooltip:AddDoubleLine(L["Average rank"], ("%s %.1f"):format(RankIcon(rank), rank), 0.6, 0.6, 0.6, 0.85, 0.71, 0.55)
    end
    local groups = Groups(side == first and "with" or "vs")
    for _, entry in ipairs(list) do
        local color = entry.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[entry.class]
        local shade = entry.order > 2 and 0.5 or 1
        local group = groups.of[entry.key]
        GameTooltip:AddDoubleLine(entry.badge .. (entry.maybe and MaybeMark(12) or ns.RoleMark(entry.role, 12)) .. entry.marks .. entry.name .. (group and GroupMark(group) or ""), entry.text, (color and color.r or 0.9) * shade,
            (color and color.g or 0.9) * shade, (color and color.b or 0.9) * shade, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    if #groups.list > 0 then
        for i, group in ipairs(groups.list) do
            GameTooltip:AddLine(("<%s>%s  %d"):format(group.guild, GroupMark(i), #group.names), 0.9, 0.9, 0.9)
        end
        local told = groups.mine and L["With a dot: %d or more players of one guild, or %d of your own"]
            or L["With a dot: %d or more players of one guild"]
        GameTooltip:AddLine(told:format(GROUP_MIN, OWN_MIN), 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine((L["Counted are the players known, with %d games or more."])
        :format(MIN_GAMES), 0.6, 0.6, 0.6, true)
    if ns.MapHere() then GameTooltip:AddLine(L["With a star: of all battlegrounds, too few games in this one."], 0.6, 0.6, 0.6, true) end
    if far then
        GameTooltip:AddLine(L["Not nearby: the game answers only about players whose nameplate is on your screen."], 0.6, 0.6, 0.6, true)
    end
    if ns.Blocked() then GameTooltip:AddLine(L["The game blocked the queries. /reload to try again."], 0.89, 0.34, 0.29, true) end
    GameTooltip:AddLine(L["Drag to move"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
    Ground()
    return side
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

-- A square button beside the team line: the player targeted gets a mark, or loses it
local function MarkButton(line, place, texture, crop, title, onClick)
    local T = ns.Theme
    local button = T.Panel(line, nil, 34, 34)
    button:SetPoint("TOPLEFT", line, "TOPRIGHT", 4, -(place - 1) * 38)
    button:EnableMouse(true)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(texture)
    icon:SetSize(22, 22)
    icon:SetPoint("CENTER")
    icon:SetAlpha(0.8)
    if crop then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    button:SetScript("OnEnter", function(self)
        icon:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(L["Target a player, then click. Click again to take the mark off."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        icon:SetAlpha(0.8)
        GameTooltip:Hide()
    end)
    button:SetScript("OnMouseUp", function(_, mouse) if mouse == "LeftButton" then onClick() end end)
    return button
end

-- The two buttons beside a team line, for the sample on the settings page as well
function ns.MarkButtons(line)
    return MarkButton(line, 1, MEDIA .. "RoleHeal", false, L["Healer: mark your target"], function() ns.MarkUnit() end),
        MarkButton(line, 2, "Interface\\Icons\\INV_BannerPVP_02", true, L["Flag carrier: mark your target"], function() ns.MarkCarrier() end)
end

local function BuildHUD()
    hud = ns.Theme.TeamLine("BGWinRateTeams", UIParent)
    hud.healButton, hud.flagButton = ns.MarkButtons(hud)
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
    -- While the mouse is over the line the list follows it from one team to the other,
    -- and is brought up to date once a second
    local shown, since = nil, 0
    hud:SetScript("OnEnter", function(self)
        shown, since = TeamTip(self), 0
        self:SetScript("OnUpdate", function(_, elapsed)
            since = since + elapsed
            local first = ownSide or 0
            local x = GetCursorPosition() / self:GetEffectiveScale()
            local side = x > (self:GetCenter()) and 1 - first or first
            if side ~= shown or since >= 1 then shown, since = TeamTip(self), 0 end
        end)
    end)
    hud:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        GameTooltip:Hide()
    end)
end

-- The team line on the screen, once there was one: the callouts stand under it
function ns.TeamLine() return hud end

function ns.UpdateTeams()
    local show = opt.teams and ns.IsEnabled() and db.match ~= nil and InBattleground() and next(roster) ~= nil
    if not show then
        if hud then hud:Hide() end
        return
    end
    if not hud then BuildHUD() end
    -- The player's own team first
    local first = ownSide or 0
    local data = {}
    for side = 0, 1 do
        local group = Groups(side == first and "with" or "vs").list[1]
        data[side] = { TeamRate(side) }
        data[side].rank = TeamRank(side)
        data[side].roles, data[side].premade = TeamRoles(side), group and #group.names or nil
    end
    hud.Show2(first, data)
    -- A flag is carried in Warsong Gulch only
    hud.healButton:SetShown(opt.markButtons)
    hud.flagButton:SetShown(opt.markButtons and ns.Plain((select(8, GetInstanceInfo()))) == ns.MapID("Warsong Gulch"))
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
        if ReadBoard() then
            Meet()
            ReadHealers()
        end
    end
    if not db.match.done and next(roster) and time() - db.match.at >= ANNOUNCE_AFTER then Announce() end
    ns.UpdateTeams()
end

-- `same`: after a login or a /reload, so still in the match we were in
function ns.EnterWorld(same)
    ownKey = ns.UnitKey("player")
    roster, ownSide = {}, nil
    -- The match we were in is behind us: what it gave in reputation is known now
    local function Left()
        if db.match and ns.RepEnd then ns.RepEnd(db.match) end
        db.match = nil
    end
    if not InBattleground() then
        Left()
    else
        local map = ns.Plain((select(8, GetInstanceInfo())))
        if not (same and db.match and db.match.map == map) then
            Left()
            if not MatchOver() then
                db.matches = (db.matches or 0) + 1
                db.match = { id = db.matches, map = map, at = time() }
                if ns.RepBegin then ns.RepBegin(db.match) end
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
function ns.BoardInfo(key) return roster[key] end
function ns.Roster() return roster end

-- In this match: true for a player of the other team, false for one of ours, nil when
-- the scoreboard does not have them
function ns.Opponent(key)
    local player = roster[key]
    if not player or ownSide == nil then return nil end
    return player.side ~= ownSide
end

function ns.ClearMet()
    wipe(db.met)
    -- Whoever is here now counts again only in the next match
    if db.match then db.match.skip = true end
end

function ns.InitMatch(database, options)
    db, opt = database, options
    db.met = db.met or {}
    -- 0.7.1 kept the class as talents, as the scoreboard gave it
    for _, row in pairs(db.players) do
        if row.spec and IsClassName(row.spec, row.class) then row.spec = nil end
    end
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
