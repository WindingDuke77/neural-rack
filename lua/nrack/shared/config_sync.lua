-- Config lookup (override -> default), permissions, and the shared net message name.
NRACK = NRACK or {}
NRACK.Overrides = NRACK.Overrides or {}
NRACK.SchemaByKey = {}
for _, f in ipairs(NRACK.ConfigSchema) do NRACK.SchemaByKey[f.key] = f end

-- Value from lua/nrack/nrack_config.lua, following dotted keys like "Job.salary".
function NRACK.ConfigDefault(key)
    local v = NRACK.Config
    for part in string.gmatch(key, "[^%.]+") do
        if type(v) ~= "table" then return nil end
        v = v[part]
    end
    return v
end

function NRACK.GetConfig(key)
    local o, d = NRACK.Overrides[key], NRACK.ConfigDefault(key)
    if key == "Prices" then
        local t = table.Copy(d or {})
        for k, v in pairs(o or {}) do t[k] = v end
        return t
    end
    if o ~= nil then return o end
    return d
end

-- Privileges registered with whichever admin mod is installed (see AdminSystem in nrack_config.lua).
NRACK.Privileges = {
    nrack_config = "Open the Neural Rack config editor",
    nrack_admin = "Use Neural Rack admin commands (give, demo, cleanup all) and touch anyone's racks",
}

function NRACK.HasPrivilege(ply, priv)
    if not IsValid(ply) then return true end -- server console
    if table.HasValue(NRACK.GetConfig("AdminGroups") or {}, ply:GetUserGroup()) then return true end
    local sys = NRACK.GetConfig("AdminSystem") or "auto"
    if sys == "groups" then return false end
    if (sys == "auto" or sys == "sam") and sam and ply.HasPermission then return ply:HasPermission(priv) == true end
    if (sys == "auto" or sys == "ulx") and ULib and ULib.ucl and ULib.ucl.query then return ULib.ucl.query(ply, priv) == true end
    if (sys == "auto" or sys == "cami") and CAMI and CAMI.PlayerHasAccess then
        local ok = false
        CAMI.PlayerHasAccess(ply, priv, function(has) ok = has end) -- every common CAMI source answers at once
        return ok == true
    end
    return false
end

function NRACK.CanConfigure(ply) return NRACK.HasPrivilege(ply, "nrack_config") end
function NRACK.IsAdmin(ply) return NRACK.HasPrivilege(ply, "nrack_admin") end

function NRACK.CanBuy(ply)
    local jobs = NRACK.GetConfig("AllowedJobs")
    if not jobs or #jobs == 0 then return true end
    local t = RPExtraTeams and RPExtraTeams[ply:Team()]
    return t ~= nil and table.HasValue(jobs, t.command)
end

if SERVER then util.AddNetworkString("nrack_config") end

-- Admin mods load after us (addons load alphabetically), so register on the first tick.
timer.Simple(0, function()
    for priv, help in SortedPairs(NRACK.Privileges) do
        if sam and sam.permissions and sam.permissions.add then sam.permissions.add(priv, "Neural Rack", "superadmin") end
        if ULib and ULib.ucl and ULib.ucl.registerAccess then ULib.ucl.registerAccess(priv, ULib.ACCESS_SUPERADMIN, help, "Neural Rack") end
        if CAMI and CAMI.RegisterPrivilege then CAMI.RegisterPrivilege({ Name = priv, MinAccess = "superadmin", Description = help }) end
    end
end)
