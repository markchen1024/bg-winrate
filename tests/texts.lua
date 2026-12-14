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
local cure                      -- what puts right a text drawn as nothing: "text", "width", "font", "game" for the game's own font, or nil for nothing

local say = print

-- A text. `stuck`: the game draws nothing of it, though its font has the letters. `none`:
-- no font has its letters.
local function Text()
    local text = { text = "", written = 0, fonted = 0, visible = true, stuck = false, none = false }
    -- Our font has Latin letters only, the game's has all but those
    local function Has()
        return not text.none and not (text.file:find("BGWR", 1, true) and text.text:find("[\128-\255]"))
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
        if cure == "font" or cure == "game" and file == STANDARD_TEXT_FONT then self.stuck = false end
        return true
    end
    function text:GetFont() return self.file, self.size, self.flags end
    function text:SetWidth(width)
        self.room = width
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
    function text:SetTextColor() end
    function text:SetJustifyH() end
    return text
end

local parent = { CreateFontString = function() return Text() end }

STANDARD_TEXT_FONT = "Fonts\\GAME.TTF"
function GetLocale() return "enUS" end
function GetTime() return now end
function time() return clock end

-- The look of the addon, as after the game was started; and where it keeps what it knows
local function Fresh(keep)
    local ns = {}
    said, cure = {}, nil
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

test("a text that is drawn is left as it is", function()
    local T, store = Fresh()
    local text = Written(T, "Healers")
    local written, fonted = text.written, text.fonted
    T.CheckTexts("open")
    eq(text.written, written)
    eq(text.fonted, fonted)
    eq(#(store.log or {}), 0)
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
    eq(store.count, 1)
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
    eq(said[1], "texts: 1 on the screen, 1 drawn as nothing, 0 of them put right. Written down: /reload, and they can be read")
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
    T.TellTexts()
    eq(said[1], "texts: 2 on the screen, 1 drawn as nothing, 0 of them put right. Written down: /reload, and they can be read")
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

say(("%d tests, %d failed"):format(ran, failed))
if failed > 0 then os.exit(1) end
