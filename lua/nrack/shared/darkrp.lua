-- DarkRP: the Network Engineer job and every Neural Rack item in the F4 menu. Prices, limits and allowed jobs are read
-- live from the config, so in-game edits apply without a restart (except the job itself).
NRACK = NRACK or {}
local CAT = "Neural Rack"
local DEV_MODEL = NRACK.DevModel

local function ownerOf(e) return e.Getowning_ent and e:Getowning_ent() or (e.CPPIGetOwner and e:CPPIGetOwner()) end
local function count(ply, class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if ownerOf(e) == ply then n = n + 1 end end
    return n
end
-- MaxRacks / MaxDevices plus the player's VIP extra (shared/perks.lua)
function NRACK.LimitFor(ply, key)
    return (NRACK.GetConfig(key) or 0) + (NRACK.VipLimit and NRACK.VipLimit(ply, key == "MaxRacks" and "extraRacks" or "extraDevices") or 0)
end
local function canBuy(class, limitKey)
    return function(ply) return NRACK.CanBuy(ply) and (not limitKey or count(ply, class) < NRACK.LimitFor(ply, limitKey)) end
end
local function failMsg(class, limitKey, what)
    return function(ply)
        if not NRACK.CanBuy(ply) then return "Only " .. table.concat(NRACK.GetConfig("AllowedJobs") or {}, ", ") .. " can buy Neural Rack items." end
        return "You already own " .. NRACK.LimitFor(ply, limitKey) .. " " .. what .. ", the most allowed."
    end
end

local function spawner(class, setup)
    return function(ply, tr)
        local ent = ents.Create(class)
        if not IsValid(ent) then return end
        setup(ent) -- before Spawn so Initialize sees the def/size
        ent:SetPos(tr.HitPos)
        if ent.CPPISetOwner then ent:CPPISetOwner(ply) end
        if ent.Setowning_ent then ent:Setowning_ent(ply) end
        ent:SetCreator(ply)
        ent.SID = ply.SID
        ent:Spawn()
        ent:Activate()
        DarkRP.placeEntity(ent, tr, ply)
        local ph = ent:GetPhysicsObject()
        if IsValid(ph) then ph:Wake() end
        return ent
    end
end

local function priced(key) return { price = NRACK.Price(key), getPrice = function() return NRACK.Price(key) end } end

-- Clients build the job from defaults; the server sends the values it really used so both sides match.
function NRACK.PatchJob(j)
    local t = j and TEAM_NETENGINEER and RPExtraTeams and RPExtraTeams[TEAM_NETENGINEER]
    if not t then return end
    t.name, t.command, t.salary, t.max, t.description, t.model = j.name, j.command, j.salary, j.max, j.description, { j.model }
    team.SetUp(TEAM_NETENGINEER, j.name, t.color)
end

hook.Add("loadCustomDarkRPItems", "NRACK", function()
    local col = Color(22, 104, 227)
    DarkRP.createCategory({ name = CAT, categorises = "jobs", startExpanded = true, color = col, canSee = function() return true end, sortOrder = 60 })
    DarkRP.createCategory({ name = CAT .. ": Tools", categorises = "weapons", startExpanded = true, color = col, canSee = function() return true end, sortOrder = 60 })
    -- one F4 category per shop group, in shop order
    local ENT_CATS = { "Racks" }
    for _, g in ipairs(NRACK.ShopGroups) do ENT_CATS[#ENT_CATS + 1] = g[1] end
    ENT_CATS[#ENT_CATS + 1] = "World items"
    for i, name in ipairs(ENT_CATS) do
        DarkRP.createCategory({ name = CAT .. ": " .. name, categorises = "entities", startExpanded = true, color = col, canSee = function() return true end, sortOrder = 60 + i })
    end

    if NRACK.Config.Job.enabled then
        local function J(k) return NRACK.GetConfig("Job." .. k) end
        local c = NRACK.Config.Job.color
        NRACK.JobApplied = { name = J("name"), command = J("command"), salary = J("salary"), max = J("max"), description = J("description"), model = J("model") }
        TEAM_NETENGINEER = DarkRP.createJob(NRACK.JobApplied.name, {
            color = Color(c[1], c[2], c[3]), model = { NRACK.JobApplied.model }, description = NRACK.JobApplied.description,
            weapons = { "nrack_cabletool" }, command = NRACK.JobApplied.command, max = NRACK.JobApplied.max, salary = NRACK.JobApplied.salary,
            admin = 0, vote = false, hasLicense = false, category = CAT,
        })
    end

    for _, size in ipairs({ 12, 24, 42 }) do
        DarkRP.createEntity(size .. "U server rack", table.Merge(priced("rack" .. size), {
            ent = "nrack_rack", model = "models/nrack/rack_" .. size .. "u.mdl", max = 0, cmd = "buynrack" .. size, category = CAT .. ": Racks",
            customCheck = canBuy("nrack_rack", "MaxRacks"), CustomCheckFailMsg = failMsg("nrack_rack", "MaxRacks", "racks"),
            spawn = spawner("nrack_rack", function(e) e:SetSize(size) end),
        }))
    end
    for _, g in ipairs(NRACK.ShopGroups) do
        for _, k in ipairs(g[2]) do
            local d = NRACK.Defs[k]
            DarkRP.createEntity(d.name, table.Merge(priced(k), {
                ent = "nrack_device", model = DEV_MODEL[d.u], max = 0, cmd = "buynrack_" .. k, category = CAT .. ": " .. g[1],
                customCheck = canBuy("nrack_device", "MaxDevices"), CustomCheckFailMsg = failMsg("nrack_device", "MaxDevices", "devices"),
                spawn = spawner("nrack_device", function(e) e:SetDef(k) end),
            }))
        end
    end
    local world = { { "ant", "nrack_antenna", "models/nrack/antenna_5g.mdl" } }
    if NRACK.GetConfig("FiberPoints") ~= "map" then table.insert(world, 1, { "wall", "nrack_wallport", "models/nrack/wallport.mdl" }) end
    for _, w in ipairs(world) do
        DarkRP.createEntity(NRACK.Defs[w[1]].name, table.Merge(priced(w[1]), {
            ent = w[2], model = w[3], max = 2, cmd = "buynrack_" .. w[1], category = CAT .. ": World items",
            customCheck = canBuy(w[2]), CustomCheckFailMsg = failMsg(w[2]),
            spawn = spawner(w[2], function() end),
        }))
    end
    DarkRP.createShipment("Cable tool", table.Merge(priced("cabletool"), {
        model = "models/weapons/w_toolgun.mdl", entity = "nrack_cabletool", amount = 1, separate = true,
        pricesep = NRACK.Price("cabletool"), noship = true, category = CAT .. ": Tools",
        customCheck = function(ply) return NRACK.CanBuy(ply) end, CustomCheckFailMsg = failMsg("nrack_cabletool"),
    }))
end)
