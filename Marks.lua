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
-- A healer is also told from what they cast, where the game lets the spell be seen:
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

function ns.InitMarks(database, options)
    db, opt = database, options
    db.marks = db.marks or {}
    for key, mark in pairs(db.marks) do
        if type(mark) ~= "table" or time() - (mark.at or 0) > KEEP then db.marks[key] = nil end
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then ns.Call(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    local frame = CreateFrame("Frame")
    db.casts = db.casts or { plain = 0, secret = 0, found = 0 }
    frame:RegisterEvent("CHAT_MSG_ADDON")
    -- An event this client does not know raises
    pcall(frame.RegisterEvent, frame, "UNIT_SPELLCAST_SUCCEEDED")
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then Receive(...) elseif event == "UNIT_SPELLCAST_SUCCEEDED" then Cast(...) end
    end)
    C_Timer.NewTicker(5, Share)
    C_Timer.NewTicker(0.5, TeamMarks)
end

ns.ReceiveMark, ns.ShareMarks, ns.TeamMarks, ns.SeeCast = Receive, Share, TeamMarks, Cast
