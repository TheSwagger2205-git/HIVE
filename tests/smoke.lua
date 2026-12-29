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
-- A fresh computer with an unrelated ID must not pretend to be drone 08.
local pendingLabel,pendingPacket,pendingHeader,row
ok,err=run("drone/startup.lua",{
    turtle={getItemCount=function()return 0 end,getFuelLevel=function()return 500 end,getFuelLimit=function()return 20000 end},
    peripheral=peripheralMock,gps={locate=function()return 710,77,-4934 end},
    os={getComputerLabel=function()return pendingLabel end,setComputerLabel=function(label)pendingLabel=label end,getComputerID=function()return 8 end},
    rednet={open=function()end,broadcast=function(data)pendingPacket=data end},
    term={setCursorPos=function(_,y)row=y end,clearLine=function()end,getSize=function()return 39,13 end,write=function(v)if row==1 then pendingHeader=v end end},
    print=function()end,sleep=function()error(sentinel)end
})
assert(not ok and err==sentinel,tostring(err))
assert(pendingLabel=="DRONE-PENDING" and pendingPacket.name=="DRONE-PENDING" and pendingHeader:find("DRONE-PENDING",1,true))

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
local events,commands = 0,{}
local zoneReply
local entryReplies={}
local identityReplies={}
local blockReplies={}
local hqDisk,hqSerialized={},{}
local function cloneHQ(v)
    if type(v)~="table" then return v end
    local r={};for k,item in pairs(v)do r[k]=cloneHQ(item)end;return r
