-- A text the game draws as nothing: found, put right where that can be done, and written
-- down for /bgwr texts. The addon's own Theme.lua, against texts that measure as they are
-- told to.
-- From the addon's folder, with Lua 5.1:  lua tests/texts.lua

--------------------------------------------------------------------------------------
-- A game: a clock, and texts that are drawn or not
--------------------------------------------------------------------------------------

local now = 500                 -- seconds the game has run
local clock = 1800000000        -- the time of day
local said                      -- what the addon wrote to the chat
local cure                      -- what puts right a text drawn as nothing: "show", "text", "width", "font", "game" for the game's own font, or nil for nothing
local fight = false             -- are we in a fight?
local through = 1               -- how much of a text its frame lets be seen: 1 all, 0 none
local timers = {}               -- what the addon asked to be done later

local say = print

-- A text. `stuck`: the game draws nothing of it, though its font has the letters. `none`:
-- no font has its letters.
local function Text()
    local text = { text = "", written = 0, fonted = 0, shows = 0, sized = 0, visible = true, stuck = false, none = false,
        alpha = 1, valid = true, loaded = true }
    -- Our font has Latin letters only, the game's has all but those
    local function Has()
        return not text.none and (text.family ~= nil or not (text.file:find("BGWR", 1, true) and text.text:find("[\128-\255]")))
    end
    function text:SetText(new)
        self.text = new or ""
        self.written = self.written + 1
        if cure == "text" and self.text ~= "" then self.stuck = false end
    end
    function text:GetText() return self.text end
    function text:SetFont(file, size, flags)
        self.file, self.size, self.flags = file, size, flags
        self.fonted = self.fonted + 1
        self.family, self.pinned = nil, true       -- one font for all letters, for good
        if cure == "font" or cure == "game" and file == STANDARD_TEXT_FONT then self.stuck = false end
        return true
    end
    function text:GetFont() return self.file, self.size, self.flags end
    -- A font for each alphabet. A text that was ever given one font keeps that: the game
    -- takes no other from a font object any more
    function text:SetFontObject(family)
        if self.pinned then return end
        self.family = family
        self.file, self.size = family[1].file, family[1].height
    end
    function text:SetWidth(width)
        self.room = width
        self.sized = self.sized + 1
        if cure == "width" then self.stuck = false end
    end
    function text:GetUnboundedStringWidth() return Has() and 8 * #self.text or 0 end
    function text:GetStringWidth()
        if self.stuck then return 0 end
        return math.min(self:GetUnboundedStringWidth(), self.room or math.huge)
    end
    function text:GetWidth() return self.room or self:GetStringWidth() end
    function text:GetStringHeight() return self.stuck and 0 or self.size end
    function text:GetNumLines() return self.stuck and 0 or 1 end
    function text:IsTruncated() return self.room ~= nil and self:GetUnboundedStringWidth() > self.room end
    function text:IsVisible() return self.visible end
    function text:Hide() self.visible = false end
    function text:Show()
        self.visible = true
        self.shows = self.shows + 1
        if cure == "show" then self.stuck = false end
    end
    function text:SetTextColor(r, g, b, a) self.ink = { r, g, b, a or 1 } end
    function text:GetTextColor() return unpack(self.ink) end
    function text:GetAlpha() return self.alpha end
    function text:IsRectValid() return self.valid end
    function text:IsObjectLoaded() return self.loaded end
    function text:GetLeft() return 100.04 end
    function text:GetTop() return 400 end
    function text:GetParent() return self.parent end
    function text:SetJustifyH(side) self.side = side end
    function text:GetJustifyH() return self.side end
    return text
end

local parent = { GetEffectiveAlpha = function() return through end }
function parent:CreateFontString()
    local text = Text()
    text.parent = self
    return text
end

STANDARD_TEXT_FONT = "Fonts\\GAME.TTF"
function GetLocale() return "enUS" end
function GetTime() return now end
function time() return clock end
function InCombatLockdown() return fight end
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }

-- So many seconds go by, and what was to be done in them is done, in its order
local function Pass(seconds)
    local goal = now + seconds
    while true do
        local first
        for i, timer in ipairs(timers) do
            if timer.at <= goal and (not first or timer.at < timers[first].at) then first = i end
        end
        if not first then break end
        local timer = table.remove(timers, first)
        now = timer.at
        timer.fn()
    end
    now = goal
end

-- The look of the addon, as after the game was started; and where it keeps what it knows
local function Fresh(keep)
    local ns = {}
    said, cure, fight, through, timers, now = {}, nil, false, 1, {}, 500
    function ns.Call(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, a, b = pcall(fn, ...)
        if ok then return a, b end
    end
    function ns.Say(text, ...) said[#said + 1] = text:format(...) end
    for _, file in ipairs({ "Locales/Locales.lua", "Theme.lua" }) do
        assert(loadfile(file))("BGWinRate", ns)
    end
    local store = {}
    if keep ~= false then ns.Theme.KeepTexts(store) end
    return ns.Theme, store
end

-- A text of the addon's, saying this
local function Written(T, words, strong)
    local text = T.Text(parent, 13, nil, strong)
    text:SetText(words)
    return text
end

local failed, ran = 0, 0
local function test(name, fn)
    ran = ran + 1
    local ok, err = pcall(fn)
    if not ok then
        failed = failed + 1
        say("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end

local function eq(got, want)
    if got ~= want then error(("got %s, wanted %s"):format(tostring(got), tostring(want)), 2) end
end

--------------------------------------------------------------------------------------
-- Looked at: when the window opens, and when a page is turned to
--------------------------------------------------------------------------------------

test("a text our font has no letters for is written in the game's own", function()
    local T, store = Fresh()
    local text = Written(T, "\231\142\169\229\174\182")
    local written = text.written
    T.CheckTexts("open")
    eq(text.file, STANDARD_TEXT_FONT)
    eq(text.size, 13)
    eq(text.written, written)
    eq(#(store.log or {}), 0)
end)

-- The game may measure a text as drawn and draw nothing of it all the same: nothing tells the
-- addon of that. So every text is laid out anew as it comes to the screen, drawn or not.
test("a text that comes to the screen is laid out anew, in all four ways", function()
    local T, store = Fresh()
    local text = Written(T, "Players", true)
    text:SetWidth(75)
    local written, fonted, sized = text.written, text.fonted, text.sized
    local _, blank, _, _, anew = T.CheckTexts("open")
    eq(blank, 0)
    eq(anew, 1)
    eq(text.shows, 1)
    eq(text.visible, true)
    eq(text.written, written + 2)
    eq(text.text, "Players")
    eq(text.sized, sized + 2)
    eq(text.room, 75)
    eq(text.fonted, fonted + 2)
    eq(text.size, 13)
    eq(text.file:find("BGWR-SemiBold.ttf", 1, true) ~= nil, true)
    -- Nothing was found wrong with it: nothing is written down of it
    eq(#(store.log or {}), 0)
    eq(#(store.odd or {}), 0)
end)

-- On an English client neither our font nor the game's own has a Chinese letter
local function AnyLetters(T, words)
    local text = T.Text(parent, 13, nil, true, nil, T.STRONG)
    text:SetText(words)
    return text
end

test("a text that may have any letters has a font for each alphabet, and keeps it when laid out anew", function()
    function CreateFontFamily(_, members) return members end
    local T = Fresh()
    local text = AnyLetters(T, "\231\142\169\229\174\182")
    local family = text.family
    local _, blank, _, _, anew = T.CheckTexts("open")
    local after = text.family
    T.TellTexts()
    Pass(60)
    CreateFontFamily = nil
    eq(family ~= nil, true)
    eq(text.fonted, 0)
    eq(blank, 0)
    eq(anew, 1)
    eq(after, family)
    eq(text.family, family)
end)

test("it is not given the game's one font either, though nothing is drawn of it", function()
    function CreateFontFamily(_, members) return members end
    local T = Fresh()
    local text, stuck = AnyLetters(T, "\231\142\169"), AnyLetters(T, "\231\142\169")
    text.none, stuck.stuck = true, true
    T.CheckTexts("open")
    CreateFontFamily = nil
    eq(text.family ~= nil, true)
    eq(stuck.family ~= nil, true)
end)

test("where the game makes no such fonts, it has the one named", function()
    local T = Fresh()
    local text = AnyLetters(T, "Players")
    eq(text.family, nil)
    eq(text.file, T.STRONG)
    eq(text.size, 13)
end)

test("while it stays on the screen it is left as it is", function()
    local T = Fresh()
    local text = Written(T, "Players")
    T.CheckTexts("open")
    local written, fonted, shows = text.written, text.fonted, text.shows
    for _ = 1, 5 do
        Pass(1)
        local _, _, _, _, anew = T.CheckTexts("window")
        eq(anew, 0)
    end
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(text.shows, shows)
end)

test("a text that was off the screen and comes back to it is laid out anew again", function()
    local T = Fresh()
    local text = Written(T, "Players")
    T.CheckTexts("open")
    -- Another page for a while
    text.visible = false
    for _ = 1, 5 do
        Pass(1)
        T.CheckTexts("window")
    end
    eq(text.shows, 1)
    text.visible = true
    Pass(1)
    T.CheckTexts("window")
    eq(text.shows, 2)
    -- The window shut for a while: nothing is looked at then
    Pass(30)
    T.CheckTexts("open")
    eq(text.shows, 3)
end)

test("a text written in another size while it is on the screen is laid out anew, once", function()
    local T = Fresh()
    local text = Written(T, "Safe")
    T.CheckTexts("pad")
    eq(text.shows, 1)
    T.Font(text, 17, true)
    Pass(1)
    T.CheckTexts("pad")
    eq(text.shows, 2)
    eq(text.size, 17)
    Pass(1)
    T.CheckTexts("pad")
    eq(text.shows, 2)
end)

test("of one frame alone only its texts and those of its buttons are looked at", function()
    local T = Fresh()
    local pad = { GetEffectiveAlpha = function() return 1 end }
    local button = { GetEffectiveAlpha = pad.GetEffectiveAlpha, GetParent = function() return pad end }
    local other, foot, safe = Written(T, "Other"), Written(T, "Foot"), Written(T, "Safe")
    foot.parent, safe.parent = pad, button
    local seen, _, _, _, anew = T.CheckTexts("pad", nil, pad)
    eq(seen, 2)
    eq(anew, 2)
    eq(other.shows, 0)
    eq(foot.shows, 1)
    eq(safe.shows, 1)
end)

test("the texts of a frame can be forgotten: the next look lays them out anew, and no other", function()
    local T = Fresh()
    local pad = { GetEffectiveAlpha = function() return 1 end }
    local other, foot = Written(T, "Other"), Written(T, "Foot")
    foot.parent = pad
    T.CheckTexts("pad")
    T.ForgetTexts(pad)
    Pass(1)
    T.CheckTexts("pad")
    eq(other.shows, 1)
    eq(foot.shows, 2)
end)

test("in a fight a text that comes to the screen waits, and is laid out anew after it", function()
    local T = Fresh()
    local text = Written(T, "Players")
    fight = true
    local written, fonted = text.written, text.fonted
    for _ = 1, 3 do
        Pass(1)
        local _, _, _, _, anew = T.CheckTexts("window")
        eq(anew, 0)
    end
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(text.shows, 0)
    fight = false
    Pass(1)
    T.CheckTexts("window")
    eq(text.shows, 1)
    eq(text.written, written + 2)
end)

test("a text the game will not measure is laid out anew all the same, and counted", function()
    local T, store = Fresh()
    local text = Written(T, "Players")
    function text:GetStringWidth() error("secret") end
    local seen, blank, _, _, anew = T.CheckTexts("open")
    eq(seen, 1)
    eq(blank, 0)
    eq(anew, 1)
    eq(text.shows, 1)
    eq(store.look.unmeasured, 1)
end)

test("what a look found is written down, and how many looks there were: that they are had can be read", function()
    local T, store = Fresh()
    Written(T, "Players")
    Written(T, "Matches").visible = false
    Written(T, "Healers").valid = false
    T.CheckTexts("open")
    eq(store.looks, 1)
    eq(store.anew, 2)
    eq(store.look.where, "open")
    eq(store.look.at, clock)
    eq(store.look.seen, 2)
    eq(store.look.anew, 2)
    eq(store.look.blank, 0)
    eq(store.look.odd, 1)
    eq(store.look.unmeasured, 0)
    Pass(1)
    T.CheckTexts("window")
    eq(store.looks, 2)
    eq(store.anew, 2)
    eq(store.look.where, "window")
    eq(store.look.anew, 0)
end)

test("/bgwr texts is no such look: it writes the texts down as they are, before anything is done to them", function()
    local T, store = Fresh()
    local text = Written(T, "Players")
    local written, fonted = text.written, text.fonted
    T.TellTexts()
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(text.shows, 0)
    eq(store.looks, nil)
    eq(store.look, nil)
end)

test("a text drawn as nothing though its font has the letters is written again", function()
    local T, store = Fresh()
    local text = Written(T, "Healers", true)
    text:SetWidth(75)
    text.stuck = true
    cure = "text"
    T.CheckTexts("open")
    eq(text:GetStringWidth() > 0, true)
    eq(text.text, "Healers")
    eq(text.file:find("BGWR-SemiBold.ttf", 1, true) ~= nil, true)
end)

test("and that is written down: which text, how the game measured it, and what put it right", function()
    local T, store = Fresh()
    local text = Written(T, "Healers", true)
    text:SetWidth(75)
    text.stuck = true
    cure = "text"
    now = 530
    T.CheckTexts("open")
    eq(#store.log, 1)
    local note = store.log[1]
    eq(note.text, "Healers")
    eq(note.cure, "text")
    eq(note.where, "open")
    eq(note.at, clock)
    eq(note.font, "BGWR-SemiBold.ttf")
    eq(note.size, 13)
    eq(note.wide, 0)
    eq(note.full, 56)
    eq(note.room, 75)
    eq(note.lines, 0)
    eq(note.up, 30)
    eq(store.count, 1)
end)

test("a text drawn as nothing is first taken off the screen and put back", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck = true
    cure = "show"
    local written, fonted = text.written, text.fonted
    T.CheckTexts("open")
    eq(text:GetStringWidth() > 0, true)
    eq(text.visible, true)
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(store.log[1].cure, "show")
end)

test("what writing it again does not put right is given its width again", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text:SetWidth(75)
    text.stuck = true
    cure = "width"
    T.CheckTexts("page")
    eq(text:GetStringWidth() > 0, true)
    eq(text.room, 75)
    eq(text.file:find("BGWR", 1, true) ~= nil, true)
    eq(store.log[1].cure, "width")
    eq(store.log[1].where, "page")
end)

test("and what that does not put right its font again", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck = true
    cure = "font"
    T.CheckTexts("open")
    eq(text:GetStringWidth() > 0, true)
    eq(text.file:find("BGWR-Medium.ttf", 1, true) ~= nil, true)
    eq(text.size, 13)
    eq(store.log[1].cure, "font")
end)

test("what nothing puts right is written in the game's own font, and written down as that", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck = true
    T.CheckTexts("open")
    eq(text.file, STANDARD_TEXT_FONT)
    eq(text.text, "Healers")
    eq(store.log[1].cure, "none")
end)

test("what only the game's own font puts right is written down as that", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck = true
    cure = "game"
    local _, blank, cured = T.CheckTexts("open")
    eq(text.file, STANDARD_TEXT_FONT)
    eq(text:GetStringWidth() > 0, true)
    eq(store.log[1].cure, "game")
    eq(blank, 1)
    eq(cured, 1)
end)

test("what is not put right is tried three times, and then left to be", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck = true
    for _ = 1, 5 do T.CheckTexts("window") end
    eq(#store.log, 3)
    local fonted = text.fonted
    T.CheckTexts("window")
    eq(text.fonted, fonted)
end)

test("/bgwr texts counts a text that was left to be", function()
    local T = Fresh()
    Written(T, "Healers").stuck = true
    for _ = 1, 5 do T.CheckTexts("window") end
    T.TellTexts()
    eq(said[1], "texts: 1 on the screen, 1 drawn as nothing, 0 of them put right, 0 odd. Written down: /reload, and they can be read")
end)

test("in a fight nothing is laid out anew: the text waits for its end", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text:SetWidth(75)
    text.stuck = true
    cure = "text"
    fight = true
    local written, fonted, shows = text.written, text.fonted, text.shows
    local _, blank, cured = T.CheckTexts("window")
    eq(blank, 1)
    eq(cured, 0)
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(text.shows, shows)
    eq(text.room, 75)
    eq(#(store.log or {}), 0)
    fight = false
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(text:GetStringWidth() > 0, true)
    eq(#store.log, 1)
end)

test("a text no font has the letters for is given the game's font once, not again and again", function()
    local T = Fresh()
    local text = Written(T, "\231\142\169\229\174\182")
    text.none = true
    T.CheckTexts("open")
    eq(text.file, STANDARD_TEXT_FONT)
    local fonted = text.fonted
    T.CheckTexts("window")
    T.CheckTexts("window")
    eq(text.fonted, fonted)
end)

test("a text that says nothing is left as it is", function()
    local T, store = Fresh()
    local text = Written(T, "")
    text.stuck = true
    local written = text.written
    T.CheckTexts("open")
    eq(text.written, written)
    eq(#(store.log or {}), 0)
end)

test("a text that is not on the screen waits until it is", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    text.stuck, text.visible = true, false
    cure = "text"
    local written, fonted = text.written, text.fonted
    T.CheckTexts("open")
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(#(store.log or {}), 0)
    text.visible = true
    T.CheckTexts("page")
    eq(text:GetStringWidth() > 0, true)
    eq(#store.log, 1)
end)

test("a text that measures as drawn but has no place on the screen is written down at the third look, once", function()
    local T, store = Fresh()
    local text = Written(T, "Players", true)
    text.valid = false
    local written, fonted, shows = text.written, text.fonted, text.shows
    T.CheckTexts("open")
    T.CheckTexts("window")
    eq(#(store.odd or {}), 0)
    local _, blank, cured, odd = T.CheckTexts("window")
    eq(blank, 0)
    eq(cured, 0)
    eq(odd, 1)
    eq(#store.odd, 1)
    local note = store.odd[1]
    eq(note.text, "Players")
    eq(note.odd, "rect")
    eq(note.cure, nil)
    eq(note.valid, false)
    eq(note.wide, 56)
    eq(note.where, "window")
    for _ = 1, 4 do T.CheckTexts("window") end
    eq(#store.odd, 1)
    -- Laid out anew when it came to the screen, as every text is, and not again for being odd
    eq(text.written, written + 2)
    eq(text.fonted, fonted + 2)
    eq(text.shows, shows + 1)
end)

test("so is a text whose font is not loaded", function()
    local T, store = Fresh()
    Written(T, "Players").loaded = false
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(store.odd[1].odd, "unloaded")
    eq(store.odd[1].loaded, false)
end)

test("and a text that is clear as glass: by itself, by its colour, or by its frame", function()
    local T, store = Fresh()
    Written(T, "Players").alpha = 0
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(store.odd[1].odd, "clear")
    eq(store.odd[1].alpha, 0)

    T, store = Fresh()
    Written(T, "Players"):SetTextColor(1, 1, 1, 0)
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(store.odd[1].odd, "clear")
    eq(store.odd[1].ink, "1.00 1.00 1.00 0.00")

    T, store = Fresh()
    Written(T, "Players")
    through = 0
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(store.odd[1].odd, "clear")
    eq(store.odd[1].through, 0)
end)

test("a text that is so for a look or two, and then as it should be, is not written down", function()
    local T, store = Fresh()
    local text = Written(T, "Players")
    text.loaded = false
    T.CheckTexts("open")
    T.CheckTexts("window")
    text.loaded = true
    T.CheckTexts("window")
    text.loaded = false
    T.CheckTexts("window")
    T.CheckTexts("window")
    eq(#(store.odd or {}), 0)
end)

test("nor one that is not on the screen", function()
    local T, store = Fresh()
    local text = Written(T, "Players")
    text.valid, text.visible = false, false
    for _ = 1, 4 do T.CheckTexts("window") end
    eq(#(store.odd or {}), 0)
end)

test("what is odd is kept apart, the last forty of it: it does not drive out what was drawn as nothing", function()
    local T, store = Fresh()
    cure = "text"
    Written(T, "Healers").stuck = true
    for i = 1, 45 do Written(T, "Text " .. i).loaded = false end
    for _ = 1, 3 do T.CheckTexts("window") end
    eq(#store.log, 1)
    eq(store.log[1].text, "Healers")
    eq(store.count, 1)
    eq(#store.odd, 40)
    eq(store.odd[1].text, "Text 6")
    eq(store.odd[40].text, "Text 45")
    eq(store.odds, 45)
end)

test("of what was written down the last forty are kept, and how many there were in all", function()
    local T, store = Fresh()
    cure = "text"
    for i = 1, 45 do Written(T, "Text " .. i).stuck = true end
    T.CheckTexts("open")
    eq(#store.log, 40)
    eq(store.log[1].text, "Text 6")
    eq(store.log[40].text, "Text 45")
    eq(store.count, 45)
end)

test("with nowhere to keep it, it is looked at all the same", function()
    local T = Fresh(false)
    local text = Written(T, "Healers")
    text.stuck = true
    cure = "text"
    T.CheckTexts("open")
    eq(text:GetStringWidth() > 0, true)
end)

--------------------------------------------------------------------------------------
-- /bgwr texts
--------------------------------------------------------------------------------------

test("/bgwr texts tells how many texts are on the screen and how many were drawn as nothing", function()
    local T = Fresh()
    Written(T, "Healers")
    Written(T, "FC help").stuck = true
    Written(T, "Kill EFC").visible = false
    Written(T, "")
    Written(T, "Need D").valid = false
    T.TellTexts()
    eq(said[1], "texts: 3 on the screen, 1 drawn as nothing, 0 of them put right, 1 odd. Written down: /reload, and they can be read")
end)

test("and writes down all that are on the screen, as the game measures them", function()
    local T, store = Fresh()
    Written(T, "Healers", true):SetWidth(75)
    Written(T, "Kill EFC").visible = false
    Written(T, "")
    T.TellTexts()
    eq(store.dumpAt, clock)
    eq(#store.dump, 1)
    local row = store.dump[1]
    eq(row.text, "Healers")
    eq(row.font, "BGWR-SemiBold.ttf")
    eq(row.size, 13)
    eq(row.wide, 56)
    eq(row.full, 56)
    eq(row.room, 75)
    eq(row.lines, 1)
    -- And what may keep a text that measures as drawn from being seen
    eq(row.alpha, 1)
    eq(row.through, 1)
    eq(row.ink, "0.95 0.93 0.91 1.00")
    eq(row.valid, true)
    eq(row.loaded, true)
    eq(row.left, 100)
    eq(row.top, 400)
end)

test("a long text is written down by how it begins", function()
    local T, store = Fresh()
    Written(T, ("Both bases, as on the map. "):rep(4))
    T.TellTexts()
    eq(store.dump[1].text, "Both bases, as on the map. Both bases, a")
end)

test("/bgwr texts again writes every text on the screen again", function()
    local T = Fresh()
    local seen, unseen = Written(T, "Healers"), Written(T, "Kill EFC")
    seen.stuck, unseen.visible = true, false
    cure = "text"
    local written = unseen.written
    T.TellTexts("again")
    eq(seen.stuck, false)
    eq(seen.text, "Healers")
    eq(unseen.written, written)
    eq(said[1], "texts: 1 on the screen written again")
end)

test("/bgwr texts font gives every text on the screen its font again, as it was", function()
    local T = Fresh()
    local text = Written(T, "Healers")
    text:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
    text.stuck = true
    cure = "font"
    T.TellTexts("font")
    eq(text.stuck, false)
    eq(text.file, STANDARD_TEXT_FONT)
    eq(text.size, 13)
    eq(text.flags, "OUTLINE")
    eq(said[1], "texts: 1 on the screen given its font again")
end)

test("/bgwr texts width gives every text on the screen that has a width that width again", function()
    local T = Fresh()
    local wide, free = Written(T, "Healers"), Written(T, "Kill EFC")
    wide:SetWidth(75)
    wide.stuck = true
    cure = "width"
    T.TellTexts("width")
    eq(wide.stuck, false)
    eq(wide.room, 75)
    eq(free.room, nil)
    eq(said[1], "texts: 1 on the screen given its width again")
end)

test("/bgwr texts show takes every text on the screen off it and puts it back", function()
    local T = Fresh()
    local seen, unseen = Written(T, "Healers"), Written(T, "Kill EFC")
    seen.stuck, unseen.visible = true, false
    cure = "show"
    T.TellTexts("show")
    eq(seen.stuck, false)
    eq(seen.visible, true)
    eq(seen.shows, 1)
    eq(unseen.visible, false)
    eq(unseen.shows, 0)
    eq(said[1], "texts: 1 on the screen taken off it and put back")
end)

test("in a fight /bgwr texts again lays nothing out anew, and says so", function()
    local T = Fresh()
    local text = Written(T, "Healers")
    fight = true
    local written = text.written
    T.TellTexts("again")
    eq(text.written, written)
    eq(said[1], "texts: nothing is tried in a fight")
end)

--------------------------------------------------------------------------------------
-- /bgwr texts, and then: four tries, one after the other, for the player to watch
--------------------------------------------------------------------------------------

test("after /bgwr texts every text on the screen is laid out anew in four ways, three seconds apart", function()
    local T = Fresh()
    local text, free = Written(T, "Players", true), Written(T, "Matches", true)
    text:SetWidth(75)
    T.TellTexts()
    eq(#said, 2)
    eq(said[2], "texts: four tries follow, 3 seconds apart. Watch the missing text: which try brings it back?")
    local written, fonted = text.written, text.fonted
    Pass(2.9)
    eq(#said, 2)
    eq(text.shows, 0)

    Pass(0.2)
    eq(said[3], "texts, try 1 of 4: 2 on the screen taken off it and put back")
    eq(text.shows, 1)
    eq(text.visible, true)
    eq(text.written, written)

    Pass(3)
    eq(said[4], "texts, try 2 of 4: 2 on the screen written again")
    eq(text.written, written + 2)
    eq(text.text, "Players")
    eq(text.fonted, fonted)

    Pass(3)
    eq(said[5], "texts, try 3 of 4: 1 on the screen given its width again")
    eq(text.room, 75)
    eq(free.room, nil)
    eq(text.fonted, fonted)

    Pass(3)
    eq(said[6], "texts, try 4 of 4: 2 on the screen given its font again")
    eq(text.fonted, fonted + 2)
    eq(text.size, 13)
    eq(said[7], "texts: which try brought it back? Then /reload")
    eq(text.shows, 1)

    Pass(60)
    eq(#said, 7)
end)

test("asked again before the tries are through, they begin anew: one row of them, not two", function()
    local T = Fresh()
    local text = Written(T, "Players")
    T.TellTexts()
    Pass(4)
    eq(text.shows, 1)
    T.TellTexts()
    Pass(60)
    eq(text.shows, 2)
    local tries = 0
    for _, line in ipairs(said) do
        if line:find("^texts, try ") then tries = tries + 1 end
    end
    eq(tries, 5)
end)

test("a word of its own ends the tries as well", function()
    local T = Fresh()
    local text = Written(T, "Players")
    T.TellTexts()
    T.TellTexts("font")
    Pass(60)
    eq(text.shows, 0)
end)

test("in a fight /bgwr texts writes the texts down and tries nothing", function()
    local T, store = Fresh()
    local text = Written(T, "Players")
    fight = true
    T.TellTexts()
    eq(#store.dump, 1)
    eq(said[2], "texts: nothing is tried in a fight. Ask again after it")
    Pass(60)
    eq(#said, 2)
    eq(text.shows, 0)
end)

test("a fight that begins before the tries are through ends them", function()
    local T = Fresh()
    local text = Written(T, "Players")
    T.TellTexts()
    Pass(4)
    local written = text.written
    fight = true
    Pass(60)
    eq(text.written, written)
    eq(said[#said], "texts: a fight began, no more is tried")
    eq(#said, 4)
end)

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
