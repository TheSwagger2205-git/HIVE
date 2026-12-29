-- HIVE v0.7.3: bounded strip mining + face-connected vein following.
-- No automated movement on startup. Launch explicitly with mine LENGTH [Y] or dock LENGTH [Y].
assert(turtle, "This program must run on a turtle.")
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
assert(modem, "No wireless modem equipped.")
rednet.open(peripheral.getName(modem))

local name = os.getComputerLabel()
-- A computer ID is an internal network address, never its fleet number.
-- Use a neutral placeholder until HQ returns the persistent assigned label.
if not name or (name:match("^HIVE%-%d+$") and os.setComputerLabel) then
    name="DRONE-PENDING"
    os.setComputerLabel(name)
end

local mode, lengthArg, depthArg, shaftArg, expandArg, quarryShaftArg = ...
local quarryMode = mode == "quarry"
local independentQuarry = quarryMode and lengthArg == "-"
local quarryBottom,quarrySize=tonumber(shaftArg),tonumber(expandArg)
local autoExpand = not quarryMode and expandArg == "expand"
local shaftOffset = tonumber(shaftArg) or 1
if quarryMode then shaftOffset=tonumber(quarryShaftArg) or (independentQuarry and 2 or 1) end
local length, targetY = tonumber(lengthArg), tonumber(depthArg)
local autoMode = mode == "auto" or quarryMode
local dockMode = mode == "dock" or autoMode
local tracked, initialForward, zone, home, gpsMismatch
local shaftDig
local blockDecisions={}
local blockProtocol="HIVE.block.v1"
local gpsKnown = true
local hqID, pendingJob, jobRunning, pauseRequested, recallRequested
local entryKey,entryToken,entryHeld,entrySerial
local acquireEntry,releaseEntry
local controlProtocol = "HIVE.control.v1"
local onIdlePosition
local autoPath = "/hive/auto-progress.dat"
local homePath = "/hive/home.dat"
local protocol = "HIVE.telemetry.v1"
local state = {status = "IDLE", detail = "Awaiting mission", ore = 0, blocks = 0,
    progress = 0, length = 0, docks = 0, lane = 0, lanes = 0, segment = 0, mine = nil}
local function round(n) return math.floor(n + 0.5) end
local function slots()
    local occupied = 0
    for slot = 1, 16 do
        if turtle.getItemCount(slot) > 0 then occupied = occupied + 1 end
    end
    return occupied
end

local function telemetry()
    while true do
        local x, y, z
        if autoMode then
            if tracked and not gpsMismatch and gpsKnown then x,y,z = tracked.x,tracked.y,tracked.z end
        else
            x,y,z = gps.locate(2)
            if x then x,y,z = round(x),round(y),round(z) end
        end
        if not mode and not autoMode and onIdlePosition and x then onIdlePosition({x=x,y=y,z=z}) end
        local fuel, occupied = turtle.getFuelLevel(), slots()
        rednet.broadcast({
            version = 1, name = os.getComputerLabel() or name, smartName=true,
            status = state.status, detail = state.detail, blockedBlock=state.blockedBlock,
            gps = x ~= nil, x = x, y = y, z = z,
            fuel = fuel, fuelLimit = turtle.getFuelLimit(), occupied = occupied,
            ore = state.ore, blocks = state.blocks,
            progress = state.progress, length = state.length, docks = state.docks,
            mine = state.mine, lane = state.lane, lanes = state.lanes,
            segment = state.segment or 0, expanding = autoExpand,
            kind = state.kind or "strip", layers = state.layers or 0, independent = independentQuarry,
            homeX=home and home.x,homeY=home and home.y,homeZ=home and home.z,
            remote = hqID ~= nil, hq = hqID, busy = jobRunning == true
        }, protocol)
        local pos = x and string.format("%d, %d, %d", x, y, z) or "GPS unavailable"
        local width, height = term.getSize()
        -- Refresh the actual label, including the first HQ assignment, rather
        -- than leaving the provisional startup banner on the terminal.
        local liveName=os.getComputerLabel() or name
        term.setCursorPos(1,1);term.clearLine()
        term.write(("HIVE v0.7.3 | "..liveName):sub(1,width))
        if height>=2 then
            term.setCursorPos(1,2);term.clearLine()
            term.write((liveName=="DRONE-PENDING" and "Waiting for HQ name" or "Hold Ctrl+T to stop"):sub(1,width))
        end
        if height>=3 then term.setCursorPos(1,3);term.clearLine() end
        term.setCursorPos(1,4)
        local lines = {
            "Position: " .. pos,
            "Fuel: " .. tostring(fuel) .. " | Slots: " .. occupied .. "/16",
            "Status: " .. state.status,
            "Ore: " .. state.ore .. " | Tunnel: " .. state.progress .. "/" .. state.length,
            "Docks: " .. state.docks .. " | Lane: " .. state.lane .. "/" .. state.lanes,
            state.detail
        }
        for i, line in ipairs(lines) do
            if i + 3 <= height then
                term.setCursorPos(1, i + 3)
                term.clearLine()
                term.write(line:sub(1, width))
            end
        end
        sleep(2)
    end
end

local function hasTag(block, tags)
    for _, tag in ipairs(tags) do
        if (block.tags or {})[tag] then return true end
    end
    return false
end

local function isOre(block)
    if not block or type(block.name) ~= "string" then return false end
    for tag, enabled in pairs(block.tags or {}) do
        if enabled and (tag == "c:ores" or tag:match("^c:ores/") or
            tag == "forge:ores" or tag:match("^forge:ores/") or
            tag:match("^minecraft:.*_ores$")) then return true end
    end
    return block.name:match("_ore$") ~= nil or block.name == "minecraft:ancient_debris"
end

local natural = {}
for _, block in ipairs({
    "stone", "deepslate", "cobbled_deepslate", "granite", "diorite", "andesite",
    "tuff", "calcite", "dripstone_block", "dirt", "coarse_dirt", "rooted_dirt",
    "grass_block", "gravel", "sand", "red_sand", "sandstone", "red_sandstone",
    "clay", "mud", "netherrack", "basalt", "blackstone", "soul_sand", "soul_soil",
    "end_stone", "terracotta", "smooth_basalt"
}) do natural["minecraft:" .. block] = true end
-- Create's raw naturally generated stone blocks (not processed variants).
for _,block in ipairs({"limestone","scoria","asurine","crimsite","ochrum","veridium"}) do natural["create:"..block]=true end

local function hazard(block)
    if not block then return false end
    return block.name == "minecraft:lava" or block.name == "minecraft:water" or
        block.name == "minecraft:bedrock" or (block.state or {}).waterlogged == true or
        hasTag(block, {"minecraft:lava", "minecraft:water"})
end

local function hardProtected(block)
    local n=block.name
    return type(n)~="string" or hazard(block) or n:match("^computercraft:")~=nil or n=="minecraft:chest" or n=="minecraft:trapped_chest"
        or n=="minecraft:barrel" or n=="minecraft:ender_chest" or n:match("shulker_box$")~=nil
end
local function canDig(block, oreOnly)
    if hardProtected(block) then return false end
    if isOre(block) then return true end
    if oreOnly then return false end
    return natural[block.name] or hasTag(block, {
        "minecraft:base_stone_overworld", "minecraft:base_stone_nether",
        "c:stones", "forge:stone"
    })
end

-- Relative directions: 0 initial heading, 1 right, 2 behind, 3 left, 4 up, 5 down.
-- No absolute heading is assumed. The reverse of each successful move is known.
local heading = 0
local trail = {}
local margin, initialVeinAllowance = 12, 6
local fuelGoal, maxServices, serviceBaseline = 512, 128, 0
local serviceAndResume
local dockFailure
local function position()
    local x,y,z = gps.locate(4)
    gpsKnown = x ~= nil and y ~= nil and z ~= nil
    if not gpsKnown then return nil end
    return {x=round(x), y=round(y), z=round(z)}
