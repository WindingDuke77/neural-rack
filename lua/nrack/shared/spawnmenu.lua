-- Q menu: one Entities entry per rack size and per device, plus the world items and the cable tool.
-- Each entry spawns our generic entity with a key value that says which rack size or device it is.
if not NRACK.GetConfig("SpawnMenu") then return end
local admin = NRACK.GetConfig("SpawnMenuAdminOnly")
local CAT = "Neural Rack"

for _, size in ipairs({ 12, 24, 42 }) do
    list.Set("SpawnableEntities", "nrack_rack_" .. size, {
        PrintName = size .. "U server rack", ClassName = "nrack_rack", Category = CAT, AdminOnly = admin,
        KeyValues = { nrack_size = tostring(size) },
    })
end

for _, group in ipairs(NRACK.ShopGroups) do
    for _, key in ipairs(group[2]) do
        local d = NRACK.Defs[key]
        if d and not d.ext and d.u then
            list.Set("SpawnableEntities", "nrack_dev_" .. key, {
                PrintName = d.name, ClassName = "nrack_device", Category = CAT, AdminOnly = admin,
                KeyValues = { nrack_def = key },
            })
        end
    end
end

list.Set("SpawnableEntities", "nrack_wallport", { PrintName = "ISP wall port", ClassName = "nrack_wallport", Category = CAT, AdminOnly = admin or NRACK.GetConfig("FiberPoints") == "map" })
list.Set("Weapon", "nrack_pointtool", { ClassName = "nrack_pointtool", PrintName = "Fiber point tool", Category = CAT, Spawnable = true, AdminOnly = true })
list.Set("SpawnableEntities", "nrack_antenna", { PrintName = "5G antenna", ClassName = "nrack_antenna", Category = CAT, AdminOnly = admin })
