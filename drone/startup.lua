-- HIVE v0.3.0: bounded strip mining + face-connected vein following.
-- No automated movement on startup. Launch explicitly with mine LENGTH [Y] or dock LENGTH [Y].
assert(turtle, "This program must run on a turtle.")
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
assert(modem, "No wireless modem equipped.")
rednet.open(peripheral.getName(modem))

local name = os.getComputerLabel()
if not name then
    name = string.format("HIVE-%03d", os.getComputerID())
    os.setComputerLabel(name)
end

local mode, lengthArg, depthArg = ...
local length, targetY = tonumber(lengthArg), tonumber(depthArg)
local dockMode = mode == "dock"
local protocol = "HIVE.telemetry.v1"
local state = {status = "IDLE", detail = "Awaiting mission", ore = 0, blocks = 0,
    progress = 0, length = 0, docks = 0}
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
        local x, y, z = gps.locate(2)
        if x then x, y, z = round(x), round(y), round(z) end
        local fuel, occupied = turtle.getFuelLevel(), slots()
        rednet.broadcast({
            version = 1, name = os.getComputerLabel() or name,
            status = state.status, detail = state.detail,
            gps = x ~= nil, x = x, y = y, z = z,
            fuel = fuel, fuelLimit = turtle.getFuelLimit(), occupied = occupied,
            ore = state.ore, blocks = state.blocks,
            progress = state.progress, length = state.length, docks = state.docks
        }, protocol)
        local pos = x and string.format("%d, %d, %d", x, y, z) or "GPS unavailable"
        term.setCursorPos(1, 4)
        local width, height = term.getSize()
        local lines = {
            "Position: " .. pos,
            "Fuel: " .. tostring(fuel) .. " | Slots: " .. occupied .. "/16",
            "Status: " .. state.status,
            "Ore: " .. state.ore .. " | Tunnel: " .. state.progress .. "/" .. state.length,
            "Dock services: " .. state.docks,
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

local function hazard(block)
    if not block then return false end
    return block.name == "minecraft:lava" or block.name == "minecraft:water" or
        block.name == "minecraft:bedrock" or (block.state or {}).waterlogged == true or
        hasTag(block, {"minecraft:lava", "minecraft:water"})
end

local function canDig(block, oreOnly)
    if hazard(block) then return false end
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
local margin, maxBranchDepth, maxVein = 12, 6, 24
local fuelGoal, maxServices = 512, 128
local serviceAndResume
local dockFailure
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
    local ok, reason = ready()
    if ok or not dockMode then return ok, reason end
    ok, reason = serviceAndResume(reason)
    if not ok then return false, reason end
    return ready()
end

local function step(dir, oreOnly)
    local enough, reason = reserve()
    if not enough then return false, reason end
    local ok, err = orient(dir)
    if not ok then return false, err end
    local inspect, dig, move = methods(dir)
    local present, block = inspect()
    if oreOnly and (not present or not isOre(block)) then return false, "Ore disappeared" end
    -- At most four digs handle falling gravel without unlimited excavation.
    for attempt = 1, 4 do
        if not present then break end
        if not canDig(block, oreOnly) then
            return false, "Protected: " .. tostring(block.name)
        end
        enough, reason = reserve()
        if not enough then return false, reason end
        -- A service trip can change the world while away. Recheck before digging.
        present, block = inspect()
        if not present then break end
        if not canDig(block, oreOnly) then
            return false, "Protected: " .. tostring(block.name)
        end
        ok, err = dig()
        if not ok then return false, err or "Dig failed" end
        state.blocks = state.blocks + 1
        if isOre(block) then state.ore = state.ore + 1 end
        present, block = inspect()
    end
    if present then return false, "Repeated falling/blocked block" end
    ok, err = move()
    if not ok then return false, err or "Move failed" end
    trail[#trail + 1] = dir
    return true
end

local function reverseOne()
    local dir = trail[#trail]
    if dir == nil then return true end
    local back = dir == 4 and 5 or dir == 5 and 4 or (dir + 2) % 4
    local ok, err = orient(back)
    if not ok then return false, err end
    local inspect, _, move = methods(back)
    if inspect() then return false, "Return route obstructed" end
    ok, err = move()
    if not ok then return false, err or "Return move failed" end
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
    local ok, err = checkDock()
    if not ok then dockFailure = err; return false, err end
    if state.docks >= maxServices then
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
            if attempts > 128 then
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
    local ok, err = orient(dir)
    if not ok then return false, err end
    local inspect, _, move = methods(dir)
    if inspect() then return false, "Clear route blocked" end
    ok, err = move()
    if not ok then return false, err or "Clear move failed" end
    trail[#trail + 1] = dir
    return true
end

serviceAndResume = function(reason)
    local savedStatus, savedDetail, savedHeading = state.status, state.detail, heading
    local savedTrail = {}
    for i, dir in ipairs(trail) do savedTrail[i] = dir end
    state.status, state.detail = "RETURNING", reason
    while #trail > 0 do
        local ok, err = reverseOne()
        if not ok then return false, err end
    end
    local ok, err = face(0)
    if not ok then return false, err end
    ok, err = serviceDock()
    if not ok then return false, err end

    state.status, state.detail = "RESUMING", "Retracing " .. #savedTrail .. " moves"
    for _, dir in ipairs(savedTrail) do
        ok, err = ready()
        if not ok then return false, err end
        ok, err = clearMove(dir)
        if not ok then return false, "Resume: " .. err end
    end
    ok, err = face(savedHeading)
    if not ok then return false, err end
    state.status, state.detail = savedStatus, savedDetail
    return true
end

local function scan(depth, budget)
    if depth >= maxBranchDepth or budget.remaining <= 0 then return true end
    for dir = 0, 5 do
        if budget.remaining <= 0 then break end
        local ok, err = orient(dir)
        if not ok then return false, err end
        local inspect = methods(dir)
        local present, block = inspect()
        if present and isOre(block) and not hazard(block) then
            ok, err = step(dir, true)
            if not ok then return false, err end
            budget.remaining = budget.remaining - 1
            ok, err = scan(depth + 1, budget)
            if not ok then return false, err end
            ok, err = reverseOne()
            if not ok then return false, err end
        end
    end
    return true
end

local function mine(startY)
    local reason
    state.length = length
    if dockMode then
        -- Enough for the deepest possible breadcrumb route and one more move.
        local required = 2 * (1 + startY - targetY + length + maxBranchDepth) + margin + 2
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
            state.status, state.detail = "DOCK_ERROR", err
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
        local ok, err = scan(0, {remaining = maxVein})
        if not ok then reason = err end
        for i = 1, length do
            if reason then break end
            ok, err = step(0, false)
            if not ok then reason = err; break end
            state.progress = i
            ok, err = scan(0, {remaining = maxVein})
            if not ok then reason = err; break end
        end
    end

    state.status, state.detail = "RETURNING", reason or "Mission complete"
    while #trail > 0 do
        local ok, err = reverseOne()
        if not ok then
            state.status, state.detail = "BLOCKED", err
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
    state.status = reason and "RETURNED" or "COMPLETE"
    state.detail = reason or (dockMode and "Docked; cargo unloaded" or "Back at launch position")
end

print("HIVE v0.3.0 | " .. name)
print("Hold Ctrl+T to stop. No auto-mining.")
if mode == nil then
    print("Mine: /hive/drone.lua mine LENGTH [Y]")
    print("Dock: /hive/drone.lua dock LENGTH [Y]")
    telemetry()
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
    if targetY and (targetY > y or y - targetY > 160) then
        error("Target Y must be at or below launch Y, maximum descent 160.", 0)
    end
    targetY = targetY or y
    -- Telemetry runs concurrently, and continues after the mission returns.
    parallel.waitForAll(telemetry, function() mine(y) end)
else
    error("Usage: /hive/drone.lua mine|dock LENGTH [Y]", 0)
end
