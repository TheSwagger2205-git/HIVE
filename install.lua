-- HIVE v0.7.2 installer
local args = {...}
local role = args[1]
local base = "https://raw.githubusercontent.com/TheSwagger2205-git/HIVE/main/"
local programs = { gps = "gps", controller = "controller", drone = "drone", mine = "mine" }

if not programs[role] then
    print("Usage: wget run <installer URL> <role>")
    print("Roles: controller | drone | gps X Y Z | mine NAME|auto X1 Y1 Z1 X2 Y2 Z2")
    return
end

local launchArgs = {}
if role == "gps" then
    for i = 2, 4 do
        local n = tonumber(args[i])
        if not n or n ~= math.floor(n) or math.abs(n) == math.huge then
            error("GPS requires actual integer block coordinates: gps X Y Z", 0)
        end
        launchArgs[#launchArgs + 1] = tostring(n)
    end
elseif role == "mine" then
    local name = args[2]
    assert(name and #name <= 32 and name:match("^[%w_-]+$"),
        "Use a unique mine name or auto for HQ numbering.")
    launchArgs[1] = name
    for j = 3, 8 do
        local n = tonumber(args[j])
        assert(n and n == math.floor(n) and math.abs(n) < math.huge,
            "Mine requires six integer coordinates: NAME X1 Y1 Z1 X2 Y2 Z2")
        launchArgs[#launchArgs + 1] = tostring(n)
    end
    if args[9] then
        assert(args[9]=="entrance" and ({north=true,south=true,east=true,west=true})[args[10]],"Append entrance north|south|east|west")
        launchArgs[8],launchArgs[9]=args[9],args[10]
    end
elseif role == "drone" and not turtle then
    error("Install the drone role on a turtle.", 0)
end

if not http or not http.get then
    error("HTTP is disabled. Enable it in the server's CC: Tweaked configuration.", 0)
end

local wireless = peripheral.find("modem", function(_, modem)
    return modem.isWireless()
end)
assert(wireless, "Attach/equip a wireless or Ender modem first.")
if role == "controller" then
    assert(peripheral.find("monitor"), "Connect a monitor to headquarters first.")
end

local path = "/hive/" .. role .. ".lua"
local startup = "/startup/hive.lua"
local marker = "-- Managed by HIVE installer\n"

-- Protect existing, unrelated startup scripts.
if fs.exists("/startup") and not fs.isDir("/startup") then
    error("An existing /startup file blocks the HIVE startup folder; not overwriting it.", 0)
end
if fs.exists(startup) then
    local old = assert(fs.open(startup, "r"))
    local contents = old.readAll()
    old.close()
    if contents:sub(1, #marker) ~= marker then
        error("An unrelated /startup/hive.lua already exists; not overwriting it.", 0)
    end
end

print("Downloading HIVE " .. role .. "...")
local response, err, failure = http.get(base .. role .. "/startup.lua")
if not response then
    if failure then failure.close() end
    error("Download failed: " .. tostring(err), 0)
end
local source = response.readAll()
response.close()
local compiled, syntaxErr = load(source, "@" .. path, "t", {})
if not compiled then
    error("Downloaded file is invalid Lua: " .. tostring(syntaxErr), 0)
end

local function writeFile(file, content)
    local handle = assert(fs.open(file, "w"))
    handle.write(content)
    handle.close()
end

fs.makeDir("/hive")
fs.makeDir("/startup")
writeFile(path, source)

local launch = marker .. "shell.run(" .. string.format("%q", path)
for _, value in ipairs(launchArgs) do
    launch = launch .. ", " .. string.format("%q", value)
end
launch = launch .. ")\n"
writeFile(startup, launch)

print("Installed " .. path .. " (auto-start enabled).")
if fs.exists("/startup.lua") then
    print("Note: an existing startup program may run before HIVE.")
end
print("Launching HIVE. Hold Ctrl+T to stop.")
shell.run(path, table.unpack(launchArgs))
