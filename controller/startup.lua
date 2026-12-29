-- HIVE v0.7.2 headquarters: touchscreen fleet control.
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
local monitor = peripheral.find("monitor")
assert(modem, "No wireless modem attached.")
assert(monitor, "No monitor connected.")
rednet.open(peripheral.getName(modem))
monitor.setTextScale(0.5)
local controlProtocol,mineProtocol="HIVE.control.v1","HIVE.mine.v1"
local entryProtocol="HIVE.entry.v1"
local identityProtocol="HIVE.identity.v1"
local blockProtocol="HIVE.block.v1"
local hqID=os.getComputerID()
if os.setComputerLabel then os.setComputerLabel("HQ-01") end
rednet.host(controlProtocol,"HIVE-HQ")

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
        home = number(message.homeX) and number(message.homeY) and number(message.homeZ)
            and {x=math.floor(message.homeX),y=math.floor(message.homeY),z=math.floor(message.homeZ)} or nil,
        fuel = fuel,
        occupied = occupied,
        ore = number(message.ore) and math.max(0, math.floor(message.ore)) or 0,
        progress = number(message.progress) and math.max(0, math.floor(message.progress)) or 0,
        length = number(message.length) and math.max(0,math.floor(message.length)) or 0,
        lane = number(message.lane) and math.max(0,math.floor(message.lane)) or 0,
        lanes = number(message.lanes) and math.max(0,math.floor(message.lanes)) or 0,
        mine = type(message.mine) == "string" and clean(message.mine):sub(1,32) or nil,
        segment = number(message.segment) and math.max(0,math.floor(message.segment)) or 0,
        expanding = message.expanding == true,
        kind = message.kind == "quarry" and "quarry" or "strip", independent=message.independent==true,
        layers = number(message.layers) and math.max(0,math.floor(message.layers)) or 0,
        docks = number(message.docks) and math.max(0, math.floor(message.docks)) or 0,
        detail = type(message.detail) == "string" and clean(message.detail):sub(1, 64) or "",
        blockedBlock=type(message.blockedBlock)=="string" and #message.blockedBlock<=128 and message.blockedBlock:match("^[%w_%.%-]+:[%w_%.%/%-]+$") and message.blockedBlock or nil,
        remote = message.remote == true and message.hq == hqID,
        busy = message.busy == true,
        seen = os.clock()
    }
end

local mines,localMines,assignments,touches,pending = {},{},{},{},{}
local screen,setupName,draft,dirty="fleet",nil,nil,false
local minesPath="/hive/mines.dat"
local selected,page,serial = nil,1,0
local feedback = "Touch a drone to select"
local configPath="/hive/assignments.dat"
if fs and textutils and fs.exists(configPath) then
    local f=fs.open(configPath,"r")
    if f then
        local loaded=textutils.unserialize(f.readAll());f.close()
        if type(loaded)=="table" then assignments=loaded end
    end
end
local function persist()
    if not fs or not textutils then return end
    local f=fs.open(configPath,"w")
    if f then f.write(textutils.serialize(assignments));f.close() end
end
local axes={"minX","maxX","minY","maxY","minZ","maxZ"}
local function validZone(z)
    if type(z)~="table" or type(z.name)~="string" or not z.name:match("^[%w_-]+$") or #z.name>32 then return false end
    for _,k in ipairs(axes) do
        if not number(z[k]) or z[k]%1~=0 or math.abs(z[k])>29999999 then return false end
    end
    if z.entryX~=nil or z.entryY~=nil or z.entryZ~=nil then
        for _,k in ipairs({"entryX","entryY","entryZ"}) do if not number(z[k]) or z[k]%1~=0 or math.abs(z[k])>29999999 then return false end end
        if z.entryY< -64 or z.entryY>319 then return false end
    end
    return z.minX<=z.maxX and z.minZ<=z.maxZ and z.minY<=z.maxY
        and z.maxX-z.minX<256 and z.maxZ-z.minZ<256 and z.minY>=-64 and z.maxY<=319
end
local function copyZone(z)
    local copy={name=z.name}
    for _,k in ipairs(axes) do copy[k]=z[k] end
    copy.entryX,copy.entryY,copy.entryZ=z.entryX,z.entryY,z.entryZ
    return copy
end
if fs and textutils then
    local path=fs.exists(minesPath) and minesPath or (fs.exists(minesPath..".bak") and minesPath..".bak")
    if path then
        local f=fs.open(path,"r")
        if f then
            local data=textutils.unserialize(f.readAll());f.close()
            if type(data)=="table" then
                for name,z in pairs(data) do
                    if validZone(z) and name==z.name then localMines[name]=copyZone(z) end
                end
            else feedback="Mine file unreadable; check HQ storage" end
        end
    end
