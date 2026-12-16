-- Gets the models, materials and icons to players: from the Workshop content pack when WorkshopContent is set
-- (fast, cached by Steam), otherwise straight from this server (resource.AddFile; set up FastDL for big servers).
local ws = tostring(NRACK.GetConfig("WorkshopContent") or ""):match("^%s*(%d+)%s*$")
if ws then
    resource.AddWorkshop(ws)
    print("[Neural Rack] players get the content pack from Workshop item " .. ws)
    return
end

local function addAll(dir, pattern)
    local files, dirs = file.Find(dir .. "/" .. pattern, "GAME")
    for _, f in ipairs(files) do resource.AddFile(dir .. "/" .. f) end
    for _, d in ipairs(dirs) do addAll(dir .. "/" .. d, pattern) end
end
addAll("models/nrack", "*.mdl")
addAll("materials/nrack", "*.vmt")
addAll("materials/nrack", "*.vtf")
-- Q menu icons
for _, f in ipairs(file.Find("materials/entities/nrack_*.png", "GAME")) do resource.AddFile("materials/entities/" .. f) end
-- rack app icons
for _, f in ipairs(file.Find("materials/nrack/ui/*.png", "GAME")) do resource.AddFile("materials/nrack/ui/" .. f) end