end
packet.remote,packet.hq,packet.busy=true,11,false
local hqEnv = {
    peripheral = controllerPeripheral,
    colors = {black = 1, white = 2, lime = 3, gray = 4, red = 5, yellow = 6, lightGray = 7, cyan=8, orange=9},
    os = {
        clock=function()return tick end,getComputerID=function()return 11 end,
        startTimer=function()return 1 end,
        pullEvent=function()
            events=events+1
            if events==1 then return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==2 then return "rednet_message",9,{type="zone",zone={name="MINE-01",minX=700,maxX=731,minY=57,maxY=63,minZ=-4916,maxZ=-4885}},"HIVE.mine.v1" end
            if events==3 then return "monitor_touch","left",32,14 end -- shaft +5
            if events==4 then return "monitor_touch","left",26,16 end -- EXP toggle
            if events==5 then return "monitor_touch","left",1,15 end -- deploy
            if events==6 then return "rednet_message",42,{type="ack",request=commands[1].request,accepted=true,detail="Deploy accepted"},"HIVE.control.v1" end
            if events==7 then packet.busy=true;packet.status="MINING";return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==8 then return "monitor_touch","left",12,15 end -- pause
            if events==9 then return "monitor_touch","left",22,15 end -- resume
            if events==10 then return "monitor_touch","left",12,16 end -- recall all
            if events==11 then packet.busy=false;packet.status="IDLE";return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==12 then return "monitor_touch","left",33,12 end -- switch to quarry
            if events==13 then return "monitor_touch","left",27,13 end -- bottom +1
            if events==14 then return "monitor_touch","left",32,14 end -- size +4
            if events==15 then return "monitor_touch","left",1,15 end -- deploy quarry
            if events==16 then return "rednet_message",9,{type="zone",zone={name="MINE-01",minX=700,maxX=731,minY=57,maxY=63,minZ=-4916,maxZ=-4885,entryX=715,entryY=78,entryZ=-4918}},"HIVE.mine.v1" end
            if events==17 then return "monitor_touch","left",42,1 end -- mines
            if events==18 then return "monitor_touch","left",1,11 end -- Y min -64
            if events==19 then return "monitor_touch","left",36,10 end -- entry editor
            if events==20 then return "monitor_touch","left",31,5 end -- X +1
            if events==21 then return "monitor_touch","left",27,6 end -- Y -1
            if events==22 then return "monitor_touch","left",31,7 end -- Z +1
            if events==23 then return "monitor_touch","left",1,11 end -- save
            if events==24 then return "monitor_touch","left",42,1 end -- back
            if events==25 then return "rednet_message",42,{type="zone_request",name="MINE-01"},"HIVE.mine.v1" end
            if events==26 then return "monitor_touch","left",42,1 end -- fleet
            if events==27 then return "rednet_message",42,{type="acquire",key="716:-4917",token="a"},"HIVE.entry.v1" end
            if events==28 then return "rednet_message",43,{type="acquire",key="716:-4917",token="b"},"HIVE.entry.v1" end
            if events==29 then return "rednet_message",42,{type="release",key="716:-4917",token="a"},"HIVE.entry.v1" end
            if events==30 then return "rednet_message",43,{type="acquire",key="716:-4917",token="b"},"HIVE.entry.v1" end
            if events==31 then return "monitor_touch","left",42,1 end -- mines
            if events==32 then return "monitor_touch","left",36,10 end -- entry editor
            if events==33 then return "monitor_touch","left",31,5 end -- X +1, unsafe while locked
            if events==34 then return "monitor_touch","left",1,11 end -- refuse save
            if events==35 then return "monitor_touch","left",9,11 end -- cancel
            if events==36 then return "monitor_touch","left",42,1 end -- fleet
            if events==37 then return "rednet_message",60,{type="register",role="gps"},"HIVE.identity.v1" end
            if events==38 then return "rednet_message",61,{type="register",role="gps"},"HIVE.identity.v1" end
            if events==39 then return "rednet_message",60,{type="register",role="gps"},"HIVE.identity.v1" end
            if events==40 then return "rednet_message",62,{type="register",role="mine"},"HIVE.identity.v1" end
            if events==41 then return "rednet_message",62,{type="register",role="mine"},"HIVE.identity.v1" end
            if events==42 then return "rednet_message",43,packet,"HIVE.telemetry.v1" end
            if events==43 then packet.status="WAIT_BLOCK";packet.blockedBlock="test:raw_stone";packet.busy=true;return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==44 then return "monitor_touch","left",1,12 end -- allow unknown block
            if events==45 then return "rednet_message",43,{type="query",block="test:raw_stone"},"HIVE.block.v1" end
            if events==46 then packet.blockedBlock="create:mechanical_press";return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==47 then return "monitor_touch","left",12,12 end -- block
            if events==48 then packet.status="IDLE";packet.busy=false;packet.blockedBlock=nil;return "rednet_message",42,packet,"HIVE.telemetry.v1" end
            if events==49 then tick=16;return "timer",1 end
            error(sentinel)
        end
    },
    print=function()end,
    rednet={
        open=function(side)assert(side=="left")end,
        host=function(protocol,name)assert(protocol=="HIVE.control.v1" and name=="HIVE-HQ")end,
        broadcast=function(msg,protocol)assert(protocol=="HIVE.mine.v1" and msg.type=="discover")end,
        send=function(id,msg,protocol)
            if protocol=="HIVE.entry.v1" then entryReplies[#entryReplies+1]=msg;return true end
            if msg.type=="identity" then identityReplies[id]=msg.name;return true end
            if protocol=="HIVE.block.v1" then blockReplies[#blockReplies+1]=msg;return true end
            assert(id==42)
            if protocol=="HIVE.mine.v1" then zoneReply=msg else assert(protocol=="HIVE.control.v1");commands[#commands+1]=msg end
            return true
        end
    },
    fs={
        exists=function(p)return hqDisk[p]~=nil end,
        open=function(p,mode)
            if mode=="w" then return {write=function(s)hqDisk[p]=s end,close=function()end} end
            return {readAll=function()return hqDisk[p]end,close=function()end}
        end,
        delete=function(p)hqDisk[p]=nil end,
        move=function(a,b)assert(hqDisk[a] and not hqDisk[b]);hqDisk[b]=hqDisk[a];hqDisk[a]=nil end
    },
    textutils={serialize=function(v)hqSerialized[#hqSerialized+1]=cloneHQ(v);return tostring(#hqSerialized)end,
        unserialize=function(s)return cloneHQ(hqSerialized[tonumber(s)])end}
}
ok,err=run("controller/startup.lua",hqEnv)
assert(not ok and err==sentinel,tostring(err))
local function frameContains(frame,value)
    return table.concat(frame,"\n"):find(value,1,true)~=nil
end
assert(frameContains(frames[1],"Waiting for drones"))
assert(frameContains(frames[2],"HIVE-001 | IDLE"))
assert(frameContains(frames[2],"Fuel: 500 | Slots: 1/16"))
assert(frameContains(frames[3],"Mine: MINE-01"))
assert(#blockReplies==3 and blockReplies[1].action=="allow" and blockReplies[2].action=="allow" and blockReplies[3].action=="block")
local blockMap=hqSerialized[tonumber(hqDisk["/hive/blocks.dat"])]
assert(blockMap["test:raw_stone"]=="allow" and blockMap["create:mechanical_press"]=="block")
assert(identityReplies[42]=="DRONE-01" and identityReplies[43]=="DRONE-02")
assert(identityReplies[60]=="GPS-01" and identityReplies[61]=="GPS-02" and identityReplies[62]=="MINE-02")
local nameMap=hqSerialized[tonumber(hqDisk["/hive/names.dat"])]
assert(nameMap.drone[42]=="DRONE-01" and nameMap.drone[43]=="DRONE-02" and nameMap.gps[61]=="GPS-02" and nameMap.mine[62]=="MINE-02")
assert(#commands==5 and commands[1].action=="DEPLOY" and commands[1].job.shaft==6 and commands[1].job.y==60 and commands[1].job.expand==true)
assert(commands[2].action=="PAUSE" and commands[3].action=="RESUME" and commands[4].action=="RECALL")
assert(commands[5].job.kind=="quarry" and commands[5].job.size==12 and commands[5].job.bottom==53 and commands[5].job.independent and commands[5].job.mine==nil and not commands[5].job.expand)
assert(frameContains(frames[#frames],"HIVE-001 | OFFLINE"))
assert(#entryReplies==4 and entryReplies[1].granted and not entryReplies[2].granted and entryReplies[3].granted and entryReplies[4].granted)
assert(hqSerialized[tonumber(hqDisk["/hive/entrances.dat"])]["716:-4917"].id==43)
assert(zoneReply and zoneReply.type=="zone" and zoneReply.zone.minY==-64 and zoneReply.zone.maxY==63 and zoneReply.zone.entryX==716 and zoneReply.zone.entryY==77 and zoneReply.zone.entryZ==-4917)
local persistedMine=hqSerialized[tonumber(hqDisk["/hive/mines.dat"])]["MINE-01"]
assert(persistedMine.minY==-64 and persistedMine.entryX==716 and persistedMine.entryY==77 and persistedMine.entryZ==-4917)
local refused=false
for _,frame in ipairs(frames) do if frameContains(frame,"Shaft occupied; recall and dock drones first") then refused=true end end
assert(refused,"Edited a locked shared shaft")
-- A fresh controller process must restore the same allocations, including
-- offline physical registry and GPS IDs; new numbers advance monotonically.
local restartEvents=0
hqEnv.os.pullEvent=function()
    restartEvents=restartEvents+1
    if restartEvents==1 then return "rednet_message",60,{type="register",role="gps"},"HIVE.identity.v1" end
    if restartEvents==2 then return "rednet_message",63,{type="register",role="gps"},"HIVE.identity.v1" end
    if restartEvents==3 then return "rednet_message",62,{type="register",role="mine"},"HIVE.identity.v1" end
    if restartEvents==4 then return "rednet_message",64,{type="register",role="mine"},"HIVE.identity.v1" end
    error(sentinel)
end
ok,err=run("controller/startup.lua",hqEnv)
assert(not ok and err==sentinel,tostring(err))
assert(identityReplies[60]=="GPS-01" and identityReplies[63]=="GPS-03" and identityReplies[62]=="MINE-02" and identityReplies[64]=="MINE-03")

local called
ok, err = run("gps/startup.lua", {
    peripheral = peripheralMock,
    print = function() end,
    shell = {run = function(...) called = {...} end}
}, "710", "77", "-4934")
assert(ok, tostring(err))
assert(table.concat(called, " ") == "gps host 710 77 -4934")
local gpsLabel,hostStarted,registered=nil,false,false
ok,err=run("gps/startup.lua",{
    peripheral=peripheralMock,print=function()end,
    os={getComputerLabel=function()return gpsLabel end,setComputerLabel=function(v)gpsLabel=v end,getComputerID=function()return 60 end,clock=function()return 0 end},
    shell={run=function(...) hostStarted=true;assert(table.concat({...}," ")=="gps host 710 77 -4934") end},
    rednet={open=function()end,lookup=function()return 11 end,send=function(id,msg,proto)assert(id==11 and msg.role=="gps" and proto=="HIVE.identity.v1");registered=true end,
        receive=function()return 11,{type="identity",role="gps",name="GPS-01"} end},
    parallel={waitForAny=function(host,naming)host();naming()end},sleep=function()error(sentinel)end
},"710","77","-4934")
assert(not ok and err==sentinel and hostStarted and registered and gpsLabel=="GPS-01","GPS naming interrupted host")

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
-- Automatic mine tests: GPS-bounded digs, dig-free transit, lane persistence.
local function autoTest(options)
    options=options or {}
    local homeX,homeY=options.shared and (options.sharedX or 2) or 0,options.deepStrip and 120 or 77
    local x,y,z,heading=homeX,homeY,0,0
    local fuel,supply,selected=0,(options.independent or options.deepStrip) and 20000 or 64,1
    local cargo,world={},{}
    local disk,serialized=options.disk or {}, options.serialized or {}
    local sequence=#serialized
    local packet,unloaded,dug,moves=nil,0,0,0
    local waiting,lookupCalls,inMission=0,0,false
    local acks,remotePaused={},false
    local zoneRequestTo=9
    local entryMsg,sharedHeld=nil,false
    local blockMsg,blockQueries=nil,0
    local zone={name="MINE-01",minX=-3,maxX=3,minY=76,maxY=78,minZ=3,maxZ=6}
    local mineY=77
    local qSize,qTop,qBottom,qStart=2,76,-64,3
    if options.shared then
        zone.entryX,zone.entryY,zone.entryZ=0,77,2
        zone.minY,zone.maxY,mineY=74,76,75
        sequence=sequence+1;serialized[sequence]={id=11};disk["/hive/hq.dat"]=tostring(sequence)
    end
    if options.deepStrip then zone.minY,zone.maxY,mineY=-64,-59,-59 end
    if options.independent then zone.minX,zone.maxX,zone.minY,zone.maxY,zone.minZ,zone.maxZ=-1,0,qBottom,qTop,qStart,qStart+qSize-1 end
    local unloadedAt=options.expand and 23 or (options.unloaded and 5 or nil)
    if options.offset then zone.minZ,zone.maxZ,zone.minY,zone.maxY,mineY=7,10,74,76,75 end
    local function key(a,b,c)return a..","..b..","..c end
    world[key(homeX,homeY+1,0)]={name="minecraft:chest"}
    world[key(homeX,homeY-1,0)]={name="minecraft:chest"}
    for a=-3,3 do
        for c=zone.minZ,zone.maxZ do world[key(a,mineY,c)]={name="minecraft:stone"} end
    end
    world[key(3,mineY,zone.minZ+1)]={name="minecraft:diamond_ore"}
    local edgeOre=key(4,mineY,zone.minZ+1)
    local edgeStone=key(0,mineY,zone.maxZ+1)
    world[edgeOre]={name="minecraft:diamond_ore"}
    world[edgeStone]={name="minecraft:stone"}
    if options.premined then
        for a=-3,3 do world[key(a,mineY,3)]=nil end
        for _,a in ipairs({-3,0,3}) do for c=3,6 do world[key(a,mineY,c)]=nil end end
        world[edgeOre]=nil
    end
    if options.quarry then
        for a=-1,1 do for c=3,5 do world[key(a,76,c)]={name="minecraft:stone"} end end
        world[key(0,76,4)]={name="minecraft:diamond_ore"}
        world[key(2,76,3)]={name="minecraft:stone"}
    end
    if options.independent then
        -- Clear air above footprint, then a 141-layer quarry with staggered bedrock.
        world={}
        world[key(homeX,homeY+1,0)]={name="minecraft:chest"};world[key(homeX,homeY-1,0)]={name="minecraft:chest"}
        for a=-1,0 do for c=3,4 do for b=qBottom,qTop do world[key(a,b,c)]={name="minecraft:stone"} end
            world[key(a,-64+(a+1)+(c-3),c)]={name="minecraft:bedrock"}
        end end
        world[key(1,76,3)]={name="minecraft:stone"};world[key(0,75,5)]={name="minecraft:stone"}
        world[key(0,0,3)]={name="minecraft:diamond_ore"}
    end
    if options.expand then
        for a=-3,3 do for c=7,22 do world[key(a,mineY,c)]={name="minecraft:stone"} end end
        world[key(4,mineY,8)]={name="minecraft:stone"} -- outside the expansion width
    end
    if options.longVein then
        for a=5,33 do world[key(a,mineY,zone.minZ+1)]={name="minecraft:diamond_ore"} end
    end
    if options.remoteBlock then world[key(0,mineY,3)]={name="test:unknown_rock"} end
    if options.shared then
        world[key(0,76,2)]={name="create:limestone"};world[key(0,75,2)]={name=options.shaftBedrock and "minecraft:bedrock" or options.shaftMachine and "create:mechanical_press" or options.shaftUnknown and "test:raw_stone" or "minecraft:stone"}
        world[key(1,76,2)]={name="minecraft:stone"}
    end
    if options.deepStrip then for b=mineY,homeY-1 do world[key(0,b,1)]={name="minecraft:stone"} end end
    if options.offset then world["0,76,1"]={name="minecraft:stone"} end
    if options.blocked then world["0,77,2"]={name="minecraft:stone"} end
    local function atDock()return x==homeX and y==homeY and z==0 end
    local function nextPos(dir)
        if dir==4 then return x,y+1,z end
        if dir==5 then return x,y-1,z end
        local dirs={{0,1},{-1,0},{0,-1},{1,0}}
        return x+dirs[heading+1][1],y,z+dirs[heading+1][2]
    end
    local function inspect(dir)
        local a,b,c=nextPos(dir)
        if unloadedAt and c>=unloadedAt then return false,"No block to inspect" end
        local block=world[key(a,b,c)]
        return block~=nil,block
    end
    local function dig(dir)
        local a,b,c=nextPos(dir)
        local k=key(a,b,c)
        if not world[k] then return false,"No block" end
        assert(world[k].name~="minecraft:bedrock","Attempted to dig bedrock")
        assert(not (options.loseGPS and z>=3 and waiting<2),"Dug while GPS was unavailable")
        local inside=a>=zone.minX and a<=zone.maxX and b>=zone.minY and b<=zone.maxY
            and c>=zone.minZ and c<=zone.maxZ
        local authorizedShaft=(options.shared and a==0 and c==2 or options.deepStrip and a==0 and c==1) and b>=mineY and b<homeY
        assert(inside or authorizedShaft or world[k].name:match("_ore$"),"Dug non-ore outside authorized zone/shaft")
        if options.expand and not world[k].name:match("_ore$") then
            assert(a>=-3 and a<=3 and b>=76 and b<=78 and c>=3,"Expansion changed width or near face")
        end
        for slot=1,16 do
            if not cargo[slot] then cargo[slot]=world[k].name;world[k]=nil;dug=dug+1;return true end
        end
        return false,"Full"
    end
    local function move(dir)
        local a,b,c=nextPos(dir)
        if unloadedAt and c>=unloadedAt then return false,"Cannot leave loaded world" end
        if fuel<=0 or inspect(dir) then return false,"Blocked or no fuel" end
        x,y,z=a,b,c;fuel=fuel-1;moves=moves+1
        if options.shared and z==2 and y~=homeY then assert(x==0 and sharedHeld,"Did not use locked shared shaft") end
        if options.remote then coroutine.yield("move") end
        return true
    end
    local function back()
        heading=(heading+2)%4
        local ok,err=move(0)
        heading=(heading+2)%4
        return ok,err
    end
    local mockTurtle={
        inspect=function()return inspect(0)end,inspectUp=function()return inspect(4)end,inspectDown=function()return inspect(5)end,
        dig=function()return dig(0)end,digUp=function()return dig(4)end,digDown=function()return dig(5)end,
        forward=function()return move(0)end,back=back,up=function()return move(4)end,down=function()return move(5)end,
        turnLeft=function()heading=(heading+3)%4;return true end,turnRight=function()heading=(heading+1)%4;return true end,
        getItemCount=function(slot)return cargo[slot or selected] and 1 or 0 end,
        select=function(slot)selected=slot;return true end,
        getFuelLevel=function()return fuel end,getFuelLimit=function()return 100000 end,
        dropUp=function()assert(atDock());if cargo[selected] then unloaded=unloaded+1;cargo[selected]=nil end;return true end,
        suckDown=function()assert(atDock());if supply<=0 then return false end;cargo[selected]="minecraft:coal";supply=supply-1;return true end,
        refuel=function(n)if cargo[selected]~="minecraft:coal" then return false end;if n==0 then return true end;cargo[selected]=nil;fuel=fuel+80;return true end,
        dropDown=function()assert(atDock());cargo[selected]=nil;supply=supply+1;return true end
    }
    local function clone(v)
        if type(v)~="table" then return v end
        local r={};for k,item in pairs(v)do r[k]=clone(item)end;return r
    end
    local currentLabel="HIVE-AUTO"
    local currentRow,header
    local env={
        turtle=mockTurtle,peripheral=peripheralMock,
        gps={locate=function()
            if (options.loseGPS and z>=3 or options.initialGPS and z==0) and waiting<2 then return nil end
            return x,y,z
        end},
        os={getComputerLabel=function()return currentLabel end,setComputerLabel=function(label)currentLabel=label end,clock=function()return 0 end,getComputerID=function()return 42 end},
        rednet={
            open=function()end,lookup=function(protocol,name)
                if protocol=="HIVE.control.v1" then assert(name=="HIVE-HQ");return 11 end
                assert(not options.independent,"Independent quarry queried a mine")
                assert(name=="MINE-01");lookupCalls=lookupCalls+1
                if options.registryDelay and lookupCalls<=2 then return nil end
                return 9
            end,
            send=function(id,msg,protocol)
                if protocol=="HIVE.control.v1" then acks[#acks+1]=msg
                elseif protocol=="HIVE.mine.v1" then assert(not options.independent,"Independent quarry requested a registry");zoneRequestTo=id
                elseif protocol=="HIVE.entry.v1" then
                    assert(options.shared and id==11)
                    entryMsg=msg;sharedHeld=msg.type=="acquire"
                elseif protocol=="HIVE.block.v1" then
                    assert(id==11);blockMsg=msg;blockQueries=blockQueries+1
                end
            end,
            receive=function(protocol)
                if protocol=="HIVE.control.v1" then return coroutine.yield("control") end
                if protocol=="HIVE.entry.v1" then return 11,{type="entry_reply",key=entryMsg.key,token=entryMsg.token,action=entryMsg.type,granted=true} end
                if protocol=="HIVE.block.v1" and options.remoteBlock then return nil end
                if protocol=="HIVE.block.v1" then return 11,{type="decision",block=blockMsg.block,action=options.shaftUnknown and "allow" or "block"} end
                return zoneRequestTo,{type="zone",zone=zone}
            end,
            broadcast=function(data)packet=data end
        },
        fs={
            exists=function(p)return disk[p]~=nil end,
            open=function(p,mode)
                if mode=="w" then return {write=function(s)disk[p]=s end,close=function()end} end
                return {readAll=function()return disk[p]end,close=function()end}
            end,
            delete=function(p)disk[p]=nil end,
            move=function(a,b)assert(disk[a] and not disk[b]);disk[b]=disk[a];disk[a]=nil end
        },
        textutils={
            serialize=function(v)sequence=sequence+1;serialized[sequence]=clone(v);return tostring(sequence)end,
            unserialize=function(s)return clone(serialized[tonumber(s)])end
        },
        term={setCursorPos=function(_,y)currentRow=y end,clearLine=function()end,getSize=function()return 39,13 end,write=function(v)if currentRow==1 then header=v end end},
        print=function()end,
        parallel={waitForAll=function(telemetry,mine)inMission=true;mine();inMission=false;telemetry()end},
        sleep=function()if options.remote then coroutine.yield("sleep") elseif inMission then waiting=waiting+1;assert(waiting<20,"Unexpected retry loop") else error(sentinel) end end
    }
    if options.remote then
        env.parallel.waitForAll=function(telemetry,control,job)
            local ctrl,worker,report=coroutine.create(control),coroutine.create(job),coroutine.create(telemetry)
            local function advance(co,...)
                local good,result=coroutine.resume(co,...)
                assert(good,tostring(result))
                return result
            end
            local function send(sender,action,request,mission)
                return advance(ctrl,sender,{type="command",action=action,request=request,job=mission})
            end
            assert(advance(ctrl)=="control")
            advance(ctrl,99,{type="identity",role="drone",name="DRONE-99"})
            assert(currentLabel=="HIVE-AUTO")
            advance(ctrl,11,{type="identity",role="drone",name="DRONE-01"})
            assert(currentLabel=="DRONE-01")
            send(99,"DEPLOY","spoof",{mine="MINE-01",y=mineY,shaft=1})
            assert(#acks==0,"Accepted command from unpaired sender")
            send(11,"DEPLOY","start",{mine="MINE-01",y=mineY,shaft=1})
            assert(acks[1] and acks[1].accepted)
            local recalled=false
            for _=1,1000 do
                advance(worker)
                advance(report)
                if options.remoteBlock then
                    if packet.status=="WAIT_BLOCK" and not recalled then
                        assert(packet.blockedBlock=="test:unknown_rock");send(11,"RECALL","recall");recalled=true
                    end
                elseif z>=3 and not remotePaused then
                    send(11,"PAUSE","pause")
                    local before=moves
                    advance(worker);advance(report)
                    assert(packet.status=="PAUSED" and moves==before,"Pause failed to stop movement")
                    send(11,"RESUME","resume")
                    remotePaused=true
                elseif z>=4 and remotePaused and not recalled then
                    send(11,"RECALL","recall");recalled=true
                end
                if packet.status=="RECALLED" and atDock() then error(sentinel) end
            end
            error("Remote mission did not recall")
        end
        ok,err=run("drone/startup.lua",env)
    elseif options.independent then
        ok,err=run("drone/startup.lua",env,"quarry","-",tostring(qTop),tostring(qBottom),tostring(qSize),tostring(qStart))
    elseif options.quarry then
        ok,err=run("drone/startup.lua",env,"quarry","MINE-01","77","76","3","1")
    else
        ok,err=run("drone/startup.lua",env,"auto","MINE-01",tostring(mineY),options.offset and tostring(options.offset) or "1",options.expand and "expand" or nil)
    end
    assert(not ok and err==sentinel,tostring(err))
    assert(atDock() and heading==0,"Auto did not return to home")
    if options.remote then assert(zoneRequestTo==11,"Paired drone did not request HQ bounds");assert(header and header:find("DRONE-01",1,true),"Terminal did not refresh assigned name") end
    if options.shaftMachine or options.shaftUnknown then assert(blockQueries==1,"Unknown block approval not cached") end
    if options.shared then
        assert(not sharedHeld,"Shaft lease not released after docking")
        assert(world[key(1,76,2)],"Excavated beside shaft")
        if not options.shaftBedrock and not options.shaftMachine then assert(not world[key(0,76,2)] and not world[key(0,75,2)],"Shared shaft not excavated") end
    end
    if options.expand then
        assert(not world[edgeStone],"Authorized forward section was not mined")
        assert(world[key(4,mineY,8)],"Expansion removed outside-width block")
    elseif not options.independent then assert(world[edgeStone],"Non-ore boundary block removed") end
    if packet.status=="ZONE_DONE" and dug>0 then assert(not world[edgeOre],"Connected boundary ore was missed") end
    if options.quarry then
        assert(world[edgeOre] and world[key(2,76,3)],"Quarry excavated outside its square")
        for a=-1,1 do for b=76,77 do for c=3,5 do assert(not world[key(a,b,c)],"Quarry left block inside footprint") end end end
    end
    if options.independent then
        assert(world[key(1,76,3)] and world[key(0,75,5)],"Independent quarry dug outside its footprint")
        for a=-1,0 do for c=3,4 do
            local floor=-64+(a+1)+(c-3)
            assert(world[key(a,floor,c)].name=="minecraft:bedrock")
            for b=floor+1,qTop do assert(not world[key(a,b,c)],"Quarry left block above bedrock") end
        end end
    end
    if options.offset then assert(world["0,76,1"],"Old shaft route was excavated") end
    return packet,dug,moves,disk,serialized,unloaded,waiting
end
local auto,dug,moves,disk,serialized,unloaded=autoTest()
assert(auto.status=="ZONE_DONE" and auto.lanes==3 and auto.lane==3 and auto.ore==2)
assert(dug>0 and unloaded==dug)
auto,dug,moves=autoTest({disk=disk,serialized=serialized})
assert(auto.status=="ZONE_DONE" and dug==0,"Finished lanes repeated")
auto,dug,moves,disk,serialized=autoTest({blocked=true})
assert(auto.status=="RETURNED" and dug==0 and auto.detail:find("blocked"))
auto,dug=autoTest({disk=disk,serialized=serialized})
assert(auto.status=="ZONE_DONE" and dug>0)
local retries
auto,dug,moves,disk,serialized,unloaded,retries=autoTest({loseGPS=true})
assert(auto.status=="ZONE_DONE" and auto.ore==2 and retries>=2,"GPS recovery did not resume mission")
auto,dug,moves,disk,serialized,unloaded,retries=autoTest({initialGPS=true,registryDelay=true})
assert(auto.status=="ZONE_DONE" and retries>=4,"Startup did not wait for GPS and registry")
auto,dug,moves=autoTest({offset=6})
assert(auto.status=="ZONE_DONE" and dug>0 and auto.lanes==3,"Configurable shaft mission failed")
auto,dug,moves=autoTest({longVein=true})
assert(auto.status=="ZONE_DONE" and auto.ore==31,"Long connected vein was not fully mined")
auto,dug,moves=autoTest({unloaded=true})
assert(auto.status=="OUT_OF_BOUNDS" and auto.detail:find("chunk 0,0",1,true),"Unloaded chunk was not reported")
auto,dug,moves=autoTest({remote=true})
assert(auto.status=="RECALLED" and dug>0 and auto.busy==false,"Remote recall did not end mission")
auto,dug,moves=autoTest({remote=true,remoteBlock=true})
assert(auto.status=="RECALLED" and dug==0 and not auto.blockedBlock,"Recall while awaiting block approval failed")
auto,dug,moves,disk,serialized=autoTest({expand=true})
assert(auto.status=="OUT_OF_BOUNDS" and auto.segment==2 and dug>48,"Expansion did not extend and stop at unloaded chunk")
local checkpoint=serialized[tonumber(disk["/hive/auto-progress.dat"])]
assert(checkpoint.segment==1 and checkpoint.nextLane==4,"Completed expansion checkpoint was not saved")
auto,dug,moves,disk,serialized=autoTest()
assert(auto.status=="ZONE_DONE")
auto,dug,moves,disk,serialized=autoTest({expand=true,premined=true,disk=disk,serialized=serialized})
assert(auto.status=="OUT_OF_BOUNDS" and auto.segment==2 and dug==48,"Migration did not start at the next section")
auto,dug,moves,disk,serialized=autoTest({quarry=true})
assert(auto.status=="QUARRY_DONE" and auto.ore==1 and dug==18 and auto.kind=="quarry" and auto.layers==2,"Quarry failed to excavate precise volume")
local qcheckpoint=serialized[tonumber(disk["/hive/quarry-progress.dat"])]
assert(qcheckpoint.nextLayer==2,"Quarry checkpoint not committed")
auto,dug,moves=autoTest({deepStrip=true})
assert(auto.status=="ZONE_DONE" and dug>0,"Deep strip mission failed")
auto,dug,moves=autoTest({shared=true})
assert(auto.status=="ZONE_DONE" and dug>0,"Shared entrance from offset dock failed")
auto,dug,moves=autoTest({shared=true,sharedX=-2})
assert(auto.status=="ZONE_DONE" and dug>0,"Shared entrance from second offset dock failed")
auto,dug,moves=autoTest({shared=true,shaftBedrock=true})
assert(auto.status=="BEDROCK" and dug==1,"Bedrock shaft did not return safely")
auto,dug,moves=autoTest({shared=true,shaftMachine=true})
assert(auto.status=="RETURNED" and dug==1 and auto.detail:find("create:mechanical_press"),"Denied Create machine not protected")
auto,dug,moves=autoTest({shared=true,shaftUnknown=true})
assert(auto.status=="ZONE_DONE" and dug>0,"Approved modded shaft block not mined")
auto,dug,moves,disk,serialized=autoTest({independent=true})
assert(auto.status=="QUARRY_DONE" and auto.layers==141 and auto.ore==1 and auto.detail:find("Bedrock reached in 4 columns"),"Independent bedrock quarry failed")
local qc=serialized[tonumber(disk["/hive/quarry-progress.dat"])]
assert(qc.nextColumn==4 and qc.bedrock==4,"Column checkpoint not saved")
-- Validate mine registry response and normalized corners.
local sent
ok,err=run("mine/startup.lua",{
    peripheral=peripheralMock,gps={locate=function()error("Registry must not require GPS")end},
    os={setComputerLabel=function()end},print=function()end,
    rednet={open=function()end,host=function(protocol,name)assert(name=="MINE-01")end,
        receive=function()if sent then error(sentinel) end;return 7,{type="discover"}end,
        send=function(id,msg)assert(id==7);sent=msg end}
},"MINE-01","3","78","6","-3","76","3")
assert(not ok and err==sentinel,tostring(err))
assert(sent.zone.minX==-3 and sent.zone.maxZ==6)
sent=nil
ok,err=run("mine/startup.lua",{
    peripheral=peripheralMock,gps={locate=function()return 717,77,-4917 end},
    os={setComputerLabel=function()end},print=function()end,
    rednet={open=function()end,host=function()end,receive=function()if sent then error(sentinel) end;return 7,{type="discover"}end,
        send=function(id,msg)sent=msg end}
},"MINE-01","713","-64","-4916","719","63","-4901","entrance","west")
assert(not ok and err==sentinel,tostring(err))
assert(sent.zone.entryX==716 and sent.zone.entryY==77 and sent.zone.entryZ==-4917)
sent=nil
local autoMineLabel
ok,err=run("mine/startup.lua",{
    peripheral=peripheralMock,print=function()end,
    os={getComputerLabel=function()return nil end,setComputerLabel=function(v)autoMineLabel=v end,clock=function()return 0 end},
    rednet={open=function()end,lookup=function()return 11 end,host=function(proto,name)assert(name=="MINE-02")end,
        receive=function(proto)if proto=="HIVE.identity.v1" then return 11,{type="identity",role="mine",name="MINE-02"} end;if sent then error(sentinel) end;return 7,{type="discover"} end,
        send=function(id,msg,proto)if proto=="HIVE.identity.v1" then assert(id==11 and msg.role=="mine") else sent=msg end end}
},"auto","713","-64","-4916","719","63","-4901")
assert(not ok and err==sentinel and sent.zone.name=="MINE-02" and autoMineLabel=="MINE-02","Automatic mine label failed")
print("HIVE smoke, mining, docking and GPS-zone tests passed")