end
local function persistMines(data,path)
    path=path or minesPath
    if not fs or not textutils then return true end
    local ok,err=pcall(function()
        local tmp,bak=path..".tmp",path..".bak"
        local f=assert(fs.open(tmp,"w"))
        f.write(textutils.serialize(data));f.close()
        if fs.exists(path) then
            if fs.exists(bak) then fs.delete(bak) end
            fs.move(path,bak)
        end
        fs.move(tmp,path)
    end)
    return ok,err
end
-- HQ owns stable, per-role name allocations keyed by computer ID. Never reuse
-- a registered name just because the corresponding computer is offline.
local namesPath="/hive/names.dat"
local names={drone={},gps={},mine={},reservedMines={}}
local namesStorageOK=true
if fs and textutils then
    local source=fs.exists(namesPath) and namesPath or (fs.exists(namesPath..".bak") and namesPath..".bak")
    if source then
        local f=fs.open(source,"r")
        if f then
            local data=textutils.unserialize(f.readAll());f.close()
            if type(data)=="table" and type(data.drone)=="table" and type(data.gps)=="table" and type(data.mine)=="table" and type(data.reservedMines)=="table" then names=data else namesStorageOK=false end
        else namesStorageOK=false end
    end
end
local prefixes={drone="DRONE",gps="GPS",mine="MINE"}
local function nameNumber(role,name)
    if type(name)~="string" then return nil end
    local n=tonumber(name:match("^"..prefixes[role].."%-(%d+)$"))
    if n and n>=1 and n<=999999 then return n end
end
local function nextName(role)
    local greatest=0
    local function consider(name) greatest=math.max(greatest,nameNumber(role,name) or 0) end
    for _,name in pairs(names[role]) do consider(name) end
    if role=="mine" then
        for name in pairs(localMines) do consider(name) end
        for name in pairs(mines) do consider(name) end
        for name in pairs(names.reservedMines) do consider(name) end
        if dirty and setupName then consider(setupName) end
    end
    if greatest>=999999 then return nil end
    return (prefixes[role].."-%02d"):format(greatest+1)
end
local function allocateName(role,id)
    if not namesStorageOK then return nil end
    if names[role][id] then return names[role][id] end
    local name=nextName(role)
    if not name then return nil end
    names[role][id]=name
    if not persistMines(names,namesPath) then names[role][id]=nil;return nil end
    return name
end
local function reserveMineName(id,name)
    if not namesStorageOK then return end
    local changed=false
    if not names.reservedMines[name] then names.reservedMines[name]=true;changed=true end
    if not names.mine[id] and nameNumber("mine",name) then
        local taken=false
        for owner,label in pairs(names.mine) do if owner~=id and label==name then taken=true;break end end
        if not taken then names.mine[id]=name;changed=true end
    end
    if changed and not persistMines(names,namesPath) then namesStorageOK=false end
end
local function receiveIdentity(id,msg)
    if type(msg)~="table" or msg.type~="register" or (msg.role~="gps" and msg.role~="mine") then return end
    local name=allocateName(msg.role,id)
    if name then rednet.send(id,{type="identity",role=msg.role,name=name},identityProtocol) end
end
local function assignDroneName(id,msg)
    local d=drones[id]
    if not d or not d.remote or type(msg)~="table" or msg.smartName~=true then return end
    local name=allocateName("drone",id)
    if name and msg.name~=name then rednet.send(id,{type="identity",role="drone",name=name},controlProtocol) end
end
local blocksPath="/hive/blocks.dat"
local blockRules,blockStorageOK={},true
if fs and textutils then
    local path=fs.exists(blocksPath) and blocksPath or (fs.exists(blocksPath..".bak") and blocksPath..".bak")
    if path then
        local f=fs.open(path,"r")
        if f then
            local data=textutils.unserialize(f.readAll());f.close()
            if type(data)=="table" then blockRules=data else blockStorageOK=false end
        else blockStorageOK=false end
    end
end
local function replyBlock(id,block,action)
    rednet.send(id,{type="decision",block=block,action=action},blockProtocol)
end
local function receiveBlock(id,msg)
    if not blockStorageOK or type(msg)~="table" or msg.type~="query" or type(msg.block)~="string" or #msg.block>128 then return end
    local d=drones[id]
    if not d or not d.remote then return end
    local action=blockRules[msg.block]
    if action=="allow" or action=="block" then replyBlock(id,msg.block,action) end
end
local function decideBlock(id,block,action)
    local d=drones[id]
    if not d or os.clock()-d.seen>=timeout or not d.remote or d.status~="WAIT_BLOCK" or d.blockedBlock~=block then
        feedback="Drone is no longer waiting";return
    end
    if not blockStorageOK then feedback="Block policy unreadable; recall drone";return end
    if blockRules[block] then feedback="Decision already saved";return end
    local updated={};for k,v in pairs(blockRules) do updated[k]=v end
    updated[block]=action
    if not persistMines(updated,blocksPath) then feedback="Block decision save failed";return end
    blockRules=updated
    replyBlock(id,block,action)
    feedback=action=="allow" and "Allowed for fleet; continuing" or "Blocked for fleet; returning home"
