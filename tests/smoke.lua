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
    term = {setCursorPos = function() end, clearLine = function() end, getSize = function() return 39, 13 end, write = function() end},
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
    colors = {black = 1, white = 2, lime = 3, gray = 4, red = 5, yellow = 6, lightGray = 7},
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
-- Simulated world tests: actual turtle movement/physics still require Minecraft.
local function mission(world, fuel, inventory, length, targetY)
    local x, y, z, heading = 0, 77, 0, 0
    local moves, dug, message = 0, {}, nil
    local function key(a,b,c) return a .. "," .. b .. "," .. c end
    local function nextPos(dir)
        if dir == 4 then return x,y+1,z end
        if dir == 5 then return x,y-1,z end
        local dirs = {{0,1},{1,0},{0,-1},{-1,0}}
        local d = dirs[heading+1]
        return x+d[1],y,z+d[2]
    end
    local function inspect(dir)
        local a,b,c = nextPos(dir)
        local block = world[key(a,b,c)]
        return block ~= nil, block
    end
    local function dig(dir)
        local a,b,c = nextPos(dir)
        local k = key(a,b,c)
        if not world[k] then return false,"No block" end
        dug[#dug+1] = world[k].name
        world[k] = nil
        return true
    end
    local function move(dir)
        if fuel <= 0 then return false,"No fuel" end
        if inspect(dir) then return false,"Blocked" end
        x,y,z = nextPos(dir)
        fuel = fuel - 1
        moves = moves + 1
        return true
    end
    local mockTurtle = {
        inspect = function() return inspect(0) end,
        inspectUp = function() return inspect(4) end,
        inspectDown = function() return inspect(5) end,
        dig = function() return dig(0) end,
        digUp = function() return dig(4) end,
        digDown = function() return dig(5) end,
        forward = function() return move(0) end,
        up = function() return move(4) end,
        down = function() return move(5) end,
        turnLeft = function() heading=(heading+3)%4; return true end,
        turnRight = function() heading=(heading+1)%4; return true end,
        getItemCount = function(slot) return slot <= inventory and 1 or 0 end,
        getFuelLevel = function() return fuel end,
        getFuelLimit = function() return 100000 end
    }
    local env = {
        turtle = mockTurtle,
        peripheral = peripheralMock,
        gps = {locate = function() return x,y,z end},
        os = {getComputerLabel = function() return "HIVE-TEST" end},
        rednet = {open = function() end, broadcast = function(data) message = data end},
        term = {setCursorPos=function()end,clearLine=function()end,getSize=function()return 39,13 end,write=function()end},
        print = function() end,
        parallel = {waitForAll=function(telemetry, mine) mine(); telemetry() end},
        sleep = function() error(sentinel) end
    }
    ok, err = run("drone/startup.lua", env, "mine", tostring(length), targetY and tostring(targetY))
    assert(not ok and err == sentinel, tostring(err))
    assert(x == 0 and y == 77 and z == 0 and heading == 0, "Failed to return to launch")
    return message, moves, dug
end
local world = {
    ["0,77,1"] = {name = "minecraft:stone"},
    ["1,77,1"] = {name = "minecraft:diamond_ore"},
    ["2,77,1"] = {name = "example:crystal", tags = {["c:ores/crystal"]=true}},
    ["0,77,2"] = {name = "minecraft:deepslate"}
}
local m, moves, dug = mission(world, 500, 0, 2)
assert(m.status == "COMPLETE" and m.ore == 2 and m.progress == 2)
assert(#dug == 4 and moves == 8)
local protected = {["0,77,1"] = {name="minecraft:chest"}}
m, moves, dug = mission(protected, 500, 0, 2)
assert(m.status == "RETURNED" and moves == 0 and #dug == 0 and protected["0,77,1"])
m, moves = mission({}, 13, 0, 2)
assert(m.status == "RETURNED" and moves == 0 and m.detail:find("Low fuel"))
m, moves = mission({}, 500, 15, 2)
assert(m.status == "RETURNED" and moves == 0 and m.detail:find("Inventory"))
m, moves = mission({["0,76,0"]={name="minecraft:stone"}}, 500, 0, 1, 76)
assert(m.status == "COMPLETE" and m.progress == 1 and moves == 4)
m, moves = mission({}, 16, 0, 8)
assert(m.status == "RETURNED" and moves == 4 and m.fuel == 12)
-- Dock integration mock: every mined block uses a separate inventory slot.
local function dockTest(options)
    options = options or {}
    local x,y,z,heading = 0,77,0,0
    local fuel = options.fuel or 0
    local supply = options.supply or 64
    local cargo, selected, unloaded, moves = {}, 1, 0, 0
    local packet, dug = nil, 0
    local world = {
        ["0,78,0"] = {name = "minecraft:chest"},
        ["0,76,0"] = {name = "minecraft:chest"}
    }
    if options.noOutput then world["0,78,0"] = nil end
    for i=2,19 do world["0,77,"..i] = {name="minecraft:stone"} end
    world["0,77,10"] = {name="minecraft:diamond_ore"}
    if options.target then
        world["0,76,1"]={name="minecraft:stone"}
        world["0,76,2"]={name="minecraft:stone"}
    end
    local function key(a,b,c) return a..","..b..","..c end
    local function atDock() return x==0 and y==77 and z==0 end
    local function nextPos(dir)
        if dir==4 then return x,y+1,z end
        if dir==5 then return x,y-1,z end
        local dirs={{0,1},{1,0},{0,-1},{-1,0}}
        return x+dirs[heading+1][1],y,z+dirs[heading+1][2]
    end
    local function inspect(dir)
        local a,b,c=nextPos(dir)
        local block=world[key(a,b,c)]
        return block~=nil,block
    end
    local function dig(dir)
        local a,b,c=nextPos(dir)
        local k=key(a,b,c)
        if not world[k] then return false,"No block" end
        assert(world[k].name~="minecraft:chest","Dug dock chest")
        for slot=1,16 do
            if not cargo[slot] then
                cargo[slot]=world[k].name
                world[k]=nil
                dug=dug+1
                return true
            end
        end
        return false,"Full"
    end
    local function move(dir)
        if fuel<=0 or inspect(dir) then return false,"Blocked or no fuel" end
        x,y,z=nextPos(dir)
        fuel=fuel-1; moves=moves+1
        return true
    end
    local mockTurtle = {
        inspect=function()return inspect(0)end,
        inspectUp=function()return inspect(4)end,
        inspectDown=function()return inspect(5)end,
        dig=function()return dig(0)end,
        digUp=function()return dig(4)end,
        digDown=function()return dig(5)end,
        forward=function()return move(0)end,
        up=function()return move(4)end,
        down=function()return move(5)end,
        turnLeft=function()heading=(heading+3)%4;return true end,
        turnRight=function()heading=(heading+1)%4;return true end,
        getItemCount=function(slot)return cargo[slot or selected] and 1 or 0 end,
        select=function(slot)selected=slot;return true end,
        getFuelLevel=function()return fuel end,
        getFuelLimit=function()return 100000 end,
        dropUp=function()
            assert(atDock(),"Unloading away from dock")
            if options.fullOutput then return false end
            if cargo[selected] then unloaded=unloaded+1;cargo[selected]=nil end
            if options.blockReplay and unloaded==1 then world["0,77,1"]={name="minecraft:chest"} end
            return true
        end,
        suckDown=function()
            assert(atDock(),"Fuel pickup away from dock")
            if supply<=0 then return false end
            assert(not cargo[selected])
            cargo[selected]=options.invalidFuel and "minecraft:dirt" or "minecraft:coal"
            supply=supply-1
            return true
        end,
        dropDown=function()
            assert(atDock(),"Fuel return away from dock")
            if cargo[selected] then cargo[selected]=nil;supply=supply+1 end
            return true
        end,
        refuel=function(count)
            if cargo[selected]~="minecraft:coal" then return false end
            if count==0 then return true end
            fuel=fuel+80;cargo[selected]=nil
            return true
        end
    }
    local env={
        turtle=mockTurtle,peripheral=peripheralMock,
        gps={locate=function()return x,y,z end},
        os={getComputerLabel=function()return "HIVE-DOCK"end},
        rednet={open=function()end,broadcast=function(data)packet=data end},
        term={setCursorPos=function()end,clearLine=function()end,getSize=function()return 39,13 end,write=function()end},
        print=function()end,
        parallel={waitForAll=function(telemetry,mine)mine();telemetry()end},
        sleep=function()error(sentinel)end
    }
    ok,err=run("drone/startup.lua",env,"dock",tostring(options.length or 18),options.target and tostring(options.target))
    assert(not ok and err==sentinel,tostring(err))
    assert(atDock() and heading==0,"Not at dock after mission")
    return packet,moves,unloaded,dug,supply
end
local dock,moves,unloaded,dug,supply = dockTest()
assert(dock.status=="COMPLETE" and dock.progress==18 and dock.ore==1)
assert(dock.docks==3 and unloaded==18 and dug==18 and dock.occupied==0)
assert(dock.fuel>=512 and moves>40 and supply<64)
dock,moves = dockTest({supply=0})
assert(dock.status=="DOCK_ERROR" and dock.detail:find("empty") and moves==0)
dock,moves = dockTest({noOutput=true})
assert(dock.status=="DOCK_ERROR" and dock.detail:find("missing") and moves==0)
dock,moves,unloaded,dug = dockTest({fullOutput=true})
assert(dock.status=="DOCK_ERROR" and dock.detail:find("full") and dock.occupied==15 and unloaded==0)
dock,moves,unloaded,dug,supply = dockTest({invalidFuel=true})
assert(dock.status=="DOCK_ERROR" and dock.detail:find("Invalid fuel") and moves==0 and supply==64)
dock,moves,unloaded = dockTest({blockReplay=true})
assert(dock.status=="RETURNED" and dock.detail:find("Resume") and unloaded==15)
dock,moves,unloaded = dockTest({length=1,target=76})
assert(dock.status=="COMPLETE" and moves==6 and unloaded==2)
print("HIVE smoke, mining, and docking tests passed")
