-- HIVE v0.5.1 headquarters: touchscreen fleet control.
local modem = peripheral.find("modem", function(_, m) return m.isWireless() end)
local monitor = peripheral.find("monitor")
assert(modem, "No wireless modem attached.")
assert(monitor, "No monitor connected.")
rednet.open(peripheral.getName(modem))
monitor.setTextScale(0.5)
local controlProtocol,mineProtocol="HIVE.control.v1","HIVE.mine.v1"
local hqID=os.getComputerID()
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
        docks = number(message.docks) and math.max(0, math.floor(message.docks)) or 0,
        detail = type(message.detail) == "string" and clean(message.detail):sub(1, 64) or "",
        remote = message.remote == true and message.hq == hqID,
        busy = message.busy == true,
        seen = os.clock()
    }
end

local mines,assignments,touches,pending = {},{},{},{}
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
local function receiveMine(id,msg)
    if type(msg)~="table" or msg.type~="zone" or type(msg.zone)~="table" then return end
    local z=msg.zone
    if type(z.name)~="string" or not z.name:match("^[%w_-]+$") or #z.name>32 then return end
    if not number(z.minY) or not number(z.maxY) or z.minY%1~=0 or z.maxY%1~=0
        or z.minY< -64 or z.maxY>319 or z.minY>z.maxY then return end
    mines[z.name]={minY=z.minY,maxY=z.maxY,id=id,seen=os.clock()}
end
local function mineNames()
    local names={}
    for name,m in pairs(mines) do if os.clock()-m.seen<timeout then names[#names+1]=name end end
    table.sort(names)
    return names
end
local function isLive(d)
    return d and os.clock()-d.seen<timeout
end
local function assignment(id)
    local a=assignments[id]
    if type(a)~="table" then
        a={shaft=1,y=60,expand=false}
        assignments[id]=a
    end
    a.expand=a.expand==true
    if not number(a.shaft) or a.shaft%1~=0 or a.shaft<1 or a.shaft>512 then a.shaft=1 end
    local names=mineNames()
    if type(a.mine)~="string" and #names>0 then
        a.mine=names[1]
        local m=mines[a.mine];a.y=math.floor((m.minY+m.maxY)/2)
        persist()
    end
    if not number(a.y) or a.y%1~=0 then a.y=60 end
    local m=mines[a.mine]
    if m then a.y=math.max(m.minY,math.min(m.maxY,a.y)) end
    return a
end
local function nextMine(id)
    local a=assignment(id)
    local names=mineNames()
    if #names==0 then feedback="No mine registries online";return end
    local index=0
    for i,name in ipairs(names) do if a.mine==name then index=i;break end end
    a.mine=names[index%#names+1]
    local m=mines[a.mine];a.y=math.floor((m.minY+m.maxY)/2)
    persist()
end
local function adjust(id,key,delta)
    local a=assignment(id)
    local m=mines[a.mine]
    if key=="y" then
        if not m then feedback="Select an online mine";return end
        a.y=math.min(m.maxY,math.max(m.minY,a.y+delta))
    else a.shaft=math.min(512,math.max(1,a.shaft+delta)) end
    persist()
end
local function command(id,action)
    local d=drones[id]
    if not isLive(d) then feedback="Drone offline";return end
    if not d.remote then feedback="Drone not paired; update/boot it near HQ";return end
    local job
    if action=="DEPLOY" then
        if d.busy then feedback="Mission already active";return end
        local a=assignment(id)
        local m=mines[a.mine]
        if not m or os.clock()-m.seen>=timeout then feedback="Select an online mine";return end
        job={mine=a.mine,y=a.y,shaft=a.shaft,expand=a.expand}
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
    if d.status=="OUT_OF_BOUNDS" or d.status=="BLOCKED" or d.status=="DOCK_ERROR" or d.status=="RECOVERY" or d.status=="ZONE_ERROR" or d.status=="RANGE_LIMIT" then return colors.red end
    if d.status=="WAIT_GPS" or d.status=="WAIT_MINE" or d.status=="PAUSED" then return colors.yellow end
    return colors.lime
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
    local ids,online={},0
    for id,d in pairs(drones) do ids[#ids+1]=id;if isLive(d) then online=online+1 end end
    table.sort(ids)
    at(1,1,"HIVE | FLEET CONTROL",colors.lime)
    at(2,1,"Online: "..online.."/"..#ids.." | v0.5.1")
    if #ids==0 then at(4,1,"Waiting for drones...",colors.gray);return end
    if width<36 or height<15 then
        at(4,1,"Use a larger advanced monitor",colors.yellow)
        at(5,1,"Need at least 36 x 15 characters")
        return
    end
    if not selected or not drones[selected] then selected=ids[1] end
    local footer=height-10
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
    local a=assignment(selected)
    at(footer,1,d.name.." | "..(isLive(d) and d.status or "OFFLINE"),statusColor(d))
    at(footer+1,1,"Fuel: "..tostring(d.fuel).." | Slots: "..d.occupied.."/16")
    at(footer+2,1,"XYZ: "..d.position)
    at(footer+3,1,"S:"..(d.segment+1).." L:"..d.lane.."/"..d.lanes.." T:"..d.progress.."/"..d.length.." Ore:"..d.ore.." D:"..d.docks)
    at(footer+4,1,"Mine: "..(a.mine or "None"):sub(1,width-14))
    button(footer+4,width-6,"MINE>",function()nextMine(selected)end)
    at(footer+5,1,"Y: "..a.y)
    button(footer+5,13,"-8",function()adjust(selected,"y",-8)end)
    button(footer+5,19,"-1",function()adjust(selected,"y",-1)end)
    button(footer+5,25,"+1",function()adjust(selected,"y",1)end)
    button(footer+5,31,"+8",function()adjust(selected,"y",8)end)
    at(footer+6,1,"Shaft: "..a.shaft)
    button(footer+6,13,"-5",function()adjust(selected,"shaft",-5)end)
    button(footer+6,19,"-1",function()adjust(selected,"shaft",-1)end)
    button(footer+6,25,"+1",function()adjust(selected,"shaft",1)end)
    button(footer+6,31,"+5",function()adjust(selected,"shaft",5)end)
    button(footer+7,1,"DEPLOY",function()command(selected,"DEPLOY")end,colors.lime)
    button(footer+7,12,"PAUSE",function()command(selected,"PAUSE")end,colors.yellow)
    button(footer+7,22,"RESUME",function()command(selected,"RESUME")end,colors.lime)
    button(footer+8,1,"RECALL",function()command(selected,"RECALL")end,colors.orange)
    button(footer+8,12,"RECALL ALL",function()
        local count=0
        for id,drone in pairs(drones) do
            if isLive(drone) and drone.remote and drone.busy then command(id,"RECALL");count=count+1 end
        end
        feedback="Recall requested for "..count.." active drones"
    end,colors.orange)
    button(footer+8,26,a.expand and "EXP:ON" or "EXP:OFF",function()
        a.expand=not a.expand;persist()
        feedback=a.expand and "Expansion ON: forward corridor authorized" or "Expansion OFF: fixed mine bounds"
    end,a.expand and colors.lime or colors.gray)
    at(footer+9,1,d.detail~="" and d.detail or ("ID: "..selected),colors.lightGray)
    at(footer+10,1,feedback,colors.yellow)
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
        if c==protocol then receive(a,b)
        elseif c==mineProtocol then receiveMine(a,b)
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
