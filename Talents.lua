-- BG WinRate: talents
--
-- Forever keeps the three classic talent trees of a class side by side in one modern
-- tree, and names none of them. The scoreboard tells nothing either. So a player is
-- inspected, the talents are read with their place in the tree, the tree is cut in
-- three where the gaps between its columns are widest, and the part with the most
-- points is what the player plays. Its name is ours, in English.
--
-- Inspecting needs the player near and takes a moment, one player at a time. Whatever
-- another addon or the inspect window asks for is read as well.

local _, ns = ...

local TREES = {
    WARRIOR = { "Arms", "Fury", "Protection" },
    PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival" },
    ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" },
    SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" },
    WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Feral Combat", "Restoration" },
}
ns.TREES = TREES

-- The icons the game itself gave these trees
local ICONS = {
    WARRIOR = { "Ability_Rogue_Eviscerate", "Ability_Warrior_InnerRage", "INV_Shield_06" },
    PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
    HUNTER = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
    ROGUE = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
    PRIEST = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
    SHAMAN = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
    MAGE = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
    WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
    DRUID = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}

-- The icon of a player's talents, as a path; nil when they are not known
function ns.SpecIcon(class, spec)
    local names = spec and TREES[class or ""]
    if not names then return nil end
    for i, name in ipairs(names) do
        if name == spec then return "Interface\\Icons\\" .. ICONS[class][i] end
    end
    return nil
end

-- Builds worth knowing of beyond their main tree, told from the points in the three trees.
--   fc  a druid who carries flags: Feral Charge and the speed of the cat (11 points in
--       the second tree) with Nature's Swiftness (21 in the third)
ns.TAGS = {
    fc = { icon = "Interface\\Icons\\INV_BannerPVP_02", label = ns.L["Flag carrier"] },
}
local BUILDS = {
    { tag = "fc", class = "DRUID", least = { 0, 11, 21 } },
}

local HYBRID = 20              -- points in a second tree that make it a build of two

-- `trees` as kept of a player, "0/14/37", as three numbers
local function Split(trees)
    local a, b, c = (trees or ""):match("^(%d+)/(%d+)/(%d+)$")
    return c and { tonumber(a), tonumber(b), tonumber(c) } or nil
end

-- The second tree of a build of two that do different things: protection with
-- retribution, elemental with restoration. Two trees for the same thing, arms with
-- fury, are what most players have, and say nothing.
function ns.SecondOf(class, trees)
    local names, points = TREES[class or ""], Split(trees)
    if not names or not points then return nil end
    local first, second
    for i = 1, 3 do
        if not first or points[i] > points[first] then
            first, second = i, first
        elseif not second or points[i] > points[second] then
            second = i
        end
    end
    if points[second] < HYBRID or not ns.RoleOf then return nil end
    if ns.RoleOf(class, names[first]) == ns.RoleOf(class, names[second]) then return nil end
    return names[second]
end

function ns.TagOf(class, trees)
    local points = Split(trees)
    if not class or not points then return nil end
    for _, build in ipairs(BUILDS) do
        if build.class == class and points[1] >= build.least[1] and points[2] >= build.least[2]
            and points[3] >= build.least[3] then
            return build.tag
        end
    end
    return nil
end

-- An icon of the game, to stand in a text
function ns.IconMark(path, size)
    if not path then return "" end
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t "):format(path, size, size)
end

local GAP = 2                  -- seconds between two requests
local TIMEOUT = 3              -- seconds to wait for an answer
local AGAIN = 120              -- seconds before asking about the same player again after none
local RENEW = 7 * 86400        -- talents older than this are read again
local MIN_POINTS = 5           -- fewer points say nothing
local READ_AT = { 0, 0.3, 1 }  -- the game may fill the talents in a little after its answer

local asked                    -- { key, guid, unit, at }: the request under way
local nextAt = 0
local tried = {}               -- [key] = GetTime() from which to ask again

local function Number(v)
    v = ns.Plain(v)
    return type(v) == "number" and v or nil
end