end
-- A transient GPS outage is not a movement error. Stay still, publish
-- WAIT_GPS, and keep retrying indefinitely until a fix returns.
local function waitPosition(cancelable)
    local savedStatus,savedDetail=state.status,state.detail
    while true do
        if cancelable and recallRequested then return nil end
        local p=position()
        if p then
            state.status,state.detail=savedStatus,savedDetail
            return p
        end
        state.status,state.detail="WAIT_GPS",recallRequested and "Recall pending; waiting for GPS" or "Waiting for GPS hosts; stationary"
        sleep(2)
    end
end
local function same(a,b)
    return a and b and a.x==b.x and a.y==b.y and a.z==b.z
end
local function offsets(dir)
    if dir == 4 then return 0,1,0 end
    if dir == 5 then return 0,-1,0 end
    local fx,fz=initialForward.x,initialForward.z
    if dir==0 then return fx,0,fz end
    if dir==1 then return -fz,0,fx end
    if dir==2 then return -fx,0,-fz end
    return fz,0,-fx
end
local function predicted(dir)
    local dx,dy,dz=offsets(dir)
    return {x=tracked.x+dx,y=tracked.y+dy,z=tracked.z+dz}
end
local function noteMove(dir)
    if autoMode and initialForward then tracked=predicted(dir) end
end
local function inZone(p)
    return p and zone and p.x>=zone.minX and p.x<=zone.maxX
        and p.y>=zone.minY and p.y<=zone.maxY and p.z>=zone.minZ and p.z<=zone.maxZ
end
local function inDigZone(p)
    return inZone(p) or (p and shaftDig and p.x==shaftDig.x and p.z==shaftDig.z
        and p.y>=shaftDig.bottom and p.y<shaftDig.top)
end
local function verifyPosition()
    if not autoMode then return true end
    local actual=waitPosition()
    if not same(actual,tracked) then
        gpsMismatch=true
        return false,"GPS mismatch: manual recovery"
    end
    return true
end
local function safeDig(dir, oreOnly)
    if not autoMode then return true end
    local ok,err=verifyPosition()
    if not ok then return false,err end
    if not oreOnly and not inDigZone(predicted(dir)) then return false,"Mining boundary reached" end
    return true
end

-- CC:Tweaked refuses to move into an unloaded destination. Only classify
-- explicit chunk-loading failures; generic obstruction is not an unloaded chunk.
local function isOutOfBounds(reason)
    return type(reason)=="string" and reason:find("OUT_OF_BOUNDS:",1,true)~=nil
end
local function moveFailure(reason,dir,fallback)
    local msg=tostring(reason or fallback or "Movement failed")
    local lower=msg:lower()
    if lower:find("cannot leave loaded world",1,true)
        or lower:find("unloaded chunk",1,true)
        or lower:find("chunk is not loaded",1,true) then
        local dest
        if autoMode and initialForward and tracked and dir~=nil then
            dest=predicted(dir)
        end
        if dest then
            return ("OUT_OF_BOUNDS: chunk %d,%d"):format(math.floor(dest.x/16),math.floor(dest.z/16))
        end
        return "OUT_OF_BOUNDS: unloaded chunk"
    end
    return msg
end
local function failureStatus(reason,default)
    if isOutOfBounds(reason) then return "OUT_OF_BOUNDS" end
    if reason=="Protected: minecraft:bedrock" then return "BEDROCK" end
    return default
end

local function face(dir)
    while heading ~= dir do
        if (dir - heading) % 4 == 3 then
            local ok, err = turtle.turnLeft()
            if not ok then return false, err or "Turn failed" end
            heading = (heading + 3) % 4
        else
            local ok, err = turtle.turnRight()
            if not ok then return false, err or "Turn failed" end
            heading = (heading + 1) % 4
        end
    end
    return true
end
local function methods(dir)
    if dir == 4 then return turtle.inspectUp, turtle.digUp, turtle.up end
    if dir == 5 then return turtle.inspectDown, turtle.digDown, turtle.down end
    return turtle.inspect, turtle.dig, turtle.forward
end
local function orient(dir)
    if dir < 4 then return face(dir) end
    return true
end
-- Cooperative controls are checked only between turtle operations. Return
-- movements never wait on PAUSE; RECALL must be able to unwind the trail.
local function controlGate()
    if recallRequested then return false,"Recall requested" end
    local waited=false
    if pauseRequested then
        waited=true
        local savedStatus,savedDetail=state.status,state.detail
        state.status,state.detail="PAUSED","Paused by headquarters"
        while pauseRequested and not recallRequested do sleep(0.5) end
        state.status,state.detail=savedStatus,savedDetail
    end
    if recallRequested then return false,"Recall requested" end
    return true,nil,waited
end
local function ready()
    local fuel = turtle.getFuelLevel()
    -- One outbound move now, all breadcrumb moves back, plus a buffer.
    if fuel ~= "unlimited" and fuel < #trail + 2 + margin then
        return false, "Low fuel: reserving return"
    end
    if slots() >= 15 then return false, "Inventory nearly full" end
    return true
end

local function reserve()
    local ok, reason = controlGate()
    if not ok then return false,reason end
    ok, reason = ready()
    if ok or not dockMode then return ok, reason end
    ok, reason = serviceAndResume(reason)
    if not ok then return false, reason end
    return ready()
end

-- Unknown blocks inside an authorized excavation wait for a fleet-wide HQ
-- decision. Known hazards and infrastructure cannot be overridden here.
local function digPermission(block,oreOnly,mayWait)
    if canDig(block,oreOnly) then return true end
    local id=block.name
    if hardProtected(block) or oreOnly or not autoMode or not hqID then return false,"Protected: "..id end
    if blockDecisions[id]=="allow" then return true end
    if blockDecisions[id]=="block" then return false,"Blocked by HQ: "..id end
    if not mayWait then return false,"Block changed; retry: "..id end
    local status,detail=state.status,state.detail
    state.blockedBlock=id
    local function finish(ok,reason)
        state.blockedBlock=nil;state.status,state.detail=status,detail
        return ok,reason
    end
    while true do
        local ok,err=controlGate()
        if not ok then return finish(false,err) end
        state.status,state.detail="WAIT_BLOCK","Decision required: "..id
        rednet.send(hqID,{type="query",block=id},blockProtocol)
        local deadline=os.clock()+4
        while os.clock()<deadline do
            local sender,msg=rednet.receive(blockProtocol,math.max(0,deadline-os.clock()))
            if not sender then break end
            if sender==hqID and type(msg)=="table" and msg.type=="decision" and msg.block==id
                and (msg.action=="allow" or msg.action=="block") then
                blockDecisions[id]=msg.action
                if msg.action=="allow" then return finish(true) end
                return finish(false,"Blocked by HQ: "..id)
            end
        end
        sleep(1)
    end
end

