-- BG WinRate: marks on healers, shared with the team
--
-- Two things, apart from each other:
--
-- 1. Our own marks. A healer is known by talents, by having healed in the last match,
--    or because somebody said so: /bgwr heal marks the player targeted (or under the
--    mouse) as a healer, or takes the mark off again. What one of us knows is told to
--    the teammates who use this addon, over the game's channel for addons, so that all
--    of them see the same large icon.
-- 2. The game's own markers, the skull and the others, which everybody on the team
--    sees, with or without this addon. Only a leader or an assistant may set them.
--
-- A healer of the match being played is told by the order of the scoreboard (see "Who
-- heals now" below). A healer is also told by the game's own meter, read when a battleground is left (see
-- "Who healed, from the meter" below), and from what they cast, where the game lets the
-- spell be seen:
-- this client has no combat log for addons, so only the casts of players with a
-- nameplate count. A spell only healers have settles it at once; three other healing
-- spells do. db.casts counts how often the spell could be read and how often it was
-- kept secret, to know whether this works at all.
--
-- db.marks[key] = { heal = true/false, at = time(), by = nil for our own, "cast" when
--                   seen healing, else the teammate who told }

local _, ns = ...

local PREFIX = "BGWR"
local KEEP = 30 * 86400        -- a mark older than this is dropped
local LINE = 230               -- bytes of names in one message; the game takes 255
local ICONS = { 8, 7, 6, 5, 4, 3, 2, 1 }     -- skull first, then cross, square, moon ...

local ENOUGH = 3                -- healing spells seen of a player to call them a healer
-- Rank 1 of the classic spells, for their names in the language of the game, and the
-- English names in case this client numbers them otherwise.
local ONLY_HEALERS = {
    [20473] = "Holy Shock", [20216] = "Divine Favor", [18562] = "Swiftmend", [17116] = "Nature's Swiftness",
    [16188] = "Nature's Swiftness", [16190] = "Mana Tide Totem", [724] = "Lightwell", [10060] = "Power Infusion",
}
local HEALING = {
    [2050] = "Lesser Heal", [2054] = "Heal", [2060] = "Greater Heal", [2061] = "Flash Heal", [596] = "Prayer of Healing",
    [139] = "Renew", [635] = "Holy Light", [19750] = "Flash of Light", [331] = "Healing Wave", [8004] = "Lesser Healing Wave",
    [1064] = "Chain Heal", [5185] = "Healing Touch", [8936] = "Regrowth", [774] = "Rejuvenation", [740] = "Tranquility",
}
local weight                   -- [spell name] = what one cast of it counts
local casts = {}               -- [key] = healing seen of this player

local db, opt
local match                    -- id of the match the tables below belong to
local sent = {}                -- [key] = true: the team was told, or told us
local given = {}               -- [key] = the game's marker this player has
local used = {}                -- [marker] = key
local waitCombat = false       -- the game does not let markers be set in combat
local off = false              -- nor at all
local carriers = {}            -- [key] = "Horde" or "Alliance": whose flag they carry, in this match
local SetCarrier, FlagOf       -- defined with the rest about the carriers, used on receiving too
local byRank = {}              -- [key] = true: a healer of this match by the order of the scoreboard

-- true/false and whether the mark is our own; nil without a mark
function ns.MarkOf(key)
    local mark = db and key and db.marks[key]
    if not mark then return nil end
    return mark.heal, mark.by == nil
end

local function SetMark(key, heal, by)
    local mark = db.marks[key]
    if by and mark and mark.by == nil then return end      -- what we said ourselves stays
    db.marks[key] = { heal = heal, at = time(), by = by }
    if ns.RefreshAll then ns.RefreshAll() end
end

local function Channel()
    if not (opt.shareMarks and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return nil end
    if ns.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) == true then return "INSTANCE_CHAT" end
    if ns.Call(IsInRaid) == true then return "RAID" end
    if ns.Call(IsInGroup) == true then return "PARTY" end
    return nil
end

local function Send(text)
    local channel = Channel()
    if not channel then return false end
    ns.Call(C_ChatInfo.SendAddonMessage, PREFIX, text, channel)
    return true
end

