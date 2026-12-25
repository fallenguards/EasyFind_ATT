-- Guard.lua: an EasyFind older than the one it names gets one chat line,
-- and every code file stops before it touches anything.
local source = debug.getinfo(1, "S").source:sub(2)
local ROOT = source:gsub("[/\\]?tests[/\\]test_guard%.lua$", "")
if ROOT == "" then ROOT = "." end
local ADDON, TOC = "EasyFind_ATT", "EasyFind_ATT.toc"

local function assertEq(got, want, label)
    if got ~= want then
        error(string.format("%s: got %s, wanted %s", label or "value", tostring(got), tostring(want)), 2)
    end
end

local function Read(path)
    local f = assert(io.open(ROOT .. "/" .. path, "rb"))
    local s = f:read("a"):gsub("\r\n", "\n")
    f:close()
    return s
end

local TITLE = Read(TOC):match("## Title:%s*([^\n]+)")
local OLDEST = Read("Guard.lua"):match('\nlocal MIN_EASYFIND = "(%d+%.%d+%.%d+)"\n')

-- The Lua files the toc lists, in its order.
local function TocFiles()
    local files = {}
    for line in Read(TOC):gmatch("[^\n]+") do
        files[#files + 1] = line:match("^([%w_/]+%.lua)")
    end
    return files
end

local function CodeFiles()
    local out = {}
    for _, file in ipairs(TocFiles()) do
        if not (file:find("^Locales/") or file == "Guard.lua") then out[#out + 1] = file end
    end
    return out
end

-- The game around the guard: the EasyFind installed (nil: none, or a
-- version it cannot read) and whether the login is over.
local function Game(version, loggedIn)
    local game = { printed = {}, frames = {} }
    game.env = setmetatable({
        C_AddOns = { GetAddOnMetadata = function(addon, field)
            if addon == "EasyFind" and field == "Version" then return version end
            if addon == ADDON and field == "Title" then return TITLE end
        end },
        IsLoggedIn = function() return loggedIn end,
        print = function(s) game.printed[#game.printed + 1] = s end,
        CreateFrame = function()
            local f = { events = {} }
            function f:Hide() end
            function f:RegisterEvent(e) self.events[e] = true end
            function f:UnregisterAllEvents() self.events = {} end
            function f:SetScript(_, fn) self.onEvent = fn end
            game.frames[#game.frames + 1] = f
            return f
        end,
    }, { __index = _G })
    return game
end

local function Run(file, game, own)
    assert(loadfile(ROOT .. "/" .. file, "t", game.env))(ADDON, own)
end

-- own: the addon's table as the locale file left it, unless given.
local function RunGuard(version, loggedIn, own)
    local game = Game(version, loggedIn)
    if not own then
        own = {}
        Run("Locales/enUS.lua", game, own)
    end
    Run("Guard.lua", game, own)
    return own, game.printed, game.frames
end

local tests = {}

function tests.an_older_easyfind_gets_one_line_naming_the_oldest()
    local own, printed, frames = RunGuard("3.4.4", true)
    assertEq(own.tooOld, true, "the files are told to stop")
    assertEq(#printed, 1, "one line")
    assertEq(printed[1], "|cff66ccff" .. TITLE .. ":|r Needs EasyFind " .. OLDEST .. " or later: update EasyFind.",
        "the addon and the version it needs")
    assertEq(#frames, 0, "said at once after the login")
end

function tests.at_login_the_line_waits_for_the_chat_window()
    local own, printed, frames = RunGuard("3.4.4", false)
    assertEq(own.tooOld, true, "the files are told to stop")
    assertEq(#printed, 0, "nothing before the login")
    assertEq(frames[1].events.PLAYER_LOGIN, true, "it waits for the login")
    frames[1]:onEvent("PLAYER_LOGIN")
    assertEq(#printed, 1, "one line at the login")
    assertEq(next(frames[1].events), nil, "and it listens to nothing after")
end

function tests.the_oldest_and_newer_run_as_is()
    for _, v in ipairs({ OLDEST, "5.0.0", "5.16.2", "10.0.0", "@project-version@" }) do
        local own, printed = RunGuard(v, true)
        assertEq(own.tooOld, nil, v)
        assertEq(#printed, 0, v)
    end
    local own, printed = RunGuard(nil, true)
    assertEq(own.tooOld, nil, "no EasyFind, or a version it cannot read, stops nothing")
    assertEq(#printed, 0, "and says nothing")
end

function tests.the_line_is_the_addons_own_locale_text()
    local own = {}
    Run("Locales/enUS.lua", Game(), own)
    assertEq(rawget(own.L, "NEEDS_EASYFIND_FMT"), "Needs EasyFind %s or later: update EasyFind.", "the locale's key")
    own.L["NEEDS_EASYFIND_FMT"] = "EasyFind %s, bitte."
    local _, printed = RunGuard("3.4.4", true, own)
    assertEq(printed[1], "|cff66ccff" .. TITLE .. ":|r EasyFind " .. OLDEST .. ", bitte.", "a locale's own words")
end

function tests.without_the_locale_text_the_line_is_english()
    local english = "|cff66ccff" .. TITLE .. ":|r Needs EasyFind " .. OLDEST .. " or later: update EasyFind."
    local _, printed = RunGuard("3.4.4", true, {})
    assertEq(printed[1], english, "the locale file did not load")
    -- A missing key reads as its own name there: never printed.
    local keyless = setmetatable({}, { __index = function(_, k) return k end })
    _, printed = RunGuard("3.4.4", true, { L = keyless })
    assertEq(printed[1], english, "the locale table lacks the key")
end

function tests.the_oldest_is_a_line_ci_reads()
    assert(OLDEST, "ci.yml reads the version from Guard.lua's MIN_EASYFIND line")
end

function tests.the_guard_loads_after_the_locales_and_before_every_code_file()
    local order = {}
    for i, file in ipairs(TocFiles()) do order[file] = i end
    assert(order["Guard.lua"], "listed in the toc")
    for file, i in pairs(order) do
        if file:find("^Locales/") then
            assert(i < order["Guard.lua"], file .. " before the guard")
        elseif file ~= "Guard.lua" then
            assert(i > order["Guard.lua"], file .. " after the guard")
        end
    end
end

function tests.every_code_file_stops_before_touching_anything()
    local files = CodeFiles()
    assert(#files >= 1, "the code files")
    for _, file in ipairs(files) do
        local read, wrote
        local env = setmetatable({}, {
            __index = function(_, k) read = read or k end,
            __newindex = function(_, k) wrote = wrote or k end,
        })
        local own = { tooOld = true }
        assert(loadfile(ROOT .. "/" .. file, "t", env))(ADDON, own)
        assertEq(read, nil, file .. " read a global")
        assertEq(wrote, nil, file .. " set a global")
        for k in pairs(own) do assertEq(k, "tooOld", file .. " set nothing of the addon's own") end
    end
end

-- The files as the game loads them on an EasyFind before the oldest: its
-- API is never called, and the one line is the guard's.
function tests.on_an_older_easyfind_nothing_registers()
    local game, called = Game("4.1.0", false), {}
    game.env.EasyFind = { API = setmetatable({ VERSION = 1, MINOR = 5 }, { __index = function(_, k)
        return function() called[#called + 1] = k end
    end }) }
    game.env.AllTheThings = { AddEventHandler = function() called[#called + 1] = "AddEventHandler" end }
    game.env.C_AddOns.IsAddOnLoaded = function() return true end
    local own = {}
    for _, file in ipairs(TocFiles()) do Run(file, game, own) end
    assertEq(table.concat(called, " "), "", "nothing asked of EasyFind or All The Things")
    assertEq(rawget(game.env, "EasyFindATT"), nil, "no global of its own")
    for i = 1, #game.frames do
        if game.frames[i].onEvent then game.frames[i]:onEvent("PLAYER_LOGIN") end
    end
    assertEq(#game.printed, 1, "one line at the login")
    assert(game.printed[1]:find("Needs EasyFind " .. OLDEST, 1, true), "the guard's: " .. game.printed[1])
end

return tests