local function step(dir, oreOnly)
    if autoMode and not oreOnly and not inDigZone(predicted(dir)) then return false, "Mining boundary reached" end
    local enough, reason = reserve()
    if not enough then return false, reason end
    local ok, err = orient(dir)
    if not ok then return false, err end
    local inspect, dig, move = methods(dir)
    local present, block = inspect()
    if oreOnly and (not present or not isOre(block)) then return false, "Ore disappeared" end
    local minedOre = false
    -- At most four digs handle falling gravel without unlimited excavation.
    for attempt = 1, 4 do
        if not present then break end
        local permitted,why=digPermission(block,oreOnly,true)
        if not permitted then return false,why end
        enough, reason = reserve()
        if not enough then return false, reason end
        -- A service trip can change the world while away. Recheck before digging.
        present, block = inspect()
        if not present then break end
        local permitted,why=digPermission(block,oreOnly,true)
        if not permitted then return false,why end
        ok, err = safeDig(dir, oreOnly)
        if not ok then return false, err end
        local waited
        ok, err, waited = controlGate()
        if not ok then return false, err end
        if waited then
            ok,err=safeDig(dir,oreOnly)
            if not ok then return false,err end
        end
        -- GPS lookup may yield; inspect again right before the dig. Outside the
        -- cuboid only a currently recognized ore may be broken, never host rock.
        present, block = inspect()
        if not present then break end
        local permitted,why=digPermission(block,oreOnly,false)
        if not permitted then return false,why end
        ok, err = dig()
        if not ok then return false, moveFailure(err,dir,"Dig failed") end
        state.blocks = state.blocks + 1
        if isOre(block) then state.ore = state.ore + 1; minedOre = true end
        present, block = inspect()
    end
    if present then return false, "Repeated falling/blocked block" end
    if oreOnly and not minedOre then return false, "Ore disappeared" end
    ok, err = safeDig(dir, oreOnly)
    if not ok then return false, err end
    local waited
    ok, err, waited = controlGate()
    if not ok then return false, err end
    if waited then
        ok,err=safeDig(dir,oreOnly)
        if not ok then return false,err end
    end
    ok, err = move()
    if not ok then return false, moveFailure(err,dir,"Move failed") end
    noteMove(dir)
    trail[#trail + 1] = dir
    return true
end

local function reverseOne()
    if gpsMismatch then return false, "GPS mismatch: manual recovery" end
    local dir = trail[#trail]
    if dir == nil then return true end
    local back = dir == 4 and 5 or dir == 5 and 4 or (dir + 2) % 4
    local ok, err = orient(back)
    if not ok then return false, err end
    local inspect, _, move = methods(back)
    if inspect() then return false, "Return route obstructed" end
    ok, err = move()
    if not ok then return false, moveFailure(err,back,"Return move failed") end
    noteMove(back)
    trail[#trail] = nil
    return true
end

-- A docking bay has an output chest above and a fuel chest below.
-- Only explicitly supported containers can be used, to avoid ejecting items into air.
local containers = {
    ["minecraft:chest"] = true, ["minecraft:trapped_chest"] = true,
    ["minecraft:barrel"] = true
}
local function isContainer(inspect)
    local present, block = inspect()
    return present and block and containers[block.name] == true
end
local function checkDock()
    if not isContainer(turtle.inspectUp) then return false, "Output chest missing above" end
    if not isContainer(turtle.inspectDown) then return false, "Fuel chest missing below" end
    return true
end

local function serviceDock()
    if #trail ~= 0 then return false, "Not at launch dock" end
    if autoMode then
        local actual = waitPosition()
        if not same(actual, home) then
            dockFailure = "Cannot verify registered dock GPS"
            return false, dockFailure
        end
    end
    local ok, err = checkDock()
    if not ok then dockFailure = err; return false, err end
    if state.docks - serviceBaseline >= maxServices then
        dockFailure = "Dock service limit reached"
        return false, dockFailure
    end

    state.status, state.detail = "UNLOADING", "Depositing all cargo"
    for slot = 1, 16 do
        if turtle.getItemCount(slot) > 0 then
            if not isContainer(turtle.inspectUp) then
                dockFailure = "Output chest missing"
                return false, dockFailure
            end
            turtle.select(slot)
            turtle.dropUp()
            if turtle.getItemCount(slot) > 0 then
                dockFailure = "Output chest full"
                return false, dockFailure
            end
        end
    end

    state.status, state.detail = "REFUELLING", "Fuel target: " .. fuelGoal
    turtle.select(1)
    if turtle.getFuelLevel() ~= "unlimited" then
        local attempts = 0
        while turtle.getFuelLevel() < fuelGoal do
            attempts = attempts + 1
            if attempts > 2048 then
                dockFailure = "Fuel attempt limit reached"
                return false, dockFailure
            end
            if not isContainer(turtle.inspectDown) then
                dockFailure = "Fuel chest missing"
                return false, dockFailure
            end
            if turtle.getItemCount(1) ~= 0 then
                dockFailure = "Fuel slot not empty"
                return false, dockFailure
            end
            if not turtle.suckDown(1) then
                dockFailure = "Fuel chest empty"
                return false, dockFailure
            end
            if not turtle.refuel(0) then
                -- Return unsuitable fuel only into a recognized container.
                if isContainer(turtle.inspectDown) then turtle.dropDown() end
                dockFailure = "Invalid fuel in bottom chest"
                return false, dockFailure
            end
            local before = turtle.getFuelLevel()
            if not turtle.refuel(1) or turtle.getFuelLevel() <= before then
                if turtle.getItemCount(1) > 0 and isContainer(turtle.inspectDown) then
                    turtle.dropDown()
                end
                dockFailure = "Refuel failed"
                return false, dockFailure
            end
            -- Fuel containers (e.g. a lava bucket) may leave an empty container.
            if turtle.getItemCount(1) > 0 then
                if not isContainer(turtle.inspectDown) then
                    dockFailure = "Fuel chest missing"
                    return false, dockFailure
                end
                turtle.dropDown()
                if turtle.getItemCount(1) > 0 then
                    dockFailure = "Cannot return fuel container"
                    return false, dockFailure
                end
            end
        end
    end
    state.docks = state.docks + 1
    return true
end

-- Travel along an existing path without digging. Record only successful moves.
local function clearMove(dir)
    local permitted,why=controlGate()
    if not permitted then return false,why end
    if gpsMismatch then return false, "GPS mismatch: manual recovery" end
    local ok, err = orient(dir)
    if not ok then return false, err end
    local inspect, _, move = methods(dir)
    if inspect() then return false, "Clear route blocked" end
    ok, err = move()
    if not ok then return false, moveFailure(err,dir,"Clear move failed") end
    noteMove(dir)
    trail[#trail + 1] = dir
    return true
end

serviceAndResume = function(reason)
    local savedStatus, savedDetail, savedHeading = state.status, state.detail, heading
    local hadEntry=entryHeld
    local permitted,why=acquireEntry(false)
    if not permitted then return false,why end
    local savedTrail = {}
    for i, dir in ipairs(trail) do savedTrail[i] = dir end
    state.status, state.detail = "RETURNING", reason
    while #trail > 0 do
        local ok, err = reverseOne()
        if not ok then return false, err end
    end
    local ok, err = face(0)
    if not ok then return false, err end
    -- Long connected veins may exceed the original fuel estimate. Raise the
    -- dock target enough for replay, another step, and a complete return.
    local limit = turtle.getFuelLimit()
    if limit ~= "unlimited" then
        local required = 2 * #savedTrail + margin + 2
        if limit < required then return false, "Vein exceeds fuel capacity" end
        fuelGoal = math.max(fuelGoal, math.min(limit, required + 64))
    end
    ok, err = serviceDock()
    if not ok then return false, err end

    if recallRequested then return false,"Recall requested" end
    state.status, state.detail = "RESUMING", "Retracing " .. #savedTrail .. " moves"
    for _, dir in ipairs(savedTrail) do
        ok, err = ready()
        if not ok then return false, err end
        ok, err = clearMove(dir)
        if not ok then return false, "Resume: " .. err end
    end
    ok, err = face(savedHeading)
    if not ok then return false, err end
    if not hadEntry then releaseEntry() end
    state.status, state.detail = savedStatus, savedDetail
    return true
end

-- Iterative depth-first traversal: no fixed vein depth or ore count.
-- Only face-connected, currently recognized ores are entered; keep breadcrumbs
-- for docking and return, without mining ordinary blocks beyond the zone.
local function scan()
    local stack = {{nextDir = 0}}
    while #stack > 0 do
        local allowed,why=controlGate()
        if not allowed then return false,why end
        local frame = stack[#stack]
        if frame.nextDir >= 6 then
            stack[#stack] = nil
            if #stack > 0 then
                local ok, err = reverseOne()
                if not ok then return false, err end
            end
        else
            local dir = frame.nextDir
            frame.nextDir = dir + 1
            local ok, err = orient(dir)
            if not ok then return false, err end
            local inspect = methods(dir)
            local present, block = inspect()
            if present and isOre(block) and not hazard(block) then
                ok, err = step(dir, true)
                if ok then
                    stack[#stack + 1] = {nextDir = 0}
                elseif err ~= "Ore disappeared" then
                    return false, err
                end
            end
        end
    end
    return true
end

local function mine(startY)
    local reason
    state.length = length
    if dockMode then
        -- Enough for the deepest possible breadcrumb route and one more move.
        local required = 2 * (1 + startY - targetY + length + initialVeinAllowance) + margin + 2
        fuelGoal = math.max(512, required)
        local limit = turtle.getFuelLimit()
        if limit ~= "unlimited" then
            if limit < required then
                state.status, state.detail = "DOCK_ERROR", "Fuel capacity too low"
                return
            end
            fuelGoal = math.min(fuelGoal, limit)
        end
        local ok, err = serviceDock()
        if not ok then
            state.status, state.detail = failureStatus(err,"DOCK_ERROR"), err
            return
        end
        state.status, state.detail = "DEPLOYING", "Leaving docking bay"
        -- Step into a clear lane first: never descend through the fuel chest.
        ok, err = ready()
        if ok then ok, err = clearMove(0) end
        if not ok then
            state.status, state.detail = "DOCK_ERROR", err
            return
        end
    end
    if targetY and targetY < startY then
        state.status, state.detail = "DEPLOYING", "Descending to Y " .. targetY
        for _ = 1, startY - targetY do
            local ok, err = step(5, false)
            if not ok then reason = err; break end
        end
    end
    if not reason then
        state.status, state.detail = "MINING", "Scanning tunnel"
        -- Scan at the target level, including the initial cell, before moving.
        local ok, err = scan()
        if not ok then reason = err end
        for i = 1, length do
            if reason then break end
            ok, err = step(0, false)
            if not ok then reason = err; break end
            state.progress = i
            ok, err = scan()
            if not ok then reason = err; break end
        end
    end

    state.status, state.detail = "RETURNING", reason or "Mission complete"
    while #trail > 0 do
        local ok, err = reverseOne()
        if not ok then
            state.status, state.detail = failureStatus(err,"BLOCKED"), err
            print("Manual recovery needed: " .. err)
            return
        end
    end
    local ok, err = face(0)
    if not ok then
        state.status, state.detail = "BLOCKED", err
        return
    end
    if dockMode then
        if dockFailure then
            state.status, state.detail = "DOCK_ERROR", dockFailure
            return
        end
        local serviced, serviceErr = serviceDock()
        if not serviced then
            state.status, state.detail = "DOCK_ERROR", serviceErr
            return
        end
    end
    state.status = reason and failureStatus(reason,"RETURNED") or "COMPLETE"
    state.detail = reason or (dockMode and "Docked; cargo unloaded" or "Back at launch position")
end

-- Persistent home and lane checkpoints. Interrupted motion never resumes blindly.
local function readData(path)
    local source = fs.exists(path) and path or (fs.exists(path..".bak") and path..".bak")
    if not source then return nil end
    local f=assert(fs.open(source,"r"))
    local body=f.readAll(); f.close()
    local data=textutils.unserialize(body)
    assert(type(data)=="table","Corrupt HIVE state: "..source)
    return data
end
local function saveData(path,data)
    local tmp,bak=path..".tmp",path..".bak"
    local f=assert(fs.open(tmp,"w"))
    f.write(textutils.serialize(data)); f.close()
    if fs.exists(path) then
        if fs.exists(bak) then fs.delete(bak) end
        fs.move(path,bak)
    end
    fs.move(tmp,path)
end
local activePath="/hive/auto-active.dat"
local function validPoint(p)
    return type(p)=="table" and type(p.x)=="number" and type(p.y)=="number" and type(p.z)=="number"
end
local function registerHome(fix)
    home=readData(homePath)
    if home then
        assert(validPoint(home),"Invalid saved dock")
        return home
    end
    if not checkDock() then return nil end
    local p=fix or position()
    if p then saveData(homePath,p); home=p end
    return home
end

local function getZone(mineName)
    local protocol="HIVE.mine.v1"
    local function request(id)
        rednet.send(id,{type="zone_request",name=mineName},protocol)
        local deadline=os.clock()+5
        while os.clock()<deadline do
            local sender,msg=rednet.receive(protocol,math.max(0,deadline-os.clock()))
            if not sender then break end
            if sender==id and type(msg)=="table" then
                if msg.type=="zone_missing" and msg.name==mineName then return nil,"missing" end
                if msg.type=="zone" and type(msg.zone)=="table" and msg.zone.name==mineName then
                    local q=msg.zone
                    for _,k in ipairs({"minX","maxX","minY","maxY","minZ","maxZ"}) do
                        local n=q[k]
                        assert(type(n)=="number" and n==math.floor(n) and math.abs(n)<math.huge,
                            "Invalid mine bounds")
                    end
                    assert(q.minX<=q.maxX and q.minY<=q.maxY and q.minZ<=q.maxZ
                        and q.maxX-q.minX<256 and q.maxZ-q.minZ<256
                        and q.minY>=-64 and q.maxY<=319,"Invalid mine extent")
                    if q.entryX~=nil or q.entryY~=nil or q.entryZ~=nil then
                        for _,k in ipairs({"entryX","entryY","entryZ"}) do
                            local n=q[k];assert(type(n)=="number" and n==math.floor(n) and math.abs(n)<=29999999,"Invalid entrance")
                        end
                        assert(q.entryY>=-64 and q.entryY<=319,"Invalid entrance Y")
                    end
                    return q
                end
            end
        end
        return nil,"timeout"
    end
    -- HQ-managed definitions are authoritative for a paired drone. Only use
    -- an external registry when HQ explicitly says the name is not managed.
    if not hqID then
        local saved=readData("/hive/hq.dat")
        if saved and type(saved.id)=="number" then hqID=saved.id end
    end
    if hqID then
        local q,why=request(hqID)
        if q then return q end
        if why~="missing" then return nil,"HQ mine registry offline" end
    end
    local id=rednet.lookup(protocol,mineName)
    if not id then return nil,"Mine registry offline: "..mineName end
    local q=request(id)
    if q then return q end
    return nil,"Mine registry did not respond"
end

-- A shared entrance lease covers only transit. Each distinct mining level
-- may operate concurrently after its drone clears the common corridor.
local entryProtocol="HIVE.entry.v1"
local function entryRequest(action,atDock)
    rednet.send(hqID,{type=action,key=entryKey,token=entryToken,atDock=atDock},entryProtocol)
    local deadline=os.clock()+4
    while os.clock()<deadline do
        local id,msg=rednet.receive(entryProtocol,math.max(0,deadline-os.clock()))
        if not id then break end
        if id==hqID and type(msg)=="table" and msg.type=="entry_reply" and msg.key==entryKey and msg.token==entryToken and msg.action==action then
            return msg.granted==true
        end
    end
    return false
end
releaseEntry=function()
    if not entryKey or not entryToken then return end
    local status,detail=state.status,state.detail
    while not entryRequest("release") do
        state.status,state.detail="WAIT_ENTRY","Waiting for HQ to release shaft"
        sleep(2)
    end
    entryHeld,entryToken=false,nil
    state.status,state.detail=status,detail
end
acquireEntry=function(cancelable)
    if not entryKey or entryHeld then return true end
    if not hqID then return false,"Shared entrance requires paired HQ" end
    entrySerial=(entrySerial or 0)+1
    entryToken=tostring(os.getComputerID())..":"..tostring(os.epoch and os.epoch("utc") or os.clock())..":"..entrySerial
    local status,detail=state.status,state.detail
    local atDock=#trail==0 and same(waitPosition(),home)
    while true do
        if cancelable and recallRequested then
            releaseEntry();state.status,state.detail=status,detail;return false,"Recall requested"
        end
        state.status,state.detail="WAIT_ENTRY","Waiting for shared shaft clearance"
        if entryRequest("acquire",atDock) then
            entryHeld=true;state.status,state.detail=status,detail;return true
        end
        sleep(2)
    end
end

local function finishReturn(reason)
    state.status,state.detail="RETURNING",reason or "Lane complete"
    if #trail>0 then local ok,err=acquireEntry(false);if not ok then state.status,state.detail="RECOVERY",err;return false end end
    while #trail>0 do
        local ok,err=reverseOne()
        if not ok then state.status,state.detail=failureStatus(err,"BLOCKED"),err; return false end
    end
    local ok,err=face(0)
    if not ok then state.status,state.detail="BLOCKED",err; return false end
    if not same(waitPosition(),home) then
        state.status,state.detail="RECOVERY","Home GPS verification failed"
        return false
    end
    releaseEntry()
    if dockFailure then state.status,state.detail="DOCK_ERROR",dockFailure; return false end
    ok,err=serviceDock()
    if not ok then state.status,state.detail="DOCK_ERROR",err; return false end
    if reason then
        if reason=="Recall requested" then
            state.status,state.detail="RECALLED","Docked; awaiting deployment"
            saveData(activePath,{active=false})
        else state.status,state.detail=failureStatus(reason,"RETURNED"),reason end
        return false
    end
    return true
end

local function calibrate()
    local allowed,why=controlGate()
    if not allowed then return false,why end
    if turtle.inspect() then return false,"Dock departure must be clear" end
    local start=waitPosition()
    if not same(start,home) then return false,"Not at registered dock" end
    local ok,err=turtle.forward()
    if not ok then return false,moveFailure(err,nil,"Calibration forward failed") end
    local ahead=waitPosition()
    ok,err=turtle.back()
    if not ok then
        tracked=ahead
        return false,moveFailure(err,nil,"Calibration return failed")
    end
    tracked=waitPosition()
    if not same(tracked,home) then return false,"Calibration did not return home" end
    if not ahead or ahead.y~=home.y or math.abs(ahead.x-home.x)+math.abs(ahead.z-home.z)~=1 then
        return false,"GPS heading calibration failed"
    end
    local fx,fz=ahead.x-home.x,ahead.z-home.z
    if home.fx and (home.fx~=fx or home.fz~=fz) then
        return false,"Dock heading changed; face original direction"
    end
    initialForward={x=fx,z=fz}
    if not home.fx then home.fx,home.fz=fx,fz;saveData(homePath,home) end
    return true
end

-- Quarry jobs excavate a precise square, one complete horizontal layer at
-- a time. No ore-vein excursions or forward expansion in quarry mode.
local function quarryMine(uMin,uMax,vMin,vMax,hu,hv,fx,fz)
    local size,bottom,top=quarrySize,quarryBottom,targetY
    if not size or size<1 or size>32 or size%1~=0 or not bottom or bottom%1~=0
        or bottom<zone.minY or top>zone.maxY or bottom>top
        or size>uMax-uMin+1 or size>vMax-vMin+1 then
        state.status,state.detail="ZONE_ERROR","Quarry size/depth exceeds registered bounds"
        return
    end
    local vStart=math.max(vMin,math.min(vMax-size+1,hv-math.floor((size-1)/2)))
    local vEnd,uEnd=vStart+size-1,uMin+size-1
    local rx,rz=-fz,fx
    local x1,z1=uMin*fx+vStart*rx,uMin*fz+vStart*rz
    local x2,z2=uEnd*fx+vEnd*rx,uEnd*fz+vEnd*rz
    -- Narrow the allowed area to the exact quarry cuboid.
    zone.minX,zone.maxX=math.min(x1,x2),math.max(x1,x2)
    zone.minZ,zone.maxZ=math.min(z1,z2),math.max(z1,z2)
    zone.minY,zone.maxY=bottom,top
    local checkpointPath="/hive/quarry-progress.dat"
    local key=table.concat({"quarry-v1",zone.name,top,bottom,size,uMin,vStart,
        home.x,home.y,home.z,fx,fz},":")
    local saved=readData(checkpointPath)
    local nextLayer=0
    local depth=top-bottom+1
    if saved and saved.key==key then
        nextLayer=saved.nextLayer
        assert(type(nextLayer)=="number" and nextLayer%1==0 and nextLayer>=0
            and nextLayer<=depth,"Invalid quarry checkpoint")
    end
    state.kind,state.layers,state.lanes,state.length="quarry",depth,size,size
    local limit=turtle.getFuelLimit()
    local required=2*(uMin-hu+math.abs(home.y-top)+(depth-1)+(size-1)+(size*size-1))+margin+2
    if limit~="unlimited" and limit<required then
        state.status,state.detail="RANGE_LIMIT","Quarry exceeds safe fuel capacity"
        return
    end
    fuelGoal=math.max(fuelGoal,512,required)
    if limit~="unlimited" then fuelGoal=math.min(fuelGoal,limit) end
    local ok,err
    if turtle.getFuelLevel()~="unlimited" and turtle.getFuelLevel()<fuelGoal then
        ok,err=serviceDock()
        if not ok then state.status,state.detail="DOCK_ERROR",err;return end
    end
    local function transit(dir)
        local readyNow,why=ready()
        if not readyNow then return false,why end
        return clearMove(dir)
    end
    local function layer(index)
        state.status,state.detail="DEPLOYING","Clear corridor to quarry"
        local yes,why
        for _=1,shaftOffset do
            yes,why=transit(0);if not yes then return false,why end
        end
        local vertical=top<home.y and 5 or 4
        for _=1,math.abs(top-home.y) do
            yes,why=transit(vertical);if not yes then return false,why end
        end
        for _=1,uMin-hu-shaftOffset-1 do
            yes,why=transit(0);if not yes then return false,why end
        end
        -- Enter the authorized square at the near face. Descend inside the
        -- quarry, never through an unapproved shaft or outside ground.
        state.status,state.detail="QUARRYING","Layer Y "..(top-index)
        yes,why=step(0,false);if not yes then return false,why end
        for _=1,index do
            yes,why=step(5,false);if not yes then return false,why end
        end
        local lateral=vStart>=hv and 1 or 3
        for _=1,math.abs(vStart-hv) do
            yes,why=step(lateral,false);if not yes then return false,why end
        end
        for row=1,size do
            state.lane,state.progress=row,1
            local dir=row%2==1 and 0 or 2
            for col=2,size do
                yes,why=step(dir,false);if not yes then return false,why end
                state.progress=col
            end
            if row<size then
                yes,why=step(1,false);if not yes then return false,why end
            end
        end
        return true
    end
    for index=nextLayer,depth-1 do
        if recallRequested then
            state.status,state.detail="RECALLED","Docked; awaiting deployment"
            saveData(activePath,{active=false});return
        end
        state.segment,state.lane,state.progress=index,0,0
        serviceBaseline=state.docks
        ok,err=layer(index)
        if not finishReturn(not ok and (err or "Quarry layer failed") or nil) then return end
        saveData(checkpointPath,{key=key,nextLayer=index+1})
    end
    state.status,state.detail="QUARRY_DONE","Excavated "..size.."x"..size.."x"..depth
    saveData(activePath,{active=false})
end

-- An independent quarry is defined by the registered dock and its verified heading.
-- Each column is checkpointed at the dock. A bedrock column is complete at the
-- first unbreakable block; no attempt is made to tunnel underneath it.
local function independentMine(fx,fz,hu,hv)
    local size,top,bottom=quarrySize,targetY,quarryBottom
    local uStart=hu+shaftOffset
    local vStart=hv-math.floor((size-1)/2)
    local vEnd,uEnd=vStart+size-1,uStart+size-1
    local rx,rz=-fz,fx
    local x1,z1=uStart*fx+vStart*rx,uStart*fz+vStart*rz
    local x2,z2=uEnd*fx+vEnd*rx,uEnd*fz+vEnd*rz
    if top>home.y or math.max(math.abs(x1),math.abs(x2),math.abs(z1),math.abs(z2))>29999999 then
        state.status,state.detail="ZONE_ERROR","Quarry top must be at/below dock; check world bounds"
        return
    end
    zone={name="QUARRY",minX=math.min(x1,x2),maxX=math.max(x1,x2),minZ=math.min(z1,z2),maxZ=math.max(z1,z2),minY=bottom,maxY=top}
    local depth=top-bottom+1
    local key=table.concat({"quarry-column-v1",top,bottom,size,shaftOffset,home.x,home.y,home.z,fx,fz},":")
    local path="/hive/quarry-progress.dat"
    local saved=readData(path)
    local nextColumn,bedrock=0,0
    if saved and saved.key==key then
        nextColumn,bedrock=saved.nextColumn,saved.bedrock or 0
        assert(type(nextColumn)=="number" and nextColumn%1==0 and nextColumn>=0 and nextColumn<=size*size,"Invalid quarry checkpoint")
    end
    state.kind,state.mine,state.layers,state.lanes,state.length="quarry","QUARRY",depth,size*size,depth
    local limit=turtle.getFuelLimit()
    local required=2*(shaftOffset+home.y-bottom+2*(size-1))+margin+2
    if limit~="unlimited" and limit<required then state.status,state.detail="RANGE_LIMIT","Quarry exceeds safe fuel capacity";return end
    fuelGoal=math.max(512,required)
    if limit~="unlimited" then fuelGoal=math.min(fuelGoal,limit) end
    local function transit(dir)
        local ok,err=ready();if not ok then return false,err end
        return clearMove(dir)
    end
    local function column(index)
        local row=math.floor(index/size)
        local col=index%size
        local v=vStart+row
        local u=uStart+col
        state.status,state.detail="DEPLOYING","Clear approach to quarry"
        local ok,err
        -- Approach at dock Y. Only enter the footprint at the top layer; above
        -- it every movement must already be clear. Never dig an access route.
        for _=1,shaftOffset-1 do ok,err=transit(0);if not ok then return false,err end end
        if home.y==top then ok,err=step(0,false)
        else
            ok,err=transit(0);if not ok then return false,err end
            for _=1,home.y-top-1 do ok,err=transit(5);if not ok then return false,err end end
            ok,err=step(5,false)
        end
        if not ok then return false,err end
        local lateral=v>=hv and 1 or 3
        for _=1,math.abs(v-hv) do ok,err=step(lateral,false);if not ok then return false,err end end
        for _=1,u-uStart do ok,err=step(0,false);if not ok then return false,err end end
        state.progress=1
        for y=top-1,bottom,-1 do
            state.status,state.detail="QUARRYING","Column "..(index+1).." | Y "..y
            ok,err=step(5,false)
            if not ok then
                if err=="Protected: minecraft:bedrock" then return true,nil,true end
                return false,err
            end
            state.progress=state.progress+1
        end
        return true
    end
    for index=nextColumn,size*size-1 do
        if recallRequested then state.status,state.detail="RECALLED","Docked; awaiting deployment";saveData(activePath,{active=false});return end
        state.lane,state.progress=index+1,0
        serviceBaseline=state.docks
        if turtle.getFuelLevel()~="unlimited" and turtle.getFuelLevel()<fuelGoal then
            local ok,err=serviceDock();if not ok then state.status,state.detail="DOCK_ERROR",err;return end
        end
        local ok,err,hit=column(index)
        if not finishReturn(not ok and (err or "Quarry column failed") or nil) then return end
        if hit then bedrock=bedrock+1 end
        saveData(path,{key=key,nextColumn=index+1,bedrock=bedrock})
    end
    state.status,state.detail="QUARRY_DONE",bedrock>0 and ("Bedrock reached in "..bedrock.." columns") or "Reached requested bottom Y "..bottom
    saveData(activePath,{active=false})
end

local function autoMine()
    state.mine=independentQuarry and "QUARRY" or zone.name
    -- Marker must be committed before any calibration movement or mission movement.
    saveData(activePath,{active=true,mine=state.mine,y=targetY})
    local ok,err=serviceDock()
    if not ok then state.status,state.detail="DOCK_ERROR",err;return end
    ok,err=acquireEntry(true)
    if not ok then state.status,state.detail=failureStatus(err,"RECALLED"),err;return end
    ok,err=calibrate()
    if not ok then
        if err=="Recall requested" and same(position(),home) then
            state.status,state.detail="RECALLED","Docked; awaiting deployment"
            saveData(activePath,{active=false})
        else state.status,state.detail=failureStatus(err,"RECOVERY"),err end
        return
    end

    releaseEntry() -- calibration returned to verified dock
    local fx,fz=initialForward.x,initialForward.z
    local rx,rz=-fz,fx
    local hu,hv=home.x*fx+home.z*fz,home.x*rx+home.z*rz
    if independentQuarry then independentMine(fx,fz,hu,hv);return end
    local eu,ev,ey=hu+shaftOffset,hv,home.y
    if zone.entryX and not quarryMode then
        eu,ev,ey=zone.entryX*fx+zone.entryZ*fz,zone.entryX*rx+zone.entryZ*rz,zone.entryY
    end
    local uMin,uMax,vMin,vMax=math.huge,-math.huge,math.huge,-math.huge
    for _,x in ipairs({zone.minX,zone.maxX}) do
        for _,z in ipairs({zone.minZ,zone.maxZ}) do
            local u,v=x*fx+z*fz,x*rx+z*rz
            uMin,uMax=math.min(uMin,u),math.max(uMax,u)
            vMin,vMax=math.min(vMin,v),math.max(vMax,v)
        end
    end
    if eu<hu+1 or uMin<eu+1 or ev<vMin or ev>vMax or uMin-hu+math.abs(ev-hv)>512 then
        state.status,state.detail="ZONE_ERROR","Mine must be ahead and aligned; clear shaft required"
        return
    end
    if quarryMode then
        quarryMine(uMin,uMax,vMin,vMax,hu,hv,fx,fz)
        return
    end
    local lanes={}
    for v=vMin,vMax,3 do lanes[#lanes+1]=v end
    if lanes[#lanes]~=vMax then lanes[#lanes+1]=vMax end
    state.lanes=#lanes
    local originalMax=uMax
    local sectionSize=16
    local key=table.concat({"ore-v2",zone.name,targetY,zone.minX,zone.minY,zone.minZ,zone.maxX,zone.maxY,zone.maxZ,home.x,home.y,home.z,fx,fz},":")
    local saved=readData(autoPath)
    local nextLane,segment=1,0
    if saved and saved.key==key then
        assert(type(saved.nextLane)=="number" and saved.nextLane%1==0 and saved.nextLane>=1
            and saved.nextLane<=#lanes+1,"Invalid lane checkpoint")
        nextLane=saved.nextLane
        segment=saved.segment or 0
        assert(type(segment)=="number" and segment%1==0 and segment>=0 and segment<2000000,"Invalid section checkpoint")
    end

    local function transit(dir)
        local readyNow,why=ready()
        if not readyNow then return false,why end
        return clearMove(dir)
    end
    local function descendShaft()
        if targetY>=ey then
            for _=1,targetY-ey do local ok,err=transit(4);if not ok then return false,err end end
            return true
        end
        -- Only this explicitly designated vertical column may be excavated
        -- outside normal mine bounds. Horizontal transit remains dig-free.
        shaftDig={x=eu*fx+ev*rx,z=eu*fz+ev*rz,bottom=targetY,top=ey}
        local ok,err=true,nil
        state.status,state.detail="DEPLOYING","Excavating designated shaft"
        for _=1,ey-targetY do
            ok,err=step(5,false)
            if not ok then break end
        end
        shaftDig=nil
        return ok,err
    end
    local function doLane(v,sectionStart,sectionEnd)
        state.status,state.detail="DEPLOYING","Clear corridor to mine"
        local yes,why=acquireEntry(true)
        if not yes then return false,why end
        -- Exit the docking bay first, then join the shared access corridor.
        yes,why=transit(0);if not yes then return false,why end
        local side=ev>=hv and 1 or 3
        for _=1,math.abs(ev-hv) do yes,why=transit(side);if not yes then return false,why end end
        for _=1,eu-hu-1 do yes,why=transit(0);if not yes then return false,why end end
        local vertical=ey<home.y and 5 or 4
        for _=1,math.abs(ey-home.y) do yes,why=transit(vertical);if not yes then return false,why end end
        yes,why=descendShaft();if not yes then return false,why end
        for _=1,uMin-eu-1 do yes,why=transit(0);if not yes then return false,why end end
        -- Only this next block is inside the authorized mining cuboid.
        state.status,state.detail="MINING","Excavating authorized lane"
        yes,why=step(0,false)
        if not yes then return false,why end
        releaseEntry() -- inside the mining level, outside common transit
        local lateral=v>=ev and 1 or 3
        for _=1,math.abs(v-ev) do
            yes,why=step(lateral,false)
            if not yes then return false,why end
        end
        local first=1
        if sectionStart==uMin then
            state.progress=1
            yes,why=scan()
            if not yes then return false,why end
            first=2
        else
            -- All earlier sections were checkpointed. Travel through their
            -- existing lane without re-excavation or repeated vein scans.
            state.status,state.detail="DEPLOYING","Travelling to section "..(segment+1)
            for _=1,sectionStart-uMin-1 do
                yes,why=transit(0)
                if not yes then return false,why end
            end
        end
        state.status,state.detail="MINING","Excavating section "..(segment+1)
        for n=first,sectionEnd-sectionStart+1 do
            yes,why=step(0,false)
            if not yes then return false,why end
            state.progress=n
            yes,why=scan()
            if not yes then return false,why end
        end
        return true
    end

    while true do
        if recallRequested then
            state.status,state.detail="RECALLED","Docked; awaiting deployment"
            saveData(activePath,{active=false})
            return
        end
        -- Fixed mode never expands even when a previous expandable job saved
        -- an advanced section checkpoint.
        if not autoExpand and (segment>0 or nextLane>#lanes) then
            state.status,state.detail="ZONE_DONE","All registered lanes complete"
            saveData(activePath,{active=false})
            return
        end
        if nextLane>#lanes then segment=segment+1;nextLane=1 end
        local sectionStart=segment==0 and uMin or originalMax+(segment-1)*sectionSize+1
        local sectionEnd=originalMax+segment*sectionSize
        state.segment,state.length,state.progress=segment,sectionEnd-sectionStart+1,0
        if sectionEnd>29999999 then
            state.status,state.detail="RANGE_LIMIT","World coordinate limit reached"
            saveData(activePath,{active=false})
            return
        end
        local required=2*(sectionEnd-hu+math.abs(ev-hv)+math.abs(home.y-ey)+math.abs(ey-targetY)+(vMax-vMin)+initialVeinAllowance)+margin+2
        local limit=turtle.getFuelLimit()
        if limit~="unlimited" and limit<required then
            state.status,state.detail="RANGE_LIMIT","Maximum safe return distance reached"
            saveData(activePath,{active=false})
            return
        end
        fuelGoal=math.max(fuelGoal,512,required)
        if limit~="unlimited" then fuelGoal=math.min(fuelGoal,limit) end
        serviceBaseline=state.docks
        if turtle.getFuelLevel()~="unlimited" and turtle.getFuelLevel()<fuelGoal then
            ok,err=serviceDock()
            if not ok then state.status,state.detail="DOCK_ERROR",err;return end
        end
        -- Extend only the face pointing away from the verified dock heading.
        -- Width, Y limits and the near face never change.
        if fx==1 then zone.maxX=sectionEnd
        elseif fx==-1 then zone.minX=-sectionEnd
        elseif fz==1 then zone.maxZ=sectionEnd
        else zone.minZ=-sectionEnd end
        for lane=nextLane,#lanes do
            state.lane,state.progress=lane,0
            serviceBaseline=state.docks
            ok,err=doLane(lanes[lane],sectionStart,sectionEnd)
            if not finishReturn(not ok and (err or "Lane failed") or nil) then return end
            -- Commit a lane only after verified docking and cargo service.
            saveData(autoPath,{key=key,segment=segment,nextLane=lane+1})
            if recallRequested then
                state.status,state.detail="RECALLED","Docked; awaiting deployment"
                saveData(activePath,{active=false})
                return
            end
        end
        nextLane=#lanes+1
        if not autoExpand then
            state.status,state.detail="ZONE_DONE","All registered lanes complete"
            saveData(activePath,{active=false})
            return
        end
    end
end

local function launchAuto()
    state.status,state.detail="STARTING","Checking dock and GPS"
    tracked=waitPosition(true)
    if not tracked then state.status,state.detail="RECALLED","Deployment cancelled";return end
    if not registerHome(tracked) then
        state.status,state.detail="DOCK_ERROR","Place turtle between fuel and output chests"
        return
    end
    if not same(tracked,home) then
        state.status,state.detail="RECOVERY","Not at registered home; recover manually first"
        return
    end
    if independentQuarry then
        if targetY>home.y then state.status,state.detail="ZONE_ERROR","Quarry top must be at/below dock";return end
        autoMine();return
    end
    state.mine=lengthArg
    while not zone do
        local allowed,why=controlGate()
        if not allowed then state.status,state.detail="RECALLED","Deployment cancelled";return end
        state.status,state.detail="WAIT_MINE","Waiting for "..lengthArg
        local ok,result,err=pcall(getZone,lengthArg)
        if not ok then
            state.status,state.detail="ZONE_ERROR",tostring(result)
            return
        end
        zone=result
        if not zone then state.detail=err or state.detail;sleep(2) end
    end
    if zone.entryX and not quarryMode then
        entryKey=tostring(zone.entryX)..":"..tostring(zone.entryZ)
        if not hqID then state.status,state.detail="ZONE_ERROR","Shared entrance requires paired HQ";return end
    end
    if targetY<zone.minY or targetY>zone.maxY or inZone(home) then
        state.status,state.detail="ZONE_ERROR","Mining Y outside bounds or dock inside mine"
        return
    end
    -- Recheck after a long registry wait; never start from a moved dock.
    tracked=waitPosition(true)
    if not tracked then state.status,state.detail="RECALLED","Deployment cancelled";return end
    if not same(tracked,home) then
        state.status,state.detail="RECOVERY","Dock moved during startup"
        return
    end
    if recallRequested then state.status,state.detail="RECALLED","Deployment cancelled";return end
    autoMine()
    if entryHeld and same(position(),home) then releaseEntry() end
end

local function validJob(job)
    return type(job)=="table" and ((job.kind=="quarry" and job.independent==true and job.shaft and type(job.shaft)=="number" and job.shaft>=2)
        or (not job.independent and type(job.mine)=="string" and #job.mine<=32 and job.mine:match("^[%w_-]+$"))) and type(job.y)=="number"
        and job.y%1==0 and job.y>=-64 and job.y<=319
        and type(job.shaft)=="number" and job.shaft%1==0 and job.shaft>=1 and job.shaft<=512
        and (job.expand==nil or type(job.expand)=="boolean")
        and (job.kind==nil or job.kind=="strip" or (job.kind=="quarry"
            and type(job.size)=="number" and job.size%1==0 and job.size>=1 and job.size<=32
            and type(job.bottom)=="number" and job.bottom%1==0 and job.bottom>=-64
            and job.bottom<=job.y))
end
local function runJob(job)
    autoMode,dockMode,jobRunning=true,true,true
    lengthArg,targetY,shaftOffset=job.mine,job.y,job.shaft
    quarryMode=job.kind=="quarry"
    independentQuarry=quarryMode and job.independent==true
    quarryBottom,quarrySize=job.bottom,job.size
    autoExpand=not quarryMode and job.expand==true
    tracked,initialForward,zone,gpsMismatch,dockFailure=nil,nil,nil,nil,nil
    entryKey,entryToken,entryHeld,shaftDig=nil,nil,false,nil
    blockDecisions={}
    heading,trail,fuelGoal,serviceBaseline=0,{},512,0
    gpsKnown=true
    state={status="STARTING",detail="Preparing mission",ore=0,blocks=0,progress=0,length=0,
        docks=0,lane=0,lanes=0,segment=0,mine=job.mine,kind=quarryMode and "quarry" or "strip"}
    local ok,err=pcall(launchAuto)
    if not ok then state.status,state.detail="RECOVERY",tostring(err) end
    autoMode,dockMode,jobRunning=false,false,false
    pauseRequested,recallRequested=false,false
end

-- Trust-on-first-use pairing with a single HQ. Rednet itself is not
-- cryptographically authenticated; use only in a trusted world/network.
local function controlLoop()
    local saved=readData("/hive/hq.dat")
    if saved and type(saved.id)=="number" then hqID=saved.id end
    while true do
        if not hqID then
            local found=rednet.lookup(controlProtocol,"HIVE-HQ")
            if found then
                hqID=found
                saveData("/hive/hq.dat",{id=found})
            end
        end
        local sender,msg=rednet.receive(controlProtocol,2)
        if hqID and sender==hqID and type(msg)=="table" and msg.type=="identity" and msg.role=="drone"
            and type(msg.name)=="string" and msg.name:match("^DRONE%-%d+$") and #msg.name<=12 then
            if os.getComputerLabel()~=msg.name then os.setComputerLabel(msg.name) end
            name=msg.name
        elseif hqID and sender==hqID and type(msg)=="table" and msg.type=="command" then
            local action=msg.action
            local accepted,detail=false,"Unknown command"
            if action=="DEPLOY" then
                if jobRunning or pendingJob then detail="Mission already active"
                elseif not validJob(msg.job) then detail="Invalid mission"
                else
                    pauseRequested,recallRequested=false,false
                    pendingJob=msg.job
                    jobRunning=true
                    accepted,detail=true,"Deploy accepted"
                end
            elseif action=="RECALL" then
                if jobRunning then recallRequested,pauseRequested=true,false;accepted,detail=true,"Recall requested"
                else accepted,detail=true,"Already idle" end
            elseif action=="PAUSE" then
                if jobRunning and not recallRequested then pauseRequested=true;accepted,detail=true,"Pause requested"
                else detail="No active mission" end
            elseif action=="RESUME" then
                if jobRunning and not recallRequested then pauseRequested=false;accepted,detail=true,"Resume accepted"
                else detail="No paused mission" end
            end
            rednet.send(sender,{type="ack",request=msg.request,accepted=accepted,detail=detail},controlProtocol)
        end
    end
end

local function jobLoop()
    while true do
        if pendingJob then
            local job=pendingJob
            pendingJob=nil
            runJob(job)
        else sleep(0.25) end
    end
end

print("HIVE v0.7.3 | " .. name)
print("Hold Ctrl+T to stop. No auto-mining.")
if mode == nil then
    print("Mine: /hive/drone.lua mine LENGTH [Y]")
    print("Dock: /hive/drone.lua dock LENGTH [Y]")
    print("Auto: /hive/drone.lua auto MINE Y [SHAFT_OFFSET] [expand]")
    -- First boot at a complete docking bay registers its GPS position without moving.
    if fs and textutils and turtle.inspectUp and turtle.inspectDown then
        local savedHome=registerHome()
        local active=readData(activePath)
        if active and active.active then
            if savedHome and same(position(),savedHome) then
                state.status,state.detail="PAUSED","At dock; rerun auto to resume"
            else
                state.status,state.detail="RECOVERY","Interrupted auto mission; return to saved dock"
            end
        elseif savedHome then
            state.detail="Registered dock: "..savedHome.x..","..savedHome.y..","..savedHome.z
        else
            state.detail="Waiting for dock and GPS"
            onIdlePosition=function(fix)
                if registerHome(fix) then
                    state.detail="Registered dock: "..home.x..","..home.y..","..home.z
                    onIdlePosition=nil
                end
            end
        end
    end
    if parallel and fs and textutils and rednet.lookup then
        parallel.waitForAll(telemetry,controlLoop,jobLoop)
    else telemetry() end
elseif autoMode then
    assert(lengthArg and lengthArg:match("^[%w_-]+$") and #lengthArg<=32,
        "Usage: /hive/drone.lua auto MINE Y")
    assert(targetY and targetY%1==0 and targetY>=-64 and targetY<=319,"Specify integer mining Y")
    if quarryMode then
        assert(quarryBottom and quarrySize and quarryBottom%1==0 and quarrySize%1==0
            and quarryBottom>=-64 and quarryBottom<=targetY
            and quarrySize>=1 and quarrySize<=32,"Usage: quarry - TOP_Y BOTTOM_Y SIZE [DISTANCE] (or legacy MINE)")
        assert(not quarryShaftArg or tonumber(quarryShaftArg),"Invalid shaft distance")
    else
        assert(not expandArg or expandArg=="expand","Optional final argument must be expand")
        assert(not shaftArg or tonumber(shaftArg),"Invalid shaft distance")
    end
    assert(shaftOffset%1==0 and shaftOffset>=(independentQuarry and 2 or 1) and shaftOffset<=512,
        "Shaft offset must be an integer from 1 to 512")
    jobRunning=true
    parallel.waitForAll(telemetry,function()
        launchAuto();jobRunning=false;autoMode=false;dockMode=false
        pauseRequested,recallRequested=false,false
    end,controlLoop,jobLoop)
elseif mode == "mine" or mode == "dock" then
    if not length or length % 1 ~= 0 or length < 1 or length > 64 then
        error("Length must be an integer from 1 to 64.", 0)
    end
    if depthArg and (not targetY or targetY % 1 ~= 0 or targetY < -64 or targetY > 319) then
        error("Target Y must be an integer from -64 to 319.", 0)
    end
    local x, y, z = gps.locate(5)
    assert(x and y and z, "GPS required to launch a mission.")
    y = round(y)
    if targetY and targetY > y then
        error("Target Y must be at or below launch Y.", 0)
    end
    targetY = targetY or y
    -- Telemetry runs concurrently, and continues after the mission returns.
    parallel.waitForAll(telemetry, function() mine(y) end)
else
    error("Usage: /hive/drone.lua mine|dock LENGTH [Y] or auto MINE Y", 0)
end