-- "H1 ada stone;bob stone": these heal. "H0 ada stone": this one does not after all.
local function Receive(prefix, text, _, sender)
    prefix, text, sender = ns.Plain(prefix), ns.Plain(text), ns.Plain(sender)
    if prefix ~= PREFIX or type(text) ~= "string" or not (db and opt.shareMarks) then return end
    -- "F1 ada stone": this one carries the flag. "F0 ada stone": no more.
    local flag, who = text:match("^F([01]) (.+)$")
    if flag then
        who = who:lower()
        if #who > 60 then return end
        SetCarrier(who, flag == "1" and FlagOf(who) or nil)
        return
    end
    local heal, names = text:match("^H([01]) (.+)$")
    if not heal then return end
    sender = type(sender) == "string" and sender ~= "" and sender or "?"
    for name in names:gmatch("[^;]+") do
        local key = name:lower()
        -- Our own message comes back as well; what we told is known already
        if #key <= 60 and not sent[key] then
            if heal == "1" then
                sent[key] = true
                SetMark(key, true, sender)
            elseif db.marks[key] and db.marks[key].by then
                db.marks[key] = nil
                if ns.RefreshAll then ns.RefreshAll() end
            end
        end
    end
end

local function SpellName(id)
    local name = C_Spell and C_Spell.GetSpellName and ns.Call(C_Spell.GetSpellName, id) or GetSpellInfo and ns.Call(GetSpellInfo, id)
    return type(name) == "string" and name ~= "" and name or nil
end

local function Weights()
    weight = {}
    for list, value in pairs({ [HEALING] = 1, [ONLY_HEALERS] = ENOUGH }) do
        for id, english in pairs(list) do
            weight[english] = value
            local name = SpellName(id)
            if name then weight[name] = value end
        end
    end
end

-- UNIT_SPELLCAST_SUCCEEDED of a player with a nameplate
local function Cast(unit, _, spell)
    if not db or type(unit) ~= "string" or not unit:find("^nameplate") or not ns.InBattleground() then return end
    local seen = db.casts
    if issecretvalue and issecretvalue(spell) or type(spell) ~= "number" then
        seen.secret = seen.secret + 1
        return
    end
    seen.plain = seen.plain + 1
    local info = ns.Visible[unit]
    local key = info and info.key
    if not key then return end
    if not weight then Weights() end
    local value = weight[SpellName(spell) or ""]
    if not value then return end
    casts[key] = (casts[key] or 0) + value
    if casts[key] >= ENOUGH and not ns.IsHealer(key) then
        seen.found = seen.found + 1
        SetMark(key, true, "cast")
    end
end

-- /bgwr heal: the player targeted, or the one under the mouse
function ns.MarkUnit()
    local unit = ns.Call(UnitIsPlayer, "target") == true and "target" or "mouseover"
    local key = ns.Call(UnitIsPlayer, unit) == true and ns.UnitKey(unit) or nil
    if not key then return ns.Say("target a player, or point at one, and try again") end
    local heal = not ns.IsHealer(key)
    SetMark(key, heal, nil)
    sent[key] = heal or nil
    local told = Send((heal and "H1 " or "H0 ") .. key)
    ns.Say("%s: %s%s", key, heal and "marked as a healer" or "not a healer", told and ", the team was told" or "")
end

local function NewMatch()
    local id = db.match and db.match.id or nil
    if id == match then return end
    match = id
    wipe(sent) wipe(given) wipe(used)
    waitCombat = false
    wipe(carriers)
    wipe(byRank)
end

--------------------------------------------------------------------------------------
-- The flag carriers of Warsong Gulch: read from the battleground's news, or marked by hand
--------------------------------------------------------------------------------------
-- The battleground says who took a flag, dropped it, brought it home or brought it back.
-- The words differ by language, the name in them does not: a player named who carries
-- nothing has taken the other side's flag, unless the news is of their own side's flag,
-- which they then brought back; a carrier named again carries no more.

local FLAG_NEWS = 12           -- lines of news kept for /bgwr flag
local OTHER = { Horde = "Alliance", Alliance = "Horde" }

-- Whose flag this player carries: "Horde", "Alliance" or nil
function ns.Carries(key) return carriers[key] end

-- For the callouts: the carrier of the other team, and ours. Each a key, or nil.
function ns.FlagCarriers()
    -- What is known may be of the match before
    if not db or (db.match and db.match.id or nil) ~= match then return nil end
    local own = ns.Call(UnitFactionGroup, "player")
    local theirs, ours
    for key, flag in pairs(carriers) do
        -- The scoreboard knows the teams; without it, who carries our flag is not one of us
        local enemy = ns.Opponent and ns.Opponent(key)
        if enemy == nil then enemy = flag == own end
        if enemy then theirs = key else ours = key end
    end
    return theirs, ours
end

function SetCarrier(key, flag)
    if carriers[key] == flag then return end
    -- A flag is in one pair of hands
    if flag then
        for other, theirs in pairs(carriers) do
            if theirs == flag then carriers[other] = nil end
        end
    end
    carriers[key] = flag
    if ns.RefreshAll then ns.RefreshAll() end
