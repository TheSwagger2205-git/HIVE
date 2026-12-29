-- HIVE v0.4.4 headquarters: wireless status dashboard.
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
local monitor = peripheral.find("monitor")
assert(modem, "No wireless modem attached.")
assert(monitor, "No monitor connected.")
rednet.open(peripheral.getName(modem))
monitor.setTextScale(0.5)

local protocol = "HIVE.telemetry.v1"
local timeout = 15
local drones = {}
local function number(n)
    return type(n) == "number" and n == n and math.abs(n) < math.huge
end
local function clean(s)
    return tostring(s):gsub("%c", "?")
end

local function receive(id, message)
    if type(message) ~= "table" or message.version ~= 1 then return end
    if type(message.name) ~= "string" or type(message.status) ~= "string" then return end
    local gps = message.gps == true and number(message.x)
        and number(message.y) and number(message.z)
    local fuel = message.fuel
    if not number(fuel) and fuel ~= "unlimited" then return end
    local occupied = message.occupied
    if not number(occupied) or occupied < 0 or occupied > 16 or occupied % 1 ~= 0 then return end
    drones[id] = {
        name = clean(message.name):sub(1, 32),
        status = clean(message.status):sub(1, 16),
        position = gps and string.format("%.0f, %.0f, %.0f", message.x, message.y, message.z)
            or "GPS unavailable",
        fuel = fuel,
        occupied = occupied,
        ore = number(message.ore) and math.max(0, math.floor(message.ore)) or 0,
        progress = number(message.progress) and math.max(0, math.floor(message.progress)) or 0,
        length = number(message.length) and math.max(0,math.floor(message.length)) or 0,
        lane = number(message.lane) and math.max(0,math.floor(message.lane)) or 0,
        lanes = number(message.lanes) and math.max(0,math.floor(message.lanes)) or 0,
        mine = type(message.mine) == "string" and clean(message.mine):sub(1,32) or nil,
        docks = number(message.docks) and math.max(0, math.floor(message.docks)) or 0,
        detail = type(message.detail) == "string" and clean(message.detail):sub(1, 64) or "",
        seen = os.clock()
    }
end

local function draw()
    local width, height = monitor.getSize()
    local now = os.clock()
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
    local function line(row, value, color)
        if row > height then return end
        monitor.setCursorPos(1, row)
        monitor.setTextColor(color or colors.white)
        monitor.write(tostring(value):sub(1, width))
    end

    local ids, online = {}, 0
    for id, drone in pairs(drones) do
        ids[#ids + 1] = id
        if now - drone.seen < timeout then online = online + 1 end
    end
    table.sort(ids)
    line(1, "HIVE | MINING CONTROL", colors.lime)
    line(2, "Online: " .. online .. "/" .. #ids .. " | v0.4.4")
    if #ids == 0 then
        line(4, "Waiting for drones...", colors.gray)
        return
    end
    if height < 8 then
        line(4, "Use a taller monitor.", colors.yellow)
        return
    end

    local capacity = math.max(1, math.floor((height - 3) / 5))
    local pages = math.ceil(#ids / capacity)
    local page = math.floor(now / 8) % pages + 1
    line(3, "Page " .. page .. "/" .. pages, colors.gray)
    for i = (page - 1) * capacity + 1, math.min(page * capacity, #ids) do
        local id = ids[i]
        local d = drones[id]
        local live = now - d.seen < timeout
        local row = 4 + ((i - 1) % capacity) * 5
        line(row, d.name .. " | " .. (live and d.status or "OFFLINE"),
            live and ((d.status == "OUT_OF_BOUNDS" or d.status == "BLOCKED" or d.status == "DOCK_ERROR" or d.status == "RECOVERY") and colors.red or ((d.status == "WAIT_GPS" or d.status == "WAIT_MINE") and colors.yellow or colors.lime)) or colors.red)
        line(row + 1, "XYZ: " .. d.position)
        line(row + 2, "Fuel: " .. tostring(d.fuel) .. " | Slots: " .. d.occupied .. "/16")
        line(row + 3, "Ore: " .. d.ore .. " | Tunnel: " .. d.progress .. "/" .. d.length .. " | D: " .. d.docks)
        line(row + 4, live and (d.mine and (d.mine .. " " .. d.lane .. "/" .. d.lanes .. " | " .. d.detail) or (d.detail ~= "" and d.detail or ("ID: " .. id))) or ("Seen: " .. math.floor(now - d.seen) .. "s"), live and colors.lightGray or colors.red)
    end
end

print("HIVE headquarters online. Hold Ctrl+T to stop.")
draw()
while true do
    local id, message = rednet.receive(protocol, 1)
    if id then receive(id, message) end
    draw()
end