end
-- One owner per shared vertical shaft. Locks do not expire on offline drones:
-- an unloaded turtle may still be physically blocking the passage.
local entryPath="/hive/entrances.dat"
local entryLocks={}
local entryStorageOK=true
if fs and textutils then
    local source=fs.exists(entryPath) and entryPath or (fs.exists(entryPath..".bak") and entryPath..".bak")
    if source then
        local f=fs.open(source,"r")
        if f then
            local data=textutils.unserialize(f.readAll());f.close()
            if type(data)=="table" then entryLocks=data else entryStorageOK=false end
        else entryStorageOK=false end
    end
end
local function receiveEntry(id,msg)
    if type(msg)~="table" or type(msg.key)~="string" or #msg.key>32 or not msg.key:match("^%-?%d+:%-?%d+$")
        or type(msg.token)~="string" or #msg.token>96 then return end
    local held=entryLocks[msg.key]
    local granted=false
    if entryStorageOK then
        local changed=false
        local nextLocks={};for k,v in pairs(entryLocks) do nextLocks[k]=v end
        if msg.type=="acquire" then
            if not held or held.id==id and (held.token==msg.token or msg.atDock==true) then
                granted=true
                if not held or held.token~=msg.token then nextLocks[msg.key]={id=id,token=msg.token};changed=true end
            end
        elseif msg.type=="release" then
            if held and held.id==id and held.token==msg.token then nextLocks[msg.key]=nil;changed=true end
            granted=true -- no ownership, or successfully releasing own token
        else return end
        if changed then
            local ok=persistMines(nextLocks,entryPath)
            if ok then entryLocks=nextLocks else granted=false end
        end
    end
    rednet.send(id,{type="entry_reply",key=msg.key,token=msg.token,action=msg.type,granted=granted},entryProtocol)
end
local function mineRecord(name)
    local z=localMines[name]
    if z then
        return {zone=z,minY=z.minY,maxY=z.maxY,maxSize=math.min(32,z.maxX-z.minX+1,z.maxZ-z.minZ+1),
            seen=os.clock(),managed=true,id=hqID}
    end
    return mines[name]
end
local function receiveMine(id,msg)
    if type(msg)~="table" then return end
    if msg.type=="zone_request" and type(msg.name)=="string" then
        local z=localMines[msg.name]
        rednet.send(id,z and {type="zone",zone=copyZone(z)} or {type="zone_missing",name=msg.name},mineProtocol)
        return
    end
    if msg.type~="zone" or type(msg.zone)~="table" then return end
    local z=msg.zone
    if type(z.name)~="string" or not z.name:match("^[%w_-]+$") or #z.name>32 then return end
    if not number(z.minY) or not number(z.maxY) or z.minY%1~=0 or z.maxY%1~=0
        or z.minY< -64 or z.maxY>319 or z.minY>z.maxY then return end
    local full=validZone(z)
    if full then reserveMineName(id,z.name) end
    local maxSize=full and math.min(32,z.maxX-z.minX+1,z.maxZ-z.minZ+1) or 32
    mines[z.name]={minY=z.minY,maxY=z.maxY,maxSize=maxSize,id=id,seen=os.clock(),
        zone=full and copyZone(z) or nil}
