-- HIVE v0.1.0: telemetry only. No movement or mining.
assert(turtle, "This program must run on a turtle.")
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
assert(modem, "No wireless modem equipped.")
rednet.open(peripheral.getName(modem))

local name = os.getComputerLabel()
if not name then
    name = string.format("HIVE-%03d", os.getComputerID())
    os.setComputerLabel(name)
end

local protocol = "HIVE.telemetry.v1"
local function round(n) return math.floor(n + 0.5) end
print("HIVE v0.1.0 | " .. name)
print("Telemetry only. Hold Ctrl+T to stop.")

while true do
    local x, y, z = gps.locate(2)
    if x then x, y, z = round(x), round(y), round(z) end
    local occupied = 0
    for slot = 1, 16 do
        if turtle.getItemCount(slot) > 0 then occupied = occupied + 1 end
    end

    local fuel = turtle.getFuelLevel()
    rednet.broadcast({
        version = 1,
        name = os.getComputerLabel() or name,
        status = "IDLE",
        gps = x ~= nil,
        x = x, y = y, z = z,
        fuel = fuel,
        fuelLimit = turtle.getFuelLimit(),
        occupied = occupied
    }, protocol)
    local pos = x and string.format("%d, %d, %d", x, y, z) or "GPS unavailable"
    -- Keep terminal output bounded during long tests.
    term.setCursorPos(1, 4)
    term.clearLine()
    print("Position: " .. pos)
    term.clearLine()
    print("Fuel: " .. tostring(fuel) .. " | Slots: " .. occupied .. "/16")
    term.clearLine()
    print("Broadcast sent")
    sleep(2)
end
