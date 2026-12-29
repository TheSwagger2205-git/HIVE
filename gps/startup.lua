-- HIVE v0.7.2 GPS host; coordinates must match the host computer block.
local x, y, z = ...
local function valid(n)
    n = tonumber(n)
    return n and math.abs(n) ~= math.huge and n == math.floor(n)
end
assert(valid(x) and valid(y) and valid(z), "Usage: gps X Y Z (actual block coordinates)")
local modem=assert(peripheral.find("modem", function(_, m) return m.isWireless() end),
    "No wireless modem attached")
print("HIVE GPS host: " .. x .. ", " .. y .. ", " .. z)
local function host()
    shell.run("gps", "host", tostring(x), tostring(y), tostring(z))
end
local function naming()
    if not os.getComputerLabel() then os.setComputerLabel("GPS-PENDING-"..os.getComputerID()) end
    while true do
        -- Identity registration is independent of the actual GPS service.
        -- A missing/offline HQ must never interrupt coordinate broadcasts.
        local ok=pcall(function()
            rednet.open(peripheral.getName(modem))
            local hq=rednet.lookup("HIVE.control.v1","HIVE-HQ")
            if not hq then return end
            rednet.send(hq,{type="register",role="gps"},"HIVE.identity.v1")
            local deadline=os.clock()+4
            while os.clock()<deadline do
                local id,msg=rednet.receive("HIVE.identity.v1",math.max(0,deadline-os.clock()))
                if not id then break end
                if id==hq and type(msg)=="table" and msg.type=="identity" and msg.role=="gps"
                    and type(msg.name)=="string" and msg.name:match("^GPS%-%d+$") and #msg.name<=10 then
                    if os.getComputerLabel()~=msg.name then os.setComputerLabel(msg.name) end
                    break
                end
            end
        end)
        sleep(ok and 30 or 5)
    end
end
if parallel and rednet and os.getComputerLabel then parallel.waitForAny(host,naming) else host() end
