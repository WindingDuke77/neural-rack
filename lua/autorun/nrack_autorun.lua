--[[ Neural Rack loader

lua/nrack/
  nrack_config.lua    the settings file server owners edit (loaded first, on both sides)
  shared/             runs on server and client
  server/             runs on the server only
  client/             runs on the client only (client/uiparts/ is the bundled UI kit)
  tests/              never loaded automatically

Files listed in LOAD_FIRST load in that order; any other file in a folder loads after them, alphabetically.
]]
NRACK = NRACK or {}
NRACK.VERSION = "1.1.0"

local ROOT = "nrack/"
local LOAD_FIRST = {
    shared = { "catalogue.lua", "geometry.lua", "simulation.lua", "config_sync.lua", "cables.lua", "darkrp.lua", "spawnmenu.lua" },
    server = { "config_storage.lua", "cables.lua", "resources.lua" },
    client = { "uiparts/theme.lua", "uiparts/primitives.lua", "uiparts/layout.lua", "uiparts/registry.lua", "uiparts/toast.lua", "cables.lua", "config_editor.lua" },
}

local function filesIn(dir)
    local out, seen = {}, {}
    for _, f in ipairs(LOAD_FIRST[dir]) do
        if file.Exists(ROOT .. dir .. "/" .. f, "LUA") then out[#out + 1] = f seen[f] = true end
    end
    local function scan(sub)
        local files, dirs = file.Find(ROOT .. dir .. "/" .. sub .. "*", "LUA")
        table.sort(files)
        for _, f in ipairs(files) do
            if f:EndsWith(".lua") and not seen[sub .. f] then out[#out + 1] = sub .. f end
        end
        table.sort(dirs)
        for _, d in ipairs(dirs) do scan(sub .. d .. "/") end
    end
    scan("")
    return out
end

local count = 0
local function load(path, side)
    count = count + 1
    if side ~= "server" and SERVER then AddCSLuaFile(path) end
    if side == "shared" or (side == "server" and SERVER) or (side == "client" and CLIENT) then include(path) end
end

load(ROOT .. "nrack_config.lua", "shared")
for _, side in ipairs({ "shared", "server", "client" }) do
    for _, f in ipairs(filesIn(side)) do load(ROOT .. side .. "/" .. f, side) end
end

MsgC(Color(22, 104, 227), "[Neural Rack] ", color_white, "v" .. NRACK.VERSION .. " loaded " .. count .. " files\n")

-- The server never runs client files, so syntax errors in them would only show up on players' screens. Check them here.
if SERVER then
    local bad = 0
    for _, f in ipairs(filesIn("client")) do
        local path = ROOT .. "client/" .. f
        local err = CompileString(file.Read(path, "LUA") or "", path, false)
        if isstring(err) then bad = bad + 1 MsgC(Color(240, 96, 92), "[Neural Rack] client file error: ", color_white, err, "\n") end
    end
    for _, f in ipairs({ "entities/nrack_rack/cl_init.lua", "entities/nrack_device/cl_init.lua", "entities/nrack_wallport/cl_init.lua", "entities/nrack_antenna/cl_init.lua" }) do
        local err = CompileString(file.Read(f, "LUA") or "", f, false)
        if isstring(err) then bad = bad + 1 MsgC(Color(240, 96, 92), "[Neural Rack] client file error: ", color_white, err, "\n") end
    end
    if bad == 0 then MsgC(Color(22, 104, 227), "[Neural Rack] ", color_white, "client files compile\n") end
end