-- The talents of the inspected player: where each stands, and its points
local function Nodes(configID)
    local config = C_Traits.GetConfigInfo(configID)
    local trees = type(config) == "table" and ns.Plain(config.treeIDs)
    if type(trees) ~= "table" then return nil end
    local nodes, bought = {}, 0
    for _, treeID in ipairs(trees) do
        local ids = C_Traits.GetTreeNodes(treeID)
        if type(ids) == "table" then
            for _, id in ipairs(ids) do
                local info = C_Traits.GetNodeInfo(configID, id)
                if type(info) == "table" then
                    local x, y, most = Number(info.posX), Number(info.posY), Number(info.maxRanks)
                    if x and y and most and most > 0 then
                        local node = { x = x, y = y, most = most, bought = Number(info.ranksPurchased) or 0,
                            active = math.max(Number(info.activeRank) or 0, Number(info.currentRank) or 0) }
                        bought = bought + node.bought
                        nodes[#nodes + 1] = node
                    end
                end
            end
        end
    end
    -- An inspection may give the active ranks only
    for _, node in ipairs(nodes) do
        node.points = math.min(node.most, bought > 0 and node.bought or node.active)
    end
    return nodes
end

-- Hidden talents stand far off the trees and would spoil the cut: the bounds within
-- which the others are
local function Bounds(nodes, field)
    local values = {}
    for i, node in ipairs(nodes) do values[i] = node[field] end
    table.sort(values)
    local n = #values
    local low, mid, high = values[math.max(1, math.ceil(n * 0.25))], values[math.max(1, math.ceil(n * 0.5))],
        values[math.max(1, math.ceil(n * 0.75))]
    if high - low <= 0 then return -math.huge, math.huge end
    return mid - (high - low) * 2.5, mid + (high - low) * 2.5
end

-- The points in each of the three trees, left to right, and their sum
local function Points(nodes)
    local x1, x2 = Bounds(nodes, "x")
    local y1, y2 = Bounds(nodes, "y")
    local kept = {}
    for _, node in ipairs(nodes) do
        if node.x >= x1 and node.x <= x2 and node.y >= y1 and node.y <= y2 then kept[#kept + 1] = node end
    end
    if #kept < 3 then return nil end
    table.sort(kept, function(a, b) return a.x < b.x end)
    local spread = math.max(1, kept[#kept].x - kept[1].x)
    -- The two widest gaps between neighbours are where one tree ends and the next begins
    local first, second
    for i = 2, #kept do
        local gap = kept[i].x - kept[i - 1].x
        if gap > spread * 0.02 then
            if not first or gap > first.gap then
                first, second = { i = i, gap = gap }, first
            elseif not second or gap > second.gap then
                second = { i = i, gap = gap }
            end
        end
    end
    if not second then return nil end
    local a, b = math.min(first.i, second.i), math.max(first.i, second.i)
    local points, total = { 0, 0, 0 }, 0
    for i, node in ipairs(kept) do
        local tree = i < a and 1 or i < b and 2 or 3
        points[tree] = points[tree] + node.points
        total = total + node.points
    end
    return points, total
end
ns.TreePoints = Points

-- Reads the talents of the player just inspected into the row kept of them
local function Read(unit, key)
    local row = ns.Players()[key]
    local _, class = ns.Call(UnitClass, unit)
    class = class or row and row.class
    if not row or not TREES[class] or ns.UnitKey(unit) ~= key then return end
    local config = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
    local ok, nodes = pcall(Nodes, config)
    if not ok or not nodes or #nodes == 0 then return end
    local points, total = Points(nodes)
    if not points or total < MIN_POINTS then return end
    -- A later reading with fewer points comes from an inspection already cleared
    if row.specAt and time() - row.specAt < 3 and (row.specPoints or 0) > total then return end
    local best
    for i = 1, 3 do
        if not best or points[i] > points[best] then best = i end
    end
    row.class = class
    row.spec, row.trees = TREES[class][best], table.concat(points, "/")
    row.specAt, row.specPoints = time(), total
    tried[key] = nil
    if ns.RefreshAll then ns.RefreshAll() end
end

local function WindowOpen()
    return InspectFrame and InspectFrame:IsShown() or false
end

local function Ready(guid)
    guid = ns.Plain(guid)
    local unit, key
    if asked and (asked.guid == nil or asked.guid == guid) then
        unit, key = asked.unit, asked.key
        asked = nil
        nextAt = GetTime() + GAP
    elseif guid then
        -- An inspection somebody else asked for
        for token, info in pairs(ns.Visible) do
            if info.guid == guid and info.key then unit, key = token, info.key end
        end
    end
    if not unit then return end
    for _, delay in ipairs(READ_AT) do
        if delay == 0 then Read(unit, key) else C_Timer.After(delay, function() Read(unit, key) end) end
    end
    C_Timer.After(1.3, function()
        if not asked and not WindowOpen() and not ns.Asking() and not InCombatLockdown() then ns.Call(ClearInspectPlayer) end
    end)
end

-- Whether to ask about this player now
local function Wanted(unit, info)
    local key = info.key
    local row = key and ns.Players()[key]
    if not row or not TREES[row.class or info.class or ""] then return false end
    if row.specAt and time() - row.specAt < RENEW then return false end
    if tried[key] and tried[key] > GetTime() then return false end
    if ns.Call(CanInspect, unit) ~= true then return false end
    return ns.Call(CheckInteractDistance, unit, 1) ~= false
end

local function Ask()
    if asked then
        if GetTime() - asked.at < TIMEOUT then return end
        asked = nil
        nextAt = GetTime() + GAP
    end
    -- In combat the game blocks what tells how far a player is, and says so loudly
    if InCombatLockdown() then return end
    if GetTime() < nextAt or not ns.IsEnabled() or ns.Asking() or WindowOpen() then return end
    local unit = ns.Visible.mouseover and Wanted("mouseover", ns.Visible.mouseover) and "mouseover" or nil
    if not unit then
        for token, info in pairs(ns.Visible) do
            if Wanted(token, info) then
                unit = token
                break
            end
        end
    end
    if not unit then return end
    local info = ns.Visible[unit]
    tried[info.key] = GetTime() + AGAIN
    asked = { key = info.key, guid = info.guid, unit = unit, at = GetTime() }
    if not pcall(NotifyInspect, unit) then asked = nil end
end

-- Called once the saved players are there
function ns.InitTalents()
    if not (C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo and NotifyInspect) then return end
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("INSPECT_READY")
    frame:SetScript("OnEvent", function(_, _, guid) Ready(guid) end)
    C_Timer.NewTicker(0.5, Ask)
end
