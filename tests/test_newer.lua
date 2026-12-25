-- Newer.lua: one chat line a login for the parts that wait for a newer
-- EasyFind, shared by every extension's copy of the file; and where
-- Things.lua asks for it.
local source = debug.getinfo(1, "S").source:sub(2)
local ROOT = source:gsub("[/\\]?tests[/\\]test_newer%.lua$", "")
if ROOT == "" then ROOT = "." end
local ADDON, TITLE = "EasyFind_ATT", "EasyFind [ATT]"
local EVENT = "PLAYER_ENTERING_WORLD"

local function assertEq(got, want, label)
    if got ~= want then
        error(string.format("%s: got %s, wanted %s", label or "value", tostring(got), tostring(want)), 2)
    end
end

-- A game every copy of the file shares: its clock, timers, frames and
-- chat, and the one global. loggedIn: the login is over as the files load.
local function Game(loggedIn)
    local game = { now = 100, printed = {}, frames = {}, timers = {}, titles = { [ADDON] = TITLE } }
    game.env = setmetatable({
        IsLoggedIn = function() return loggedIn == true end,
        GetTime = function() return game.now end,
        print = function(s) game.printed[#game.printed + 1] = s end,
        C_Timer = { After = function(delay, fn)
            game.timers[#game.timers + 1] = { delay = delay, at = game.now + delay, fn = fn }
        end },
        C_AddOns = { GetAddOnMetadata = function(addon, field)
            if field == "Title" then return game.titles[addon] end
        end },
        CreateFrame = function()
            local f = { events = {} }
            function f:RegisterEvent(e) self.events[e] = true end
            function f:UnregisterAllEvents() self.events = {} end
            function f:SetScript(_, fn) self.onEvent = fn end
            game.frames[#game.frames + 1] = f
            return f
        end,
    }, { __index = function(_, k)
        -- Another test file's copy of the shared global is not this game's.
        if k ~= "EasyFindNewerNeeded" then return _G[k] end
    end })
    return game
end

local function Run(file, game, addon, own)
    assert(loadfile(ROOT .. "/" .. file, "t", game.env))(addon, own)
    return own
end

-- One extension's copy of the file, its locale text as the game loads it.
local function Copy(game, addon, title)
    addon = addon or ADDON
    game.titles[addon] = title or game.titles[addon]
    return Run("Newer.lua", game, addon, Run("Locales/enUS.lua", game, addon, {}))
end

-- The world loads: after a login (true) or a reload (false).
local function Enter(game, initialLogin)
    for _, f in ipairs(game.frames) do
        if f.events[EVENT] then f:onEvent(EVENT, initialLogin, not initialLogin) end
    end
end

-- The clock moves on; the timers due by then run.
local function Advance(game, seconds)
    game.now = game.now + seconds
    local i = 1
    while i <= #game.timers do
        if game.timers[i].at <= game.now then table.remove(game.timers, i).fn() else i = i + 1 end
    end
end

local function Line(version, names)
    return "|cff66ccffEasyFind:|r Update EasyFind to " .. version .. " or later for the newest features of " .. names .. "."
end

local tests = {}

function tests.loaded_and_never_called_it_says_nothing()
    for _, initialLogin in ipairs({ true, false }) do
        local game = Game()
        Copy(game)
        Enter(game, initialLogin)
        Advance(game, 60)
        assertEq(#game.printed, 0, "nothing said, the login " .. tostring(initialLogin))
        assertEq(#game.timers, 0, "no timer left")
    end
end

function tests.called_before_a_login_one_line_eight_seconds_after_it()
    local game = Game()
    local own = Copy(game)
    own.NeedsNewer("5.17.0")
    assertEq(#game.frames, 1, "one frame")
    assertEq(game.frames[1].events[EVENT], true, "it waits for the world")
    Enter(game, true)
    assertEq(next(game.frames[1].events), nil, "the frame listens to nothing afterwards")
    Advance(game, 7)
    assertEq(#game.printed, 0, "not before the 8 seconds")
    Advance(game, 1)
    assertEq(#game.printed, 1, "one line")
    assertEq(game.printed[1], Line("5.17.0", TITLE), "the version and the addon's title")
    Advance(game, 600)
    assertEq(#game.printed, 1, "never again that session")
end

function tests.after_a_reload_it_says_nothing()
    local before = Game()
    Copy(before).NeedsNewer("5.17.0")
    Enter(before, false)
    Advance(before, 60)
    assertEq(#before.printed, 0, "called before the event")
    assertEq(#before.timers, 0, "no timer left that would print")

    local after = Game()
    local own = Copy(after)
    Enter(after, false)
    own.NeedsNewer("5.17.0")
    Advance(after, 60)
    assertEq(#after.printed, 0, "called after the event")
    assertEq(#after.timers, 0, "no timer left that would print")
end

function tests.called_long_after_the_login_one_line_at_once()
    local game = Game()
    local own = Copy(game)
    Enter(game, true)
    Advance(game, 20)
    assertEq(#game.printed, 0, "nothing while no extension has asked")
    own.NeedsNewer("5.17.0")
    assertEq(#game.timers, 1, "one timer")
    assertEq(game.timers[1].delay, 0, "of 0 seconds")
    Advance(game, 0)
    assertEq(#game.printed, 1, "one line at once")
    assertEq(game.printed[1], Line("5.17.0", TITLE), "with that title")
end

function tests.a_call_after_the_line_adds_nothing()
    local game = Game()
    local own = Copy(game)
    own.NeedsNewer("5.17.0")
    Enter(game, true)
    Advance(game, 8)
    assertEq(#game.printed, 1, "the line")
    own.NeedsNewer("5.18.0")
    Copy(game, "EasyFind_Other", "EasyFind [Other]").NeedsNewer("5.18.0")
    Advance(game, 60)
    assertEq(#game.printed, 1, "nothing more")
    assertEq(#game.timers, 0, "no timer left")
end

function tests.two_extensions_share_one_line()
    local game = Game()
    local att = Copy(game)
    local other = Copy(game, "EasyFind_Other", "EasyFind [Other]")
    att.NeedsNewer("5.17.0")
    other.NeedsNewer("5.18.0")
    assertEq(#game.frames, 1, "one frame")
    Enter(game, true)
    Advance(game, 8)
    assertEq(#game.printed, 1, "one line")
    assertEq(game.printed[1], Line("5.18.0", TITLE .. ", EasyFind [Other]"), "both titles, the higher version")
end

function tests.the_second_extension_asking_after_the_line_is_left_out()
    local game = Game()
    local att = Copy(game)
    local other = Copy(game, "EasyFind_Other", "EasyFind [Other]")
    att.NeedsNewer("5.17.0")
    Enter(game, true)
    Advance(game, 8)
    other.NeedsNewer("5.18.0")
    Advance(game, 60)
    assertEq(#game.printed, 1, "no second line")
    assertEq(game.printed[1], Line("5.17.0", TITLE), "the first title alone")
end

function tests.the_same_extension_asking_twice_is_named_once()
    local game = Game()
    local own = Copy(game)
    own.NeedsNewer("5.17.0")
    own.NeedsNewer("5.17.0")
    Enter(game, true)
    Advance(game, 8)
    assertEq(game.printed[1], Line("5.17.0", TITLE), "its title once")
    assertEq(#game.printed, 1, "one line")
end

function tests.loaded_after_the_login_it_stays_silent()
    local game = Game(true)
    local own = Copy(game)
    assertEq(#game.frames, 0, "no frame")
    own.NeedsNewer("5.17.0")
    Advance(game, 60)
    own.NeedsNewer("5.18.0")
    Advance(game, 60)
    assertEq(#game.printed, 0, "nothing said on any call")
    assertEq(#game.timers, 0, "no timer left")
end

function tests.stopped_by_the_guard_it_defines_nothing()
    local game = Game()
    local own = Run("Newer.lua", game, ADDON, { tooOld = true })
    assertEq(own.NeedsNewer, nil, "nothing defined")
    assertEq(rawget(game.env, "EasyFindNewerNeeded"), nil, "no global")
    assertEq(#game.frames, 0, "no frame")
    for k in pairs(own) do assertEq(k, "tooOld", "nothing of the addon's own set") end
end

function tests.the_line_is_the_addons_own_locale_text()
    local game = Game()
    local own = Run("Locales/enUS.lua", game, ADDON, {})
    assertEq(rawget(own.L, "NEWER_EASYFIND_FMT"), "Update EasyFind to %s or later for the newest features of %s.", "the locale's key")
    own.L["NEWER_EASYFIND_FMT"] = "EasyFind %s, bitte: %s."
    Run("Newer.lua", game, ADDON, own).NeedsNewer("5.17.0")
    Enter(game, true)
    Advance(game, 8)
    assertEq(game.printed[1], "|cff66ccffEasyFind:|r EasyFind 5.17.0, bitte: " .. TITLE .. ".", "a locale's own words")

    local english = Game()
    Run("Newer.lua", english, ADDON, {}).NeedsNewer("5.17.0")
    Enter(english, true)
    Advance(english, 8)
    assertEq(english.printed[1], Line("5.17.0", TITLE), "English when the locale file did not load")
end

function tests.it_loads_right_after_the_guard()
    local files = {}
    for line in io.lines(ROOT .. "/EasyFind_ATT.toc") do
        files[#files + 1] = line:match("^([%w_/]+%.lua)")
    end
    for i, file in ipairs(files) do
        if file == "Guard.lua" then return assertEq(files[i + 1], "Newer.lua", "the file after Guard.lua") end
    end
    error("Guard.lua is not in the toc")
end

-- ==== where Things.lua asks ===================================================

-- Things.lua on a game where the Save as checklist button would be there
-- but for EasyFind (API MINOR 21, All The Things loaded and read, Notes on
-- for this character), each field overridden by the case. Returns the
-- versions it asked for and the Notes state's askers.
local GUID = "Player-1-0000ABCD"
local function Asked(case)
    case = case or {}
    local asked, askedState = {}, {}
    local att = { SearchForField = function() end, SearchForObject = function() end, AddEventHandler = function() end }
    for k, v in pairs(case.att or {}) do att[k] = v or nil end
    local addons = { IsAddOnLoaded = function(name) return name == "AllTheThings" and not case.noATT end }
    if not case.noStateCall then
        addons.GetAddOnEnableState = function(name, character)
            askedState[#askedState + 1] = name .. " " .. tostring(character)
            if case.stateErrors then error("unknown addon") end
            return name == "EasyFind_Notes" and (case.notesState or 2) or 0
        end
    end
    local api = setmetatable({ VERSION = 1, MINOR = case.minor or 21 }, { __index = function()
        return function() return true end
    end })
    local game = Game()
    game.env.EasyFind = { API = api }
    game.env.AllTheThings = (not case.noATT) and att or nil
    game.env.C_AddOns = addons
    game.env.UnitGUID = function() return GUID end
    local own = Run("Locales/enUS.lua", game, ADDON, {})
    own.NeedsNewer = function(version) asked[#asked + 1] = version end
    Run("Things.lua", game, ADDON, own)
    return table.concat(asked, " "), table.concat(askedState, ", ")
end

function tests.the_button_held_back_by_easyfind_alone_asks_once()
    local asked, state = Asked()
    assertEq(asked, "5.17.0", "one call, the release that carries the button")
    assertEq(state, "EasyFind_Notes " .. GUID, "Notes' state asked for this character")
end

function tests.an_easyfind_with_the_button_asks_for_nothing()
    assertEq(Asked({ minor = 22 }), "", "API MINOR 22")
    assertEq(Asked({ minor = 23 }), "", "and later")
end

function tests.without_all_the_things_it_asks_for_nothing()
    assertEq(Asked({ noATT = true }), "", "All The Things not loaded")
    assertEq(Asked({ att = { SearchForObject = false } }), "", "All The Things it cannot read")
end

function tests.without_notes_for_this_character_it_asks_for_nothing()
    assertEq(Asked({ notesState = 0 }), "", "Notes not installed, or off for this character")
    assertEq(Asked({ noStateCall = true }), "", "a client that cannot say")
    assertEq(Asked({ stateErrors = true }), "", "a client that refuses the question")
end

-- The toc's files on such a game, through a login: the one line.
function tests.the_files_together_say_the_line_once_a_login()
    local game = Game()
    game.env.EasyFind = { API = setmetatable({ VERSION = 1, MINOR = 21 }, { __index = function()
        return function() return true end
    end }) }
    game.env.AllTheThings = { SearchForField = function() end, SearchForObject = function() end, AddEventHandler = function() end }
    game.env.C_AddOns.IsAddOnLoaded = function(name) return name == "AllTheThings" end
    game.env.C_AddOns.GetAddOnEnableState = function() return 2 end
    game.env.UnitGUID = function() return GUID end
    local own = {}
    for line in io.lines(ROOT .. "/EasyFind_ATT.toc") do
        local file = line:match("^([%w_/]+%.lua)")
        if file then Run(file, game, ADDON, own) end
    end
    Enter(game, true)
    Advance(game, 8)
    assertEq(#game.printed, 1, "one line")
    assertEq(game.printed[1], Line("5.17.0", TITLE), "the release and the addon")
end

return tests
