-- Loads the addon's toc files against a stubbed game, a recording EasyFind.API and a small stand-in
-- All The Things, then checks what it registered: the extension and the decorator on EasyFind's rows,
-- and what a row says and does.
-- Usage: lua smoke_test.lua <addon dir> <toc> <addon name> [noapi|tooold|noatt|notready|easyfind]
-- noapi: no EasyFind; tooold: an EasyFind older than the one Guard.lua names (4.1.0, API MINOR 5);
-- noatt: All The Things not installed (the extension loads beside it and must say nothing); notready:
-- All The Things without the functions it reads; easyfind: EasyFind's own Core/API.lua in place of the
-- recording one, from the checkout at EASYFIND_ROOT (else the EasyFind folder beside this one).
-- luacheck: std lua54
-- luacheck: ignore 111 112 113 121 122 212
local dir, tocName, addon, mode = arg[1], arg[2], arg[3], arg[4] or "normal"

local Stub
local stubMeta = {}
stubMeta.__index = function(t, k)
    -- A list of nothing: ipairs over a stub ends.
    if type(k) == "number" then return nil end
    if k == "GetName" then return function() return nil end end
    if k == "GetWidth" or k == "GetHeight" or k == "GetScale" or k == "GetStringWidth" then
        return function() return 1 end
    end
    if k == "IsShown" or k == "IsVisible" or k == "GetChecked" or k == "IsEventRegistered" then
        return function() return false end
    end
    local v = Stub()
    rawset(t, k, v)
    return v
end
stubMeta.__call = function() return Stub() end
stubMeta.__concat = function(a, b) return tostring(type(a) == "table" and "" or a) .. tostring(type(b) == "table" and "" or b) end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__unm", "__mod", "__pow" }) do stubMeta[op] = function() return 0 end end
stubMeta.__lt = function() return false end
stubMeta.__le = function() return false end
stubMeta.__len = function() return 0 end
function Stub() return setmetatable({}, stubMeta) end

