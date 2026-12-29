-- HIVE GPS host; coordinates must match the host computer block.
local x, y, z = ...
local function valid(n)
    n = tonumber(n)
    return n and math.abs(n) ~= math.huge and n == math.floor(n)
end
assert(valid(x) and valid(y) and valid(z), "Usage: gps X Y Z (actual block coordinates)")
assert(peripheral.find("modem", function(_, m) return m.isWireless() end),
    "No wireless modem attached")
print("HIVE GPS host: " .. x .. ", " .. y .. ", " .. z)
shell.run("gps", "host", tostring(x), tostring(y), tostring(z))