end

-- The side of a player, "Horde" or "Alliance", as far as known
local function SideOf(key)
    local player = ns.Roster and ns.Roster()[key]
    if player and player.side == 0 then return "Horde" elseif player and player.side == 1 then return "Alliance" end
    local own = ns.Call(UnitFactionGroup, "player")
    if not OTHER[own or ""] then return nil end
    local enemy = ns.Opponent and ns.Opponent(key)
    if enemy == nil then return nil end
    return enemy and OTHER[own] or own
end

-- The flag a player marked by hand carries: that of the other side; ours when nothing is known of them
function FlagOf(key)
    local side = SideOf(key)
    return side and OTHER[side] or ns.Call(UnitFactionGroup, "player") or "Horde"
end

local function InGulch()
    if not (ns.InBattleground() and ns.MapID) then return false end
    local _, _, _, _, _, _, _, id = GetInstanceInfo()
    return id == ns.MapID("Warsong Gulch")
end

local function Named(lower, word)
    return type(word) == "string" and word ~= "" and lower:find(word:lower(), 1, true) ~= nil
end

local function FlagNews(text)
    if not db then return end
    local plain = ns.Plain(text)
    local read = type(plain) == "string"
    local news = db.meter.flags or {}
    db.meter.flags = news
    local line = { at = time(), text = read and plain or false }
    table.insert(news, line)
    while #news > FLAG_NEWS do table.remove(news, 1) end
    if not (read and db.enabled and InGulch()) then return end
    NewMatch()
    local lower = plain:lower()
    -- The longest name of the match that stands in the news
    local who
    for key in pairs(ns.Roster and ns.Roster() or {}) do
        if (not who or #key > #who) and lower:find(key, 1, true) then who = key end
    end
    for key in pairs(carriers) do
        if (not who or #key > #who) and lower:find(key, 1, true) then who = key end
    end
    if not who then line.did = "nobody known is named" return end
    if carriers[who] then
        line.did = who .. ": carries no more"
        return SetCarrier(who, nil)
    end
    local side = SideOf(who)
    if not side then line.did = who .. ": side not known" return end
    local own, other = Named(lower, _G["FACTION_" .. side:upper()]), Named(lower, _G["FACTION_" .. OTHER[side]:upper()])
    if lower:find("returned", 1, true) or (own and not other) then
        -- Their own flag is home again: whoever was thought to carry it does not
        line.did = who .. ": brought their flag back"
        for key, flag in pairs(carriers) do
            if flag == side then SetCarrier(key, nil) end
        end
        return
    end
    line.did = who .. ": took the flag of the " .. OTHER[side]
    SetCarrier(who, OTHER[side])
end

-- The button on the team line: the player targeted carries the flag, or does no more
function ns.MarkCarrier()
    local unit = ns.Call(UnitIsPlayer, "target") == true and "target" or "mouseover"
    local key = ns.Call(UnitIsPlayer, unit) == true and ns.UnitKey(unit) or nil
    if not key then return ns.Say("target a player, or point at one, and try again") end
    local on = not carriers[key]
    SetCarrier(key, on and FlagOf(key) or nil)
    local told = Send((on and "F1 " or "F0 ") .. key)
    ns.Say("%s: %s%s", key, on and "marked as the flag carrier" or "no flag carrier", told and ", the team was told" or "")
end

-- /bgwr flag: who carries, and what the battleground said lately
function ns.Flag()
    local count = 0
    for key, flag in pairs(carriers) do
        count = count + 1
        ns.Say("flag: %s carries the flag of the %s", key, flag)
    end
    if count == 0 then ns.Say("flag: nobody is known to carry one") end
    local news = db.meter.flags or {}
    if #news == 0 then return ns.Say("flag: the battleground has said nothing yet") end
    for _, line in ipairs(news) do
        ns.Say("  %s  %s  |cff9a928a%s|r", date("%H:%M:%S", line.at), line.text or "kept secret by the game", line.did or "")
    end
end

-- The healers of the other team that we know of and the team was not told about yet
local function Share()
    if not (db and db.enabled) then return end
    NewMatch()
    if not (match and ns.Roster and Channel()) then return end
    local names, length = {}, 0
    for key in pairs(ns.Roster()) do
        if not sent[key] and ns.Opponent(key) == true and ns.IsHealer(key) then
            if length + #key + 1 > LINE then break end
            names[#names + 1] = key
            length = length + #key + 1
        end
    end
    if #names == 0 then return end
    for _, key in ipairs(names) do sent[key] = true end
    Send("H1 " .. table.concat(names, ";"))
end

-- The game told our addon off right after a marker was set
function ns.TeamMarkBlocked(combat)
    local known = combat and waitCombat or off
    if combat then waitCombat = true else off = true end
    if not known then
        ns.Say(combat and "the game sets no markers in combat: healers get theirs after it" or "the game lets this addon set no markers")
    end
end

-- One marker each tick, for a healer in sight who has none
local function TeamMarks()
    if not (db and db.enabled and opt.teamMark) or off or not ns.InBattleground() then return end
    if ns.Call(IsInGroup) ~= true or not SetRaidTarget then return end
    if ns.Call(UnitIsGroupLeader, "player") ~= true and ns.Call(UnitIsGroupAssistant, "player") ~= true then return end
    if waitCombat and InCombatLockdown() then return end
    NewMatch()
    for unit, info in pairs(ns.Visible) do
        if unit ~= "mouseover" and info.plate and info.key and not given[info.key] and ns.EnemyHealer(info) then
            local has = ns.Call(GetRaidTargetIndex, unit)
            if type(has) == "number" and has >= 1 and has <= 8 then
                given[info.key], used[has] = has, info.key      -- somebody marked this one already
            else
                for _, icon in ipairs(ICONS) do
                    if not used[icon] then
                        given[info.key], used[icon] = icon, info.key
                        ns.markingAt = GetTime()
                        ns.Call(SetRaidTarget, unit, icon)
                        return
                    end
                end
                return                                           -- all eight are out
            end
        end
    end
end

--------------------------------------------------------------------------------------
-- /bgwr meter: what the game's own damage meter tells an addon
--------------------------------------------------------------------------------------
-- Damage meters read C_DamageMeter, the game's own count. Whether it names the healers
-- of the other team in a battleground is not written anywhere, so this looks: once at
-- the command, and from then on each time a fight ends in a battleground. The answers
-- are kept in db.meter.shots, each field as its value or "secret".

local SHOTS = 30               -- kept
local SOURCES = 80             -- of one list
local SOURCE_FIELDS = { "name", "classFilename", "specIconID", "totalAmount", "amountPerSecond", "isLocalPlayer",
    "sourceDisplayType", "factionGroup", "classification" }

local function Secret(value) return issecretvalue and issecretvalue(value) or false end

-- A field of a table that may itself be secret: the value, "secret", or "error";
-- and true when it is one of the latter two
local function Peek(tbl, key)
    local ok, value = pcall(function() return tbl[key] end)
    if not ok then return "error", true end
    if Secret(value) then return "secret", true end
    return value, false
end

local function Told(value)
    local kind = type(value)
    return kind == "string" or kind == "number" or kind == "boolean"
end

-- One list of the meter: { sources = n, list = { { field = value or "secret" } } }, or why not
local function MeterList(session, kind)
    local ok, data = pcall(C_DamageMeter.GetCombatSessionFromType, session, kind)
    if not ok then return { failed = tostring(data) } end
    if Secret(data) then return { failed = "secret" } end
    if type(data) ~= "table" then return { failed = type(data) } end
    local sources = Peek(data, "combatSources")
    if type(sources) ~= "table" then return { failed = "sources " .. tostring(sources) } end
    local shot = { total = Peek(data, "totalAmount"), list = {} }
    local okCount, count = pcall(function() return #sources end)
    if not okCount or type(count) ~= "number" then return { failed = "count" } end
    shot.sources = count
    local roster = ns.Roster and ns.Roster() or {}
    for i = 1, math.min(count, SOURCES) do
        local source, row = Peek(sources, i), {}
        if type(source) == "table" then
            for _, field in ipairs(SOURCE_FIELDS) do
                local value, hidden = Peek(source, field)
                if field == "name" then row.named = not hidden and type(value) == "string" end
                if Told(value) then row[field] = value elseif value ~= nil then row[field] = type(value) end
            end
            -- The GUID itself is of no use here, only whether it is told
            local guid = Peek(source, "sourceGUID")
            row.guid = guid == "secret" and "secret" or type(guid)
            if row.named then
                local key = row.name:lower()
                row.onBoard = roster[key] ~= nil or roster[key:gsub("%-.*$", "")] ~= nil
            end
        else
            row.failed = tostring(source)
        end
        shot.list[i] = row
    end
    return shot
end

local function MeterShot(why)
    local shot = { at = time(), why = why, combat = InCombatLockdown() and true or false,
        battleground = ns.InBattleground() and true or false }
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then
        shot.failed = "no C_DamageMeter"
    else
        if C_DamageMeter.IsDamageMeterAvailable then
            local ok, available, reason = pcall(C_DamageMeter.IsDamageMeterAvailable)
            shot.available = ok and { Secret(available) and "secret" or available, Secret(reason) and "secret" or reason } or "error"
        end
        if C_CombatLog and C_CombatLog.IsCombatLogRestricted then shot.logRestricted = ns.Call(C_CombatLog.IsCombatLogRestricted) end
        local kinds, sessions = Enum and Enum.DamageMeterType or {}, Enum and Enum.DamageMeterSessionType or {}
        shot.healAll = MeterList(sessions.Overall or 0, kinds.HealingDone or 2)
        shot.healNow = MeterList(sessions.Current or 1, kinds.HealingDone or 2)
        shot.damageAll = MeterList(sessions.Overall or 0, kinds.DamageDone or 0)
    end
    local shots = db.meter.shots
    shots[#shots + 1] = shot
    while #shots > SHOTS do table.remove(shots, 1) end
    return shot
end

-- "healing: 14 players, 14 named, 6 enemies, 9 on the scoreboard"
local function MeterLine(label, list)
    if not list then return ("%s: nothing"):format(label) end
    if list.failed then return ("%s: %s"):format(label, list.failed) end
    local named, enemies, onBoard, specs = 0, 0, 0, 0
    for _, row in ipairs(list.list) do
        if row.named then named = named + 1 end
        if row.sourceDisplayType == (Enum and Enum.DamageMeterSourceDisplayType and Enum.DamageMeterSourceDisplayType.Enemy or 2) then enemies = enemies + 1 end
        if row.onBoard then onBoard = onBoard + 1 end
        if type(row.specIconID) == "number" and row.specIconID > 0 then specs = specs + 1 end
    end
    return ("%s: %d players, %d named, %d enemies, %d on the scoreboard, %d with talents shown"):format(label, list.sources or 0, named, enemies, onBoard, specs)
end

--------------------------------------------------------------------------------------
-- Who healed, from the meter
--------------------------------------------------------------------------------------
-- Inside a battleground the meter keeps the names of the other team secret, though not
-- what each of them healed. Outside it names everybody. So when a battleground is left,
-- its numbers are read: who healed more than they hit is a healer, and is known as one
-- the next time they are met.

local ACTIVE = 20000           -- healing and damage together, under which nothing is told of a player
local learnDue, learnTries = false, 0

-- [key] = amount, of the players the meter names; nil when it cannot be read
local function Amounts(kind)
    local sessions = Enum and Enum.DamageMeterSessionType or {}
    local ok, data = pcall(C_DamageMeter.GetCombatSessionFromType, sessions.Overall or 0, kind)
    if not ok or Secret(data) or type(data) ~= "table" then return nil end
    local sources = Peek(data, "combatSources")
    if type(sources) ~= "table" then return nil end
    local okCount, count = pcall(function() return #sources end)
    if not okCount or type(count) ~= "number" then return nil end
    local amounts, named = {}, 0
    for i = 1, count do
        local source = Peek(sources, i)
        if type(source) == "table" then
            local name, hidden = Peek(source, "name")
            local amount, kept = Peek(source, "totalAmount")
            if not hidden and type(name) == "string" and not kept and type(amount) == "number" then
                local key = (name:match("^([^%-]+)") or name):lower()
                amounts[key] = (amounts[key] or 0) + amount
                named = named + 1
            end
        end
    end
    return amounts, named, count
end

-- true when the meter could be read; then how many healers and how many others it told of
local function Learn()
    if not (db and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return false end
    local kinds = Enum and Enum.DamageMeterType or {}
    local healing, named, count = Amounts(kinds.HealingDone or 2)
    local damage = Amounts(kinds.DamageDone or 0)
    -- Names still kept back: not out of the battleground for the game yet
    if not (healing and damage) or count > 0 and named < count / 2 then return false end
    local keys = {}
    for key in pairs(healing) do keys[key] = true end
    for key in pairs(damage) do keys[key] = true end
    local healers, others, changed = 0, 0, false
    for key in pairs(keys) do
        local healed, hit = healing[key] or 0, damage[key] or 0
        local row, record = db.players[key], db.met and db.met[key]
        if healed + hit >= ACTIVE and (row or record) then
            local heals = healed > hit
            if heals then healers = healers + 1 else others = others + 1 end
            if row then
                changed = changed or row.healer ~= heals
                row.healer = heals
            end
            if record then
                changed = changed or record.healer ~= heals
                record.healer = heals
            end
        end
    end
    db.meter.learned = { at = time(), healers = healers, others = others }
    if changed and ns.RefreshAll then ns.RefreshAll() end
    return true, healers, others
end

-- Every few seconds: a battleground left is read once the game lets go of the names
local function LearnTick()
    if not (db and db.enabled) then return end
    if ns.InBattleground() then
        learnDue, learnTries = true, 0
    elseif learnDue and not InCombatLockdown() then
        learnTries = learnTries + 1
        if Learn() or learnTries >= 12 then learnDue = false end
    end
end

--------------------------------------------------------------------------------------
-- /bgwr board: does the scoreboard, put in order, tell who heals?
--------------------------------------------------------------------------------------
-- While a match runs the scoreboard keeps healing and damage secret, but not the names,
-- and the game itself can put it in order by either. If an addon may ask for that, the
-- order tells who heals the most, by name. This asks, and keeps the names in each order
-- beside what the meter tells of the other team, to be compared.

local function BoardNames()
    local count = ns.Call(GetNumBattlefieldScores)
    local list = {}
    for i = 1, type(count) == "number" and count or 0 do
        local row = ns.Call(C_PvP.GetScoreInfo, i)
        if type(row) == "table" then
            local name, class, faction = Peek(row, "name"), Peek(row, "classToken"), Peek(row, "faction")
            list[#list + 1] = { name = Told(name) and name or type(name), class = Told(class) and class or type(class),
                faction = Told(faction) and faction or type(faction), healing = type(Peek(row, "healingDone")) }
        end
    end
    return list
end

-- The same players in the same places?
local function SameOrder(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i].name ~= b[i].name then return false end
    end
    return true
end

function ns.Board()
    if not (C_PvP and C_PvP.GetScoreInfo and ns.InBattleground()) then return ns.Say("board: in a battleground only") end
    local shot = { at = time(), sort = type(SortBattlefieldScoreData), before = BoardNames(), steps = {} }
    db.meter.board = shot
    local kinds = Enum and Enum.DamageMeterType or {}
    local sessions = Enum and Enum.DamageMeterSessionType or {}
    shot.meterHealing = MeterList(sessions.Overall or 0, kinds.HealingDone or 2)
    shot.meterDamage = MeterList(sessions.Overall or 0, kinds.DamageDone or 0)
    if type(SortBattlefieldScoreData) ~= "function" then return ns.Say("board: the game has no way to put it in order") end
    -- One after the other, each read a moment after it was asked for
    local orders = { "healing", "healing", "damage", "damage", "name" }
    local function Step(i)
        local order = orders[i]
        if not order then
            ns.Say("board: %d players; kept, /reload writes it to the saved variables", #shot.before)
            return
        end
        local ok, why = pcall(SortBattlefieldScoreData, order)
        if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
        C_Timer.After(1, function()
            local names = BoardNames()
            local last = shot.steps[#shot.steps]
            shot.steps[i] = { order = order, ok = ok, why = not ok and tostring(why) or nil, names = names }
            ns.Say("  by %s: %s, %s", order, ok and "asked" or "refused", SameOrder(names, last and last.names or shot.before) and "the order stayed" or "the order changed")
            Step(i + 1)
        end)
    end
    Step(1)
end

--------------------------------------------------------------------------------------
-- Who heals now: the scoreboard's names and the meter's numbers, put together
--------------------------------------------------------------------------------------
-- While a match runs, each of the two tells half. The scoreboard names everybody but
-- keeps healing and damage secret; the game puts it in order by either when asked. The
-- meter tells what each player of the other team healed and hit, and of which class
-- they are, but not their names. So, team by team and class by class: the priests of
-- the scoreboard in order of their healing are the priests of the meter in order of
-- theirs. That gives everybody a number for healing and one for damage, and who healed
-- more than they hit is a healer; who did not is none, whatever their class can do.
--
-- The meter counts on from one battleground to the next, which would mix in players
-- long gone, so it is emptied when a match begins (a setting: opt.meterReset). Without
-- that nothing is told here. A class with more players on the meter than on the
-- scoreboard, because somebody left, is not told of either.

local RANK_EVERY = 20          -- seconds between two looks
local RANK_AFTER = 60          -- into the match before the first
local RANK_STEP = 0.7          -- for the game to put the scoreboard in order
local TOLD_FROM = 10000        -- healing and damage together, under which nothing is said of a player
local HEALS_FROM = 5000        -- healing a healer has at the least
local FRESH_MATCH = 120        -- seconds: a match older than this was not begun just now
local ranking, rankedAt = false, 0
-- For the page that tells how a healer is found
ns.HEAL_RULES = { HEALS_FROM, TOLD_FROM, RANK_EVERY }

-- true: heals in this match. false: does not. nil: not told.
function ns.RankHealer(key) return byRank[key] end

-- Emptied once, when the match is new; a match found again after /reload is left alone
local function ResetMeter()
    local now = db.match
    if not (now and opt.meterReset and ns.InBattleground()) or now.meter or now.done then return end
    if time() - (now.at or 0) > FRESH_MATCH then return end
    if not (C_DamageMeter and C_DamageMeter.ResetAllCombatSessions) then return end
    if pcall(C_DamageMeter.ResetAllCombatSessions) then now.meter = true end
end

-- { key, class, faction } of everybody whose name the scoreboard tells, in its order
local function BoardRows()
    local count = ns.Call(GetNumBattlefieldScores)
    local list = {}
    for i = 1, type(count) == "number" and count or 0 do
        local row = ns.Call(C_PvP.GetScoreInfo, i)
        if type(row) == "table" then
            local name, hidden = Peek(row, "name")
            local class, faction = Peek(row, "classToken"), Peek(row, "faction")
            if not hidden and type(name) == "string" and (faction == 0 or faction == 1) then
                list[#list + 1] = { key = (name:match("^([^%-]+)") or name):lower(), class = class, faction = faction }
            end
        end
    end
    return list
end

-- { class, amount, enemy } of the players on the meter, most first; nil when it cannot be read
local function MeterRows(kind)
    local sessions = Enum and Enum.DamageMeterSessionType or {}
    local ok, data = pcall(C_DamageMeter.GetCombatSessionFromType, sessions.Overall or 0, kind)
    if not ok or Secret(data) or type(data) ~= "table" then return nil end
    local sources = Peek(data, "combatSources")
    if type(sources) ~= "table" then return nil end
    local okCount, count = pcall(function() return #sources end)
    if not okCount or type(count) ~= "number" then return nil end
    local enemy = Enum and Enum.DamageMeterSourceDisplayType and Enum.DamageMeterSourceDisplayType.Enemy or 2
    local list = {}
    for i = 1, count do
        local source = Peek(sources, i)
        if type(source) == "table" then
            local class, noClass = Peek(source, "classFilename")
            local amount, noAmount = Peek(source, "totalAmount")
            local display, noDisplay = Peek(source, "sourceDisplayType")
            if noAmount or noDisplay or type(amount) ~= "number" then return nil end
            -- Pets and the like have no class
            if not noClass and type(class) == "string" and class ~= "" then
                list[#list + 1] = { class = class, amount = amount, enemy = display == enemy }
            end
        end
    end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    return list
end

-- [key] = amount for the players of the scoreboard, given in order of that amount, from
-- the meter's rows; a key is left out where the two do not fit
local function Amounts2(board, meter, ownFaction)
    local names, rows = {}, {}
    for _, row in ipairs(board) do
        local group = (row.faction ~= ownFaction and "e" or "o") .. tostring(row.class)
        names[group] = names[group] or {}
        table.insert(names[group], row.key)
    end
    for _, row in ipairs(meter) do
        local group = (row.enemy and "e" or "o") .. row.class
        rows[group] = rows[group] or {}
        table.insert(rows[group], row.amount)
    end
    local amounts = {}
    for group, keys in pairs(names) do
        local list = rows[group] or {}
        -- More on the meter than on the scoreboard: somebody left, and who is who is not known
        if #list <= #keys then
            for i, key in ipairs(keys) do amounts[key] = list[i] or 0 end
        end
    end
    return amounts
end

-- [key] = true or false, from the scoreboard in both orders and the meter's two lists
local function Judge(byHealing, byDamage, healed, hit, ownFaction)
    local healing, damage = Amounts2(byHealing, healed, ownFaction), Amounts2(byDamage, hit, ownFaction)
    local found = {}
    for key, heal in pairs(healing) do
        local dealt = damage[key]
        if dealt and heal + dealt >= TOLD_FROM then found[key] = heal > dealt and heal >= HEALS_FROM end
    end
    return found
end
ns.JudgeBoard = Judge

local function BoardShown()
    for _, name in ipairs({ "PVPMatchScoreboard", "PVPMatchResults", "WorldStateScoreFrame" }) do
        local frame = _G[name]
        if frame and frame:IsShown() then return true end
    end
    return false
end

-- A column asked for the first time comes with the most on top; so first another one,
-- then damage, then healing, which is also how the scoreboard is left.
local function Rank()
    ranking, rankedAt = true, GetTime()
    local id = db.match.id
    local function Still() return db.match and db.match.id == id and ns.InBattleground() end
    local ownFaction = ns.Call(UnitFactionGroup, "player") == "Horde" and 0 or 1
    pcall(SortBattlefieldScoreData, "name")
    C_Timer.After(RANK_STEP, function()
        if not Still() then ranking = false return end
        pcall(SortBattlefieldScoreData, "damage")
        C_Timer.After(RANK_STEP, function()
            if not Still() then ranking = false return end
            local byDamage = BoardRows()
            pcall(SortBattlefieldScoreData, "healing")
            C_Timer.After(RANK_STEP, function()
                ranking = false
                if not Still() then return end
                local kinds = Enum and Enum.DamageMeterType or {}
                local healed, hit = MeterRows(kinds.HealingDone or 2), MeterRows(kinds.DamageDone or 0)
                -- Kept back in a fight: the next look is soon
                if not (healed and hit) then rankedAt = GetTime() - RANK_EVERY + 5 return end
                local found = Judge(BoardRows(), byDamage, healed, hit, ownFaction)
                local changed = false
                for key, heals in pairs(found) do changed = changed or byRank[key] ~= heals end
                for key in pairs(byRank) do changed = changed or found[key] == nil end
                if not changed then return end
                wipe(byRank)
                for key, heals in pairs(found) do byRank[key] = heals end
                if ns.RefreshAll then ns.RefreshAll() end
                if ns.UpdateTeams then ns.UpdateTeams() end
            end)
        end)
    end)
end

local function RankTick()
    if not (db and db.enabled and opt.healerMark) or ranking or type(SortBattlefieldScoreData) ~= "function" then return end
    if not (C_PvP and C_PvP.GetScoreInfo and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and ns.InBattleground()) then return end
    NewMatch()
    ResetMeter()
    local now = db.match
    if not now or now.done or not now.meter then return end
    if time() - (now.at or 0) < RANK_AFTER or GetTime() - rankedAt < RANK_EVERY then return end
    -- Not under the eyes of who reads the scoreboard, and the meter tells nothing in a fight
    if BoardShown() or InCombatLockdown() then return end
    Rank()
end

function ns.Meter()
    db.meter.on = true
    local shot = MeterShot("command")
    if shot.failed then return ns.Say("meter: %s", shot.failed) end
    ns.Say("meter: in combat %s, battleground %s", tostring(shot.combat), tostring(shot.battleground))
    ns.Say("  %s", MeterLine("healing, whole match", shot.healAll))
    ns.Say("  %s", MeterLine("healing, this fight", shot.healNow))
    ns.Say("  %s", MeterLine("damage, whole match", shot.damageAll))
    ns.Say("  kept, and again after each fight in a battleground: /reload writes it to the saved variables")
    if not shot.battleground then
        local read, healers, others = Learn()
        if read then ns.Say("  told of %d healers and %d others", healers, others) else ns.Say("  the names are not told yet") end
    end
end

function ns.InitMarks(database, options)
    db, opt = database, options
    db.marks = db.marks or {}
    for key, mark in pairs(db.marks) do
        if type(mark) ~= "table" or time() - (mark.at or 0) > KEEP then db.marks[key] = nil end
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then ns.Call(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    local frame = CreateFrame("Frame")
    db.casts = db.casts or { plain = 0, secret = 0, found = 0 }
    db.meter = db.meter or { on = false, shots = {} }
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    -- An event this client does not know raises
    pcall(frame.RegisterEvent, frame, "UNIT_SPELLCAST_SUCCEEDED")
    for _, side in ipairs({ "ALLIANCE", "HORDE", "NEUTRAL" }) do pcall(frame.RegisterEvent, frame, "CHAT_MSG_BG_SYSTEM_" .. side) end
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            Receive(...)
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            Cast(...)
        elseif event ~= "PLAYER_REGEN_ENABLED" then
            FlagNews(...)
        elseif db.meter.on and ns.InBattleground() then
            -- Out of the fight: a moment later, when the game has let go of its numbers
            C_Timer.After(1, function() if not InCombatLockdown() then MeterShot("fight over") end end)
        end
    end)
    C_Timer.NewTicker(5, Share)
    C_Timer.NewTicker(0.5, TeamMarks)
    C_Timer.NewTicker(5, LearnTick)
    C_Timer.NewTicker(5, RankTick)
end

ns.ReceiveMark, ns.ShareMarks, ns.TeamMarks, ns.SeeCast = Receive, Share, TeamMarks, Cast
