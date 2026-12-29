-- Run from repository root with Lua 5.2+ (or texlua).
-- These mocks verify basic application logic; they are not Minecraft emulation.
local function run(path, env, ...)
    setmetatable(env, {__index = _G})
    local chunk = assert(loadfile(path, "t", env))
    return pcall(chunk, ...)
end
local sentinel = {}

local modem = { isWireless = function() return true end }
local peripheralMock = {
    find = function(kind, filter)
        if kind == "modem" and (not filter or filter("left", modem)) then return modem end
    end,
    getName = function() return "left" end
}

local packet
local ok, err = run("drone/startup.lua", {
    turtle = {
        getItemCount = function(slot) return slot == 1 and 32 or 0 end,
        getFuelLevel = function() return 500 end,
        getFuelLimit = function() return 20000 end
    },
    peripheral = peripheralMock,
    gps = {locate = function() return 710, 77, -4934 end},
    os = {getComputerLabel = function() return "HIVE-001" end},
    rednet = {
        open = function(side) assert(side == "left") end,
        broadcast = function(data, protocol)
            assert(protocol == "HIVE.telemetry.v1")
            packet = data
        end
    },
    term = {setCursorPos = function() end, clearLine = function() end},
    print = function() end,
    sleep = function() error(sentinel) end
})
assert(not ok and err == sentinel, tostring(err))
assert(packet and packet.name == "HIVE-001" and packet.gps and packet.z == -4934)
assert(packet.fuel == 500 and packet.occupied == 1)

local frames, current, tick = {}, {}, 0
local monitor = {
    getSize = function() return 48, 18 end,
    setTextScale = function(scale) assert(scale == 0.5) end,
    setBackgroundColor = function() end,
    setTextColor = function() end,
    setCursorPos = function() end,
    clear = function() current = {}; frames[#frames + 1] = current end,
    write = function(value) current[#current + 1] = value end
}
local controllerPeripheral = {
    find = function(kind, filter)
        if kind == "monitor" then return monitor end
        return peripheralMock.find(kind, filter)
    end,
    getName = peripheralMock.getName
}
local events = 0
ok, err = run("controller/startup.lua", {
    peripheral = controllerPeripheral,
    colors = {black = 1, white = 2, lime = 3, gray = 4, red = 5, yellow = 6},
    os = {clock = function() return tick end},
    print = function() end,
    rednet = {
        open = function(side) assert(side == "left") end,
        receive = function(protocol)
            assert(protocol == "HIVE.telemetry.v1")
            events = events + 1
            if events == 1 then return 42, packet end
            if events == 2 then return 99, {version = 1} end
            if events == 3 then tick = 16; return nil end
            error(sentinel)
        end
    }
})
assert(not ok and err == sentinel, tostring(err))
local function frameContains(frame, value)
    return table.concat(frame, "\n"):find(value, 1, true) ~= nil
end
assert(frameContains(frames[1], "Waiting for drones"))
assert(frameContains(frames[2], "HIVE-001 | IDLE"))
assert(frameContains(frames[2], "Fuel: 500 | Slots: 1/16"))
assert(frameContains(frames[3], "Online: 1/1"))
assert(frameContains(frames[4], "HIVE-001 | OFFLINE"))

local called
ok, err = run("gps/startup.lua", {
    peripheral = peripheralMock,
    print = function() end,
    shell = {run = function(...) called = {...} end}
}, "710", "77", "-4934")
assert(ok, tostring(err))
assert(table.concat(called, " ") == "gps host 710 77 -4934")

local disk, dirs = {}, {}
local function fsOpen(path, mode)
    if mode == "w" then
        return {write = function(s) disk[path] = s end, close = function() end}
    end
    return {readAll = function() return disk[path] end, close = function() end}
end
local installerEnv = {
    peripheral = peripheralMock,
    print = function() end,
    http = {get = function(url)
        assert(url:match("/gps/startup.lua$"))
        local file = assert(io.open("gps/startup.lua", "r"))
        local source = file:read("*a"); file:close()
        return {readAll = function() return source end, close = function() end}
    end},
    fs = {
        open = fsOpen,
        exists = function(path) return dirs[path] or disk[path] ~= nil end,
        isDir = function(path) return dirs[path] == true end,
        makeDir = function(path) dirs[path] = true end
    },
    shell = {run = function(...) called = {...} end}
}
ok, err = run("install.lua", installerEnv, "gps", "710", "77", "-4934")
assert(ok, tostring(err))
assert(disk["/hive/gps.lua"] and disk["/startup/hive.lua"])
assert(disk["/startup/hive.lua"]:find('shell.run("/hive/gps.lua", "710", "77", "-4934")', 1, true))
assert(table.concat(called, " ") == "/hive/gps.lua 710 77 -4934")
disk["/startup/hive.lua"] = "-- unrelated script"
ok, err = run("install.lua", installerEnv, "gps", "710", "77", "-4934")
assert(not ok and disk["/startup/hive.lua"] == "-- unrelated script")
print("HIVE smoke tests passed")
