-- HIVE v0.7.2 dedicated mine registry. No movement or chunk loading.
local name, x1, y1, z1, x2, y2, z2, entrance, direction = ...
assert(name and #name <= 32 and name:match("^[%w_-]+$"), "Usage: mine NAME X1 Y1 Z1 X2 Y2 Z2")
local function integer(v)
    local n = tonumber(v)
    assert(n and n == math.floor(n) and math.abs(n) < math.huge, "Invalid mine coordinate")
    return n
end
x1,y1,z1,x2,y2,z2 = integer(x1),integer(y1),integer(z1),integer(x2),integer(y2),integer(z2)
local zone = {
    name=name, minX=math.min(x1,x2), maxX=math.max(x1,x2),
    minY=math.min(y1,y2), maxY=math.max(y1,y2),
    minZ=math.min(z1,z2), maxZ=math.max(z1,z2)
}
assert(zone.maxX-zone.minX < 256 and zone.maxZ-zone.minZ < 256, "Maximum mine width and length: 256 blocks")
assert(zone.minY >= -64 and zone.maxY <= 319, "Mine Y outside supported range")
local modem = assert(peripheral.find("modem", function(_, m) return m.isWireless() end), "Attach wireless modem")
rednet.open(peripheral.getName(modem))
-- Configured absolute bounds are sufficient; the registry does not need
-- its own GPS fix. Drones still require GPS for movement and excavation.
if name:lower()=="auto" then
    -- Keep a previously assigned name during HQ outages; an unnumbered new
    -- registry must wait for HQ rather than invent a potentially duplicate name.
    local saved=os.getComputerLabel()
    if saved and saved:match("^MINE%-%d+$") then
        -- Ask HQ again when available so existing allocations stay authoritative.
    else saved=nil end
    while true do
        local hq=rednet.lookup("HIVE.control.v1","HIVE-HQ")
        if hq then
            rednet.send(hq,{type="register",role="mine"},"HIVE.identity.v1")
            local deadline=os.clock()+4
            while os.clock()<deadline do
                local id,msg=rednet.receive("HIVE.identity.v1",math.max(0,deadline-os.clock()))
                if not id then break end
                if id==hq and type(msg)=="table" and msg.type=="identity" and msg.role=="mine"
                    and type(msg.name)=="string" and msg.name:match("^MINE%-%d+$") and #msg.name<=11 then
                    saved=msg.name;break
                end
            end
        end
        if saved then name=saved;break end
        print("Waiting for HQ to assign mine name...");sleep(2)
    end
    zone.name=name
end
os.setComputerLabel(name)
local protocol = "HIVE.mine.v1"
local offsets={north={0,-1},south={0,1},east={1,0},west={-1,0}}
if entrance then
    assert(entrance=="entrance" and offsets[direction],"Use entrance north|south|east|west (direction from computer to shaft)")
    local x,y,z=gps.locate(5)
    while not (x and y and z) do
        print("Waiting for GPS to register entrance...");sleep(2);x,y,z=gps.locate(5)
    end
    zone.entryX,zone.entryY,zone.entryZ=math.floor(x+0.5)+offsets[direction][1],math.floor(y+0.5),math.floor(z+0.5)+offsets[direction][2]
    print(("Shaft entrance: %d %d %d"):format(zone.entryX,zone.entryY,zone.entryZ))
end
rednet.host(protocol, name)
print("HIVE mine registry: " .. name)
print(("X %d..%d | Y %d..%d | Z %d..%d"):format(zone.minX,zone.maxX,zone.minY,zone.maxY,zone.minZ,zone.maxZ))
print("Awaiting drone requests")
while true do
    local id, msg = rednet.receive(protocol)
    if type(msg) == "table" and ((msg.type == "zone_request" and msg.name == name) or msg.type == "discover") then
        rednet.send(id, {type="zone", zone=zone}, protocol)
    end
end