end
local function mineNames()
    local names,seen={},{}
    for name in pairs(localMines) do names[#names+1]=name;seen[name]=true end
    for name,m in pairs(mines) do
        if not seen[name] and os.clock()-m.seen<timeout then names[#names+1]=name end
    end
    table.sort(names)
    return names
end
local function isLive(d)
    return d and os.clock()-d.seen<timeout
end
local function assignment(id)
    local a=assignments[id]
    if type(a)~="table" then
        a={shaft=1,y=60,expand=false,kind="strip",size=8}
        assignments[id]=a
    end
    a.expand=a.expand==true
    a.kind=a.kind=="quarry" and "quarry" or "strip"
    if not number(a.shaft) or a.shaft%1~=0 or a.shaft<1 or a.shaft>512 then a.shaft=1 end
    local names=mineNames()
    if type(a.mine)~="string" and #names>0 then
        a.mine=names[1]
        local m=mineRecord(a.mine);a.y=math.floor((m.minY+m.maxY)/2)
        persist()
    end
    if not number(a.y) or a.y%1~=0 then a.y=60 end
    local m=mineRecord(a.mine)
    if m then a.y=math.max(m.minY,math.min(m.maxY,a.y)) end
    if not number(a.size) or a.size%1~=0 then a.size=8 end
    a.size=math.max(1,math.min(m and m.maxSize or 32,a.size))
    if not number(a.bottom) or a.bottom%1~=0 then a.bottom=a.y-8 end
    a.bottom=math.max(m and m.minY or -64,math.min(a.y,a.bottom))
    local d=drones[id]
    local upper=d and d.home and d.home.y or 319
    if not number(a.qTop) or a.qTop%1~=0 then a.qTop=d and d.home and math.max(-64,d.home.y-1) or 60 end
    a.qTop=math.max(-64,math.min(319,upper,a.qTop))
    if not number(a.qBottom) or a.qBottom%1~=0 then a.qBottom=math.max(-64,a.qTop-8) end
    a.qBottom=math.max(-64,math.min(a.qTop,a.qBottom))
    if not number(a.qSize) or a.qSize%1~=0 then a.qSize=8 end
    a.qSize=math.max(1,math.min(32,a.qSize))
    if not number(a.qStart) or a.qStart%1~=0 then a.qStart=math.max(2,a.shaft+1) end
    a.qStart=math.max(2,math.min(512,a.qStart))
    return a
end
local function nextMine(id)
    local a=assignment(id)
    local names=mineNames()
    if #names==0 then feedback="No mine registries online";return end
    local index=0
    for i,name in ipairs(names) do if a.mine==name then index=i;break end end
    a.mine=names[index%#names+1]
    local m=mineRecord(a.mine);a.y=math.floor((m.minY+m.maxY)/2)
    a.bottom=math.max(m.minY,a.y-8)
    a.size=math.min(a.size,m.maxSize)
    persist()
end
local function adjust(id,key,delta)
    local a=assignment(id)
    local m=mineRecord(a.mine)
    if key=="qTop" then
        local d=drones[id];local upper=d and d.home and d.home.y or 319
        a.qTop=math.max(-64,math.min(319,upper,a.qTop+delta));a.qBottom=math.min(a.qTop,a.qBottom)
    elseif key=="qBottom" then a.qBottom=math.max(-64,math.min(a.qTop,a.qBottom+delta))
    elseif key=="qSize" then a.qSize=math.max(1,math.min(32,a.qSize+delta))
    elseif key=="qStart" then a.qStart=math.max(2,math.min(512,a.qStart+delta));feedback="Quarry near edge: blocks ahead of dock"
    elseif key=="y" or key=="bottom" then
        if not m then feedback="Select an online mine";return end
        if key=="y" then
            a.y=math.min(m.maxY,math.max(m.minY,a.y+delta))
            a.bottom=math.max(m.minY,math.min(a.y,a.bottom))
        else
            a.bottom=math.max(m.minY,math.min(a.y,a.bottom+delta))
        end
    elseif key=="size" then
        a.size=math.max(1,math.min(m and m.maxSize or 32,a.size+delta))
    else
        a.shaft=math.min(512,math.max(1,a.shaft+delta))
        feedback="Shaft start = clear blocks ahead of dock"
    end
    persist()
end
local function preset(id)
    local a=assignment(id)
    local m=mineRecord(a.mine)
    if not m then feedback="Select an online mine";return end
    local levels={-64,-59,-58,-16,0,16,48,60,96}
    local eligible={}
    for _,y in ipairs(levels) do if y>=m.minY and y<=m.maxY then eligible[#eligible+1]=y end end
    if #eligible==0 then feedback="No presets in this mine; use Mining Y";return end
    local idx=1
    for i,y in ipairs(eligible) do if y>a.y then idx=i;break end end
    a.y=eligible[idx];a.bottom=math.max(m.minY,math.min(a.y,a.bottom))
    persist();feedback="Mining Y preset: "..a.y
end
local function command(id,action)
    local d=drones[id]
    if not isLive(d) then feedback="Drone offline";return end
    if not d.remote then feedback="Drone not paired; update/boot it near HQ";return end
    local job
    if action=="DEPLOY" then
        if d.busy then feedback="Mission already active";return end
        local a=assignment(id)
        local m=mineRecord(a.mine)
        if a.kind=="quarry" then
            job={kind="quarry",independent=true,y=a.qTop,bottom=a.qBottom,size=a.qSize,shaft=a.qStart,expand=false}
        else
            if not m or os.clock()-m.seen>=timeout then feedback="Select an online mine";return end
            job={mine=a.mine,y=a.y,shaft=a.shaft,expand=a.expand,kind="strip"}
        end
    end
    serial=serial+1
    local req=tostring(hqID)..":"..serial
    local sent=rednet.send(id,{type="command",action=action,job=job,request=req},controlProtocol)
    if not sent then feedback="Command send failed";return end
    pending[req]={id=id,seen=os.clock(),action=action}
    feedback=action.." sent to "..d.name
end
local function receiveAck(id,msg)
    if type(msg)~="table" or msg.type~="ack" then return end
    local p=pending[msg.request]
    if not p or p.id~=id then return end
    pending[msg.request]=nil
    feedback=(msg.accepted==true and "ACK: " or "Rejected: ")..clean(msg.detail or p.action)
end
local function statusColor(d)
    if not isLive(d) then return colors.red end
    if d.status=="BEDROCK" then return colors.yellow end
    if d.status=="OUT_OF_BOUNDS" or d.status=="BLOCKED" or d.status=="DOCK_ERROR" or d.status=="RECOVERY" or d.status=="ZONE_ERROR" or d.status=="RANGE_LIMIT" then return colors.red end
    if d.status=="WAIT_BLOCK" or d.status=="WAIT_ENTRY" or d.status=="WAIT_GPS" or d.status=="WAIT_MINE" or d.status=="PAUSED" then return colors.yellow end
    return colors.lime
end
local function loadDraft(name)
    local record=mineRecord(name)
    if not record or not record.zone then
        draft=nil;setupName=name;dirty=false
        feedback="No complete coordinates received for mine"
        return
    end
    setupName=name;draft=copyZone(record.zone);dirty=false
    feedback=record.managed and "HQ-managed mine; edit and SAVE" or "External mine; SAVE to manage on HQ"
end
local function openSetup()
    screen="mines"
    local names=mineNames()
    local preferred=selected and assignment(selected).mine
    if preferred and mineRecord(preferred) then loadDraft(preferred)
    elseif #names>0 then loadDraft(names[1])
    else draft=nil;setupName=nil;dirty=false;feedback="Create a mine with NEW" end
end
local function nextSetup()
    if dirty then feedback="SAVE or CANCEL changes first";return end
    local names=mineNames()
    if #names==0 then feedback="No mines yet; press NEW";return end
    local idx=0
    for i,name in ipairs(names) do if name==setupName then idx=i;break end end
    loadDraft(names[idx%#names+1])
end
local function newMine()
    if dirty then feedback="SAVE or CANCEL changes first";return end
    local origin=selected and drones[selected] and drones[selected].home
    if not origin then
        for _,d in pairs(drones) do if d.home then origin=d.home;break end end
    end
    if not origin then
        feedback="Register a drone dock first to anchor new coordinates"
        return
    end
    if not namesStorageOK then feedback="Name registry unreadable; check HQ storage";return end
    local name=nextName("mine")
    if not name then feedback="No unused mine names";return end
    setupName=name
    -- Same-block draft is intentionally not an automatic excavation zone.
    -- The operator must move the bounds away from the dock and SAVE.
    draft={name=setupName,minX=origin.x,maxX=origin.x,minY=origin.y,maxY=origin.y,minZ=origin.z,maxZ=origin.z}
    dirty=true
    feedback="Set both corners AWAY from dock before SAVE"
end
local function changeBound(key,delta)
    if not draft then return end
    local value=draft[key]+delta
    if key=="minY" or key=="maxY" or key=="entryY" then value=math.max(-64,math.min(319,value))
    else value=math.max(-29999999,math.min(29999999,value)) end
    draft[key]=value;dirty=true
    feedback=key:sub(1,5)=="entry" and "Unsaved entrance changes" or "Unsaved boundary changes"
end
local function saveDraft()
    if not validZone(draft) then feedback="Invalid bounds: min <= max; X/Z span <= 256";return end
    local old=mineRecord(draft.name)
    old=old and old.zone
    local changing=not old or old.entryX~=draft.entryX or old.entryY~=draft.entryY or old.entryZ~=draft.entryZ
    if changing then
        -- Do not move a live shaft definition while a drone may be travelling it.
        if old and old.entryX and entryLocks[tostring(old.entryX)..":"..tostring(old.entryZ)] then
            feedback="Shaft occupied; recall and dock drones first";return
        end
        for _,d in pairs(drones) do
            if d.busy and d.mine==draft.name then feedback="Recall active mine drones first";return end
        end
    end
    -- Prevent accidental authorization over a known registered docking block.
    for _,d in pairs(drones) do
        local p=d.home
        if p and draft.entryX==p.x and draft.entryZ==p.z then
            feedback="Refused: shaft intersects a registered dock";return
        end
        if p and p.x>=draft.minX and p.x<=draft.maxX and p.y>=draft.minY and p.y<=draft.maxY
            and p.z>=draft.minZ and p.z<=draft.maxZ then
            feedback="Refused: mine contains a registered dock";return
        end
    end
    local updated={}
    for name,z in pairs(localMines) do updated[name]=z end
    updated[draft.name]=copyZone(draft)
    local ok,err=persistMines(updated)
    if not ok then feedback="Mine save failed: "..tostring(err);return end
    localMines=updated;dirty=false
    feedback="Saved on HQ; active missions keep old bounds"
end
local function cancelDraft()
    dirty=false
    if setupName and mineRecord(setupName) then loadDraft(setupName)
    else
        local names=mineNames()
        if #names>0 then loadDraft(names[1])
        else setupName=nil;draft=nil;feedback="No saved mine" end
    end
end
local function importEntry()
    local ext=mines[setupName] and mines[setupName].zone
    if not ext or not ext.entryX then feedback="No GPS entrance received";return end
    draft.entryX,draft.entryY,draft.entryZ=ext.entryX,ext.entryY,ext.entryZ
    dirty=true;feedback="Entrance copied; SAVE to apply"
end
local function setEntry()
    if draft.entryX then return end
    local d=selected and drones[selected]
    local p=d and d.home
    draft.entryX,draft.entryY,draft.entryZ=p and p.x or draft.minX,p and p.y or draft.maxY,p and p.z or draft.minZ
    dirty=true;feedback="Adjust XYZ to the actual EMPTY shaft block"
end
local function drawCoordinate(row,key,label,width,at,button)
    at(row,1,label..": "..draft[key])
    if width>=46 then
        button(row,17,"-64",function()changeBound(key,-64)end)
        button(row,22,"-16",function()changeBound(key,-16)end)
        button(row,27,"-1",function()changeBound(key,-1)end)
        button(row,31,"+1",function()changeBound(key,1)end)
        button(row,35,"+16",function()changeBound(key,16)end)
        button(row,40,"+64",function()changeBound(key,64)end)
    else
        button(row,17,"-16",function()changeBound(key,-16)end)
        button(row,22,"-1",function()changeBound(key,-1)end)
        button(row,26,"+1",function()changeBound(key,1)end)
        button(row,30,"+16",function()changeBound(key,16)end)
    end
end
local function drawEntrySetup(width,height,at,button)
    at(1,1,"HIVE | ENTRANCE SETUP",colors.lime)
    button(1,width-6,"BACK",function()screen="mines" end)
    at(2,1,"Mine: "..setupName..(dirty and " | UNSAVED" or ""),dirty and colors.yellow or colors.gray)
    at(3,1,"Set the actual shaft block, not the computer",colors.gray)
    if draft.entryX then
        drawCoordinate(5,"entryX","Entry X",width,at,button)
        drawCoordinate(6,"entryY","Entry Y",width,at,button)
        drawCoordinate(7,"entryZ","Entry Z",width,at,button)
        button(9,1,"CLEAR",function()
            draft.entryX,draft.entryY,draft.entryZ=nil,nil,nil;dirty=true;feedback="Manual shaft selected; SAVE to apply"
        end,colors.orange)
    else
        at(5,1,"Manual shaft (no shared entrance)",colors.gray)
        button(9,1,"SET XYZ",setEntry)
    end
    local ext=mines[setupName] and mines[setupName].zone
    if ext and ext.entryX then button(9,12,"IMPORT GPS",importEntry) end
    button(11,1,"SAVE",saveDraft,colors.lime)
    button(11,9,"CANCEL",function()cancelDraft();screen="mines" end,colors.orange)
    at(13,1,"Recall drones before moving a shared shaft",colors.gray)
    at(height,1,feedback,colors.yellow)
end
local function drawMineSetup(width,height,at,button)
    at(1,1,"HIVE | MINE SETUP",colors.lime)
    button(1,width-6,"FLEET",function()
        if dirty then feedback="SAVE or CANCEL changes first"
        else screen="fleet";feedback="Select drone to assign mine" end
    end)
    at(2,1,"Mine: "..(setupName or "None"):sub(1,math.max(1,width-19)))
    button(2,width-13,"NEXT",nextSetup)
    button(2,width-6,"NEW",newMine)
    if not draft then at(4,1,"No editable mine selected",colors.gray);at(height,1,feedback,colors.yellow);return end
    local record=mineRecord(setupName)
    at(3,1,(record and record.managed and "HQ-managed" or record and "External registry" or "New mine")..(dirty and " | UNSAVED" or ""),dirty and colors.yellow or colors.gray)
    local labels={"X min","X max","Y min","Y max","Z min","Z max"}
    for i,key in ipairs(axes) do
        local row=3+i
        drawCoordinate(row,key,labels[i],width,at,button)
    end
    local ext=mines[setupName] and mines[setupName].zone
    if draft.entryX then
        at(10,1,("Entry: %d,%d,%d"):format(draft.entryX,draft.entryY,draft.entryZ):sub(1,width-14),colors.cyan)
    else at(10,1,"Entry: manual shaft",colors.gray) end
    button(10,width-12,"EDIT",function()screen="entry" end)
    if ext and ext.entryX then button(10,width-5,"GPS",importEntry) end
    button(11,1,"Y MIN -64",function()draft.minY=-64;dirty=true;feedback="Unsaved minimum Y: -64" end)
    button(11,15,"SAVE",saveDraft,colors.lime)
    button(11,24,"CANCEL",cancelDraft,colors.orange)
    at(12,1,validZone(draft) and "Bounds valid" or "Invalid bounds",validZone(draft) and colors.lime or colors.red)
    at(13,1,"Inclusive corners; exclude all base structures",colors.gray)
    at(height,1,feedback,colors.yellow)
end

local function draw()
    local width,height=monitor.getSize()
    touches={}
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
    local function at(row,col,value,color)
        if row<1 or row>height or col<1 or col>width then return end
        monitor.setCursorPos(col,row)
        monitor.setTextColor(color or colors.white)
        monitor.write(tostring(value):sub(1,width-col+1))
    end
    local function button(row,col,label,fn,color)
        local value="["..label.."]"
        if row>height or col+#value-1>width then return end
        at(row,col,value,color or colors.cyan)
        touches[#touches+1]={row=row,left=col,right=col+#value-1,fn=fn}
    end
    if screen=="mines" or screen=="entry" then
        if width<36 or height<15 then at(1,1,"Larger monitor needed",colors.yellow);return end
        if screen=="entry" then drawEntrySetup(width,height,at,button) else drawMineSetup(width,height,at,button) end
        return
    end
    local ids,online={},0
    for id,d in pairs(drones) do ids[#ids+1]=id;if isLive(d) then online=online+1 end end
    table.sort(ids)
    at(1,1,"HIVE | FLEET CONTROL",colors.lime)
    if width>=36 and height>=15 then button(1,width-6,"MINES",openSetup) end
    at(2,1,"Online: "..online.."/"..#ids.." | v0.7.2")
    if #ids==0 then at(4,1,"Waiting for drones...",colors.gray);return end
    if width<36 or height<15 then
        at(4,1,"Use a larger advanced monitor",colors.yellow)
        at(5,1,"Need at least 36 x 15 characters")
        return
    end
    if not selected or not drones[selected] then selected=ids[1] end
    local a=assignment(selected)
    local quarry=a.kind=="quarry"
    if quarry and height<17 then at(4,1,"Quarry controls need height 17+",colors.yellow);button(5,1,"STRIP",function()a.kind="strip";persist()end);return end
    local footer=height-(quarry and 12 or 10)
    local capacity=math.max(1,footer-4)
    local pages=math.ceil(#ids/capacity)
    page=math.max(1,math.min(page,pages))
    at(3,1,"Drones "..page.."/"..pages,colors.gray)
    button(3,width-11,"<",function()page=math.max(1,page-1)end)
    button(3,width-6,">",function()page=math.min(pages,page+1)end)
    for i=(page-1)*capacity+1,math.min(page*capacity,#ids) do
        local id=ids[i]
        local d=drones[id]
        local row=4+(i-1)%capacity
        at(row,1,(id==selected and "> " or "  ")..d.name.." | "..(isLive(d) and d.status or "OFFLINE"),statusColor(d))
        touches[#touches+1]={row=row,left=1,right=width,fn=function()selected=id;feedback="Selected "..d.name end}
    end
    local d=drones[selected]
    at(footer,1,d.name.." | "..(isLive(d) and d.status or "OFFLINE"),statusColor(d))
    at(footer+1,1,"Fuel: "..tostring(d.fuel).." | Slots: "..d.occupied.."/16")
    at(footer+2,1,"XYZ: "..d.position)
    at(footer+3,1,(d.kind=="quarry" and (d.independent and "Column:" or ("Layer:"..(d.segment+1).."/"..d.layers.." Row:")) or ("S:"..(d.segment+1).." L:"))..d.lane.."/"..d.lanes.." T:"..d.progress.."/"..d.length.." Ore:"..d.ore.." D:"..d.docks)
    if isLive(d) and d.status=="WAIT_BLOCK" and d.blockedBlock then
        at(footer+4,1,"UNKNOWN BLOCK",colors.yellow)
        at(footer+5,1,d.blockedBlock,colors.white)
        local rule=blockRules[d.blockedBlock]
        if not rule then
            button(footer+6,1,"ALLOW",function()decideBlock(selected,d.blockedBlock,"allow")end,colors.lime)
            button(footer+6,12,"BLOCK",function()decideBlock(selected,d.blockedBlock,"block")end,colors.orange)
        else at(footer+6,1,"Decision: "..rule.."; awaiting drone",colors.gray) end
        button(footer+7,1,"RECALL",function()command(selected,"RECALL")end,colors.orange)
        at(footer+8,1,"ALLOW/BLOCK applies to whole fleet",colors.gray)
        at(height,1,feedback,colors.yellow)
        return
    end
    at(footer+4,1,quarry and "Independent quarry" or "Mine: "..(a.mine or "None"):sub(1,math.max(1,width-23)))
    button(footer+4,width-15,quarry and "QUARRY" or "STRIP",function()
        a.kind=quarry and "strip" or "quarry";persist()
        feedback=a.kind=="quarry" and "Quarry: own footprint, no mine needed" or "Strip mining selected"
    end,colors.info or colors.cyan)
    if not quarry then button(footer+4,width-6,"MINE>",function()nextMine(selected)end) end
    local function adjustRow(row,label,value,key,large)
        at(row,1,label..value)
        button(row,17,"-"..large,function()adjust(selected,key,-large)end)
        button(row,22,"-1",function()adjust(selected,key,-1)end)
        button(row,27,"+1",function()adjust(selected,key,1)end)
        button(row,32,"+"..large,function()adjust(selected,key,large)end)
    end
    adjustRow(footer+5,quarry and "Top Y: " or "Mining Y: ",quarry and a.qTop or a.y,quarry and "qTop" or "y",8)
    if not quarry then
        if width>=44 then button(footer+5,37,"LEVEL>",function()preset(selected)end)
        else touches[#touches+1]={row=footer+5,left=1,right=15,fn=function()preset(selected)end} end
    end
    local selectedMine=mineRecord(a.mine)
    if quarry then
        adjustRow(footer+6,"Quarry start:",a.qStart,"qStart",5)
        adjustRow(footer+7,"Bottom Y: ",a.qBottom,"qBottom",8)
        if width>=44 then button(footer+7,37,"-64",function()a.qBottom=-64;persist()end,colors.cyan) end
        adjustRow(footer+8,"Size: ",a.qSize.."x"..a.qSize,"qSize",4)
    elseif selectedMine and selectedMine.zone and selectedMine.zone.entryX then
        local z=selectedMine.zone
        at(footer+6,1,("GPS entrance: %d,%d,%d"):format(z.entryX,z.entryY,z.entryZ),colors.cyan)
    else
        adjustRow(footer+6,"Shaft start:",a.shaft.."b","shaft",5)
        touches[#touches+1]={row=footer+6,left=1,right=15,fn=function()feedback="Shaft start = clear blocks ahead of dock" end}
    end
    local deployRow=footer+(quarry and 9 or 7)
    button(deployRow,1,"DEPLOY",function()command(selected,"DEPLOY")end,colors.lime)
    button(deployRow,12,"PAUSE",function()command(selected,"PAUSE")end,colors.yellow)
    button(deployRow,22,"RESUME",function()command(selected,"RESUME")end,colors.lime)
    button(deployRow+1,1,"RECALL",function()command(selected,"RECALL")end,colors.orange)
    button(deployRow+1,12,"RECALL ALL",function()
        local count=0
        for id,drone in pairs(drones) do
            if isLive(drone) and drone.remote and drone.busy then command(id,"RECALL");count=count+1 end
        end
        feedback="Recall requested for "..count.." active drones"
    end,colors.orange)
    if not quarry then
        button(deployRow+1,26,a.expand and "EXP:ON" or "EXP:OFF",function()
            a.expand=not a.expand;persist()
            feedback=a.expand and "Expansion ON: forward corridor authorized" or "Expansion OFF: fixed mine bounds"
        end,a.expand and colors.lime or colors.gray)
    end
    at(deployRow+2,1,d.detail~="" and d.detail or ("ID: "..selected),colors.lightGray)
    at(deployRow+3,1,feedback,colors.yellow)
end

print("HIVE headquarters online. Touch the monitor to control drones.")
local monitorName=peripheral.getName(monitor)
local timer=os.startTimer(1)
local discoveryTick=0
rednet.broadcast({type="discover"},mineProtocol)
draw()
while true do
    local event,a,b,c=os.pullEvent()
    if event=="rednet_message" then
        if c==protocol then receive(a,b);assignDroneName(a,b)
        elseif c==identityProtocol then receiveIdentity(a,b)
        elseif c==blockProtocol then receiveBlock(a,b)
        elseif c==mineProtocol then receiveMine(a,b)
        elseif c==entryProtocol then receiveEntry(a,b)
        elseif c==controlProtocol then receiveAck(a,b) end
    elseif event=="monitor_touch" and a==monitorName then
        for _,hit in ipairs(touches) do
            if c==hit.row and b>=hit.left and b<=hit.right then hit.fn();break end
        end
    elseif event=="timer" and a==timer then
        timer=os.startTimer(1)
        discoveryTick=discoveryTick+1
        if discoveryTick>=5 then rednet.broadcast({type="discover"},mineProtocol);discoveryTick=0 end
        for req,p in pairs(pending) do
            if os.clock()-p.seen>=10 then pending[req]=nil;feedback="No acknowledgement: "..p.action end
        end
    end
    draw()
end