local frames = {}
local function NewFrame()
    local f = Stub()
    local scripts, events = {}, {}
    rawset(f, "SetScript", function(self, which, fn) scripts[which] = fn end)
    rawset(f, "HookScript", function(self, which, fn) scripts[which] = scripts[which] or fn end)
    rawset(f, "RegisterEvent", function(self, e) events[e] = true end)
    rawset(f, "UnregisterEvent", function(self, e) events[e] = nil end)
    rawset(f, "UnregisterAllEvents", function() for e in pairs(events) do events[e] = nil end end)
    rawset(f, "IsEventRegistered", function(self, e) return events[e] == true end)
    f.scripts, f.events = scripts, events
    frames[#frames + 1] = f
    return f
end

local function ReadFile(path)
    local f = assert(io.open(path, "rb"), "cannot read " .. path)
    local s = f:read("a")
    f:close()
    return s
end

local toc = ReadFile(dir .. "/" .. tocName)
-- Saved variables start empty, as on a first login.
local saved = {}
for list in toc:gmatch("## SavedVariables[%w]*:%s*([^\r\n]+)") do
    for name in list:gmatch("[%w_]+") do saved[name] = true end
end
-- So does the global the extensions' copies of Newer.lua share.
saved.EasyFindNewerNeeded = true

-- The game's own strings (MOUNTS and the like) are absent here, so the addon's English fallbacks show.
local env = setmetatable({}, { __index = function(t, k)
    local v = rawget(_G, k)
    if v ~= nil or saved[k] or k:match("^[A-Z][A-Z0-9_]+$") then return v end
    v = Stub()
    rawset(t, k, v)
    return v
end })

-- The EasyFind installed: the oldest Guard.lua runs on, unless the mode names another.
local oldest = ReadFile(dir .. "/Guard.lua"):match('\nlocal MIN_EASYFIND = "([%d.]+)"')
local version = oldest
if mode == "noapi" then version = nil elseif mode == "tooold" then version = "4.1.0" end
local title = toc:match("## Title:%s*([^\r\n]+)")

_G.CreateFrame = NewFrame
_G.GetLocale = function() return "enUS" end
_G.IsShiftKeyDown = function() return false end
_G.IsAltKeyDown = function() return false end
_G.IsLoggedIn = function() return false end
_G.GetTime = function() return 0 end
_G.UnitGUID = function() return "Player-1-0000ABCD" end
_G.InCombatLockdown = function() return false end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.debugprofilestop = function() return os.clock() * 1000 end
_G.C_Timer = { After = function(_, fn) fn() end }
-- EasyFind's Notes extension is on for the character, not yet loaded.
_G.C_AddOns = {
    IsAddOnLoaded = function(name) return name == "AllTheThings" and mode ~= "noatt" end,
    GetAddOnEnableState = function(name) return name == "EasyFind_Notes" and 2 or 0 end,
    GetAddOnMetadata = function(name, field)
        if name == "EasyFind" and field == "Version" then return version end
        if name == addon and field == "Title" then return title end
    end,
}
_G.C_Map = {
    GetBestMapForUnit = function() return 37 end,
    GetPlayerMapPosition = function() return nil end,
}

local printed, errors = {}, {}
_G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, " ")
end
_G.geterrorhandler = function() return function(err) errors[#errors + 1] = tostring(err) end end
local function Say(s) io.stdout:write(s, "\n") end

-- EasyFind.API as an extension sees it, every registration kept.
local registered = { extensions = {}, providers = {}, decorators = {} }
local navigated = {}
-- EasyFind's own registries and the settings pages it was handed (easyfind).
local core, pages
if mode == "easyfind" then
    -- The rest of EasyFind is a stand-in: the API file's own checks take what the addon registers.
    local root = os.getenv("EASYFIND_ROOT") or (dir .. "/../EasyFind")
    version = ReadFile(root .. "/EasyFind.toc"):match("## Version:%s*([^\r\n]+)")
    local efNs = Stub()
    pages = {}
    rawset(efNs, "RegisterExtensionPage", function(def) pages[def.id] = def end)
    _G.EasyFind = Stub()
    rawset(EasyFind, "_ns", efNs)
    for _, file in ipairs({ "Shared/Utils.lua", "Shared/CategoryMap.lua", "Core/API.lua" }) do
        assert(loadfile(root .. "/" .. file, "t", env))("EasyFind", efNs)
    end
    core = rawget(efNs, "Extensions")
    EasyFind.API.RegisterAction("gps", "navigate", function(dest) navigated[#navigated + 1] = dest end)
    Say("EasyFind " .. tostring(version) .. " (API MINOR " .. tostring(EasyFind.API.MINOR) .. ") at " .. root)
elseif mode ~= "noapi" then
    local API = { VERSION = 1, MINOR = mode == "tooold" and 5 or 6 }
    function API.RefreshSearchProvider() end
    function API.RegisterExtension(def) registered.extensions[def.id] = def return true end
    function API.RegisterSearchProvider(def) registered.providers[def.key] = def return true end
    function API.RegisterRowDecorator(def) registered.decorators[def.id] = def return true end
    function API.RefreshRowDecorations() end
    function API.HasAction(id, name) return id == "gps" and name == "navigate" end
    function API.CallAction(id, name, dest) if id == "gps" and name == "navigate" then navigated[#navigated + 1] = dest end end
    _G.EasyFind = { API = API }
end

-- A stand-in All The Things: one mount dropped by a boss in an instance with coordinates, a quest
-- there, its field caches, and its ready signal.
local handlers = {}
local mount = { key = "mountID", mountID = 72286, name = "Invincible's Reins", icon = 1001, collectible = true }
local boss = { key = "npcID", npcID = 36597, name = "The Lich King", g = { mount } }
local quest = { key = "questID", questID = 24548, name = "The Sacred and the Corrupt", coords = { [118] = { { 50, 50 } } } }
local icc = { key = "instanceID", instanceID = 758, name = "Icecrown Citadel", coords = { [118] = { { 54, 86 } } }, g = { boss, quest } }
mount.parent, boss.parent, quest.parent, icc.parent = boss, icc, icc, { key = "ROOT" }
local cache = { mountID = { [72286] = { mount } }, npcID = { [36597] = { boss } }, questID = { [24548] = { quest } },
                instanceID = { [758] = { icc } } }
local att = {
    SearchForField = function(field, id) return cache[field] and cache[field][id] or {} end,
    GetRawField = function(field, id) return cache[field] and cache[field][id] end,
    GetRawFieldContainer = function(field) return cache[field] end,
    SearchForObject = function(field, id) local list = cache[field] and cache[field][id] return list and list[1] end,
    AddEventHandler = function(name, fn) handlers[name] = handlers[name] or {} table.insert(handlers[name], fn) end,
}
if mode == "notready" then att.SearchForObject = nil end
if mode ~= "noatt" then _G.AllTheThings = att end

local ns = {}
local files = {}
for line in toc:gmatch("[^\r\n]+") do
    if line:match("%.lua") and not line:match("^#") then
        local file = line:match("^(%S+)")
        local path = dir .. "/" .. file:gsub("\\", "/")
        local chunk, err = loadfile(path, "t", env)
        if not chunk then Say("LOAD " .. err) os.exit(1) end
        local ok, runErr = pcall(chunk, addon, ns)
        if not ok then Say("RUN " .. file .. ": " .. tostring(runErr)) os.exit(1) end
        files[#files + 1] = path
    end
end
Say("loaded " .. #files .. " files (" .. mode .. ")")

local failed = false
local function Check(ok, what)
    Say((ok and "PASS " or "FAIL ") .. what)
    if not ok then failed = true end
end

local function Fire(name)
    for _, fn in ipairs(handlers[name] or {}) do
        local ok, err = pcall(fn)
        if not ok then Check(false, name .. ": " .. tostring(err)) end
    end
end

-- The event, to the frames that listen for it.
local function Event(name, ...)
    for i = 1, #frames do
        local f = frames[i]
        if f.events[name] and f.scripts.OnEvent then
            local okEvent, err = pcall(f.scripts.OnEvent, f, name, ...)
            if not okEvent then Check(false, "event " .. name .. ": " .. tostring(err)) end
        end
    end
end

-- A login: the world loads for the first time this session.
local function Login()
    Event("PLAYER_LOGIN")
    Event("PLAYER_ENTERING_WORLD", true, false)
end

-- The decorator EasyFind holds (easyfind), else the one the recording API kept.
local function Decorator()
    if not core then return registered.decorators.att end
    for _, d in ipairs(core.Decorators.list) do
        if d.id == "att" then return d end
    end
end

-- The API functions the files call only behind an API MINOR check, and the MINOR checked.
local GATED = { LinkChecklists = 22, RegisterListAction = 22, RefreshListActions = 22, LinkedChecklist = 22,
                SyncChecklist = 22, OpenNote = 22, ExtensionOffered = 27 }

-- Every other API function the files call, missing from this EasyFind.
local function MissingCalls()
    local API, missing, seen = EasyFind.API, {}, {}
    for _, path in ipairs(files) do
        local code = ReadFile(path):gsub("%-%-[^\n]*", "")
        for name in code:gmatch("%f[%w_]API%.([%a_][%w_]*)%s*%(") do
            if not seen[name] and type(API[name]) ~= "function" and (GATED[name] or 0) <= API.MINOR then
                missing[#missing + 1] = name
            end
            seen[name] = true
        end
    end
    return table.concat(missing, ", ")
end

local function Finish()
    Check(#errors == 0, "nothing reached the error handler" .. (errors[1] and (": " .. errors[1]) or ""))
    os.exit(failed and 1 or 0)
end

local ext = core and core.byID.att or registered.extensions.att
local P = core and core.Provider("attquests") or registered.providers.attquests
if mode == "noapi" or mode == "tooold" or mode == "noatt" then
    Check(ext == nil and P == nil and next(registered.decorators) == nil, "nothing registered (" .. mode .. ")")
    Check(printed[1] == nil, "nothing said at load")
    Login()
    if mode == "tooold" then
        Check(#printed == 1 and printed[1]:find(title, 1, true) ~= nil
              and printed[1]:find("Needs EasyFind " .. oldest .. " or later", 1, true) ~= nil,
              "one line at login asks for EasyFind " .. oldest .. ": " .. tostring(printed[1]))
    else
        Check(printed[1] == nil, "nothing said")
    end
    Finish()
end

Check(ext ~= nil and type(ext.name) == "string" and ext.icon ~= nil and ext.open == nil and ext.scope == "att",
      "the extension, its button on the @att scope")
Check(P ~= nil and P.extension == "att" and P.aliases == nil, "quest rows of its own, without a scope of their own")
local early = Decorator()
Check(early ~= nil and early.aliases and early.aliases[1] == "att", "the decorator holds @att from load")
if not (ext and P and early) then Finish() end
if core then
    Check((core.Decorators.scopes or {}).att ~= nil, "EasyFind made the @att scope its button opens")
    local missing = MissingCalls()
    Check(missing == "", "every API function it calls is in this EasyFind" .. (missing ~= "" and (", but for " .. missing) or ""))
    local button = false
    for _, action in ipairs(core.ListActions or {}) do button = button or action.key == "att" end
    Check(button == (EasyFind.API.MINOR >= 22), "its list button only where EasyFind tells a list from a search")
end
local journalRow = { category = "Mount", spellID = 72286, name = "Invincible" }
Check(early.applies(journalRow) == false, "and takes nothing before All The Things is ready")

-- Its list button waits for API MINOR 22: on an EasyFind before it, one line at login says so.
Login()
if EasyFind.API.MINOR < 22 and mode ~= "notready" then
    Check(#printed == 1 and printed[1]:find("Update EasyFind to 5.17.0 or later", 1, true) ~= nil
          and printed[1]:find(title, 1, true) ~= nil,
          "one line at login asks for the EasyFind with its list button: " .. tostring(printed[1]))
else
    Check(#printed == 0, "nothing said at login")
end
printed = {}

Fire("OnReady")
if mode == "notready" then
    Check(printed[1] ~= nil and printed[1]:find("nothing is added", 1, true) ~= nil, "says it adds nothing")
    Check(early.applies(journalRow) == false, "takes nothing")
    Finish()
end

local D = Decorator()
Check(D ~= nil and D.slot == nil and D.text == nil, "the decorator paints no slot of its own")
Check(D and D.submenu == nil and D.label == "All The Things", "one entry, in the menu itself")
Check(D and type(D.applies) == "function" and type(D.subtext) == "function" and type(D.tooltip) == "function"
      and type(D.menu) == "function", "the decorator's hooks")
Check(D and D.applies(journalRow) == true and D.applies({ category = "Mount", spellID = 1 }) == false, "it takes the mount row All The Things knows")
Check(D and D.subtext(journalRow) == "ATT: from The Lich King, Icecrown Citadel", "and adds its source, named as its own")
local menu = D and D.menu(journalRow)
Check(menu == nil or (#menu == 1 and menu[1].label == "Open in All The Things"), "the menu: its window only, no directions")

-- Its quest row: built when EasyFind first asks; a click asks the GPS the way.
P.rows()
local rows = P.rows()
Check(#rows == 1 and rows[1].name == "The Sacred and the Corrupt", "its quest row")
if rows[1] then P.select(rows[1]) end
Check(#navigated == 1 and navigated[1].mapID == 118, "a click on it asks the GPS for directions")

-- Each switch of its filter row flipped and back, then its settings page built.
for _, opt in ipairs(P.options) do
    if opt.set then
        local on = opt.get()
        opt.set(not on)
        opt.set(on)
    end
end
if pages then
    Check(pages.att ~= nil, "EasyFind took its settings page")
    if pages.att then pages.att.build(Stub(), Stub()) end
else
    ext.settings(Stub(), Stub())
end

Fire("OnThingCollected")
Event("ZONE_CHANGED_NEW_AREA")
Check(#printed == 0, "nothing more said")
Finish()
