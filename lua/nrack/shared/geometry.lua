-- Sizes and positions shared by entities, rendering and the model build script (see SPEC.md).
NRACK = NRACK or {}

NRACK.U = 1.75
NRACK.RackBase = 4
NRACK.DevDepth = 22
NRACK.DevModel = { [1] = "models/nrack/dev_1u.mdl", [2] = "models/nrack/dev_2u.mdl", [4] = "models/nrack/dev_4u.mdl", [6] = "models/nrack/dev_6u.mdl" }
NRACK.DevMass = { [1] = 12, [2] = 20, [4] = 35, [6] = 30 }

function NRACK.RackModel(size) return "models/nrack/rack_" .. size .. "u.mdl" end
function NRACK.DevH(defKey) return NRACK.Defs[defKey].u * NRACK.U end
function NRACK.UBottom(u) return NRACK.RackBase + (u - 1) * NRACK.U end
function NRACK.MountPos(u) return Vector(0.3, 0, NRACK.UBottom(u)) end

-- Face coords: fx inches from the left edge, fy inches down from the top, as seen from the front.
function NRACK.FaceLocal(defKey, fx, fy) return Vector(0.03, fx - 9.5, NRACK.DevH(defKey) - fy) end

-- Same layout as design/app.js portBoxes(); the model script bakes the built-in ports into the front textures.
function NRACK.PortBoxes(defKey, nics)
    local f = NRACK.Defs[defKey]
    local H = f.u * NRACK.U
    local rj, sf = {}, {}
    for _, p in ipairs(NRACK.Ports(defKey, nics)) do
        if p.conn == "rj45" then rj[#rj + 1] = p else sf[#sf + 1] = p end
    end
    local srv = f.kind == "server" or f.kind == "nas"
    local start = f.ext and 7 or 1.2              -- ports on the left; branding and status sit on the right
    local stop = srv and 6.4 or 15.2
    local pw, ph, sw, gap = .52, .42, .7, .1
    local rjCols, sfCols = math.ceil(#rj / 2), math.ceil(#sf / 2)
    local need = rjCols * (pw + gap) + (sfCols > 0 and (.35 + sfCols * (sw + gap)) or 0)
    local sc = need > 0 and math.min(1, (stop - start) / need) or 1
    local y0 = H / 2 - ph - .06
    local out = {}
    for n, p in ipairs(rj) do
        local i = n - 1
        out[#out + 1] = { p = p, x = start + math.floor(i / 2) * (pw + gap) * sc, y = y0 + (i % 2) * (ph + .12), w = pw * sc, h = ph }
    end
    local sx = start + (rjCols * (pw + gap) + (rjCols > 0 and .35 or 0)) * sc
    for n, p in ipairs(sf) do
        local i = n - 1
        out[#out + 1] = { p = p, x = sx + math.floor(i / 2) * (sw + gap) * sc, y = y0 + .05 + (i % 2) * (ph + .12), w = sw * sc, h = .32 }
    end
    return out
end

-- Owner, CPPI friend (FPP) or superadmin.
function NRACK.CanTouch(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return false end
    if ply:IsSuperAdmin() then return true end
    if ent.GetPublic and ent:GetPublic() then return true end -- a map fiber point: open to everyone (server/points.lua guards unplugging)
    local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
    if owner == ply then return true end
    if ent.Getowning_ent and ent:Getowning_ent() == ply then return true end
    if SERVER and not ent.CPPIGetOwner and ent:GetCreator() == ply then return true end -- plain sandbox, no prop protection
    return ent.CPPICanPhysgun and ent:CPPICanPhysgun(ply) or false
end

-- Clients reject models the server never precached.
for _, m in pairs(NRACK.DevModel) do util.PrecacheModel(m) end
for _, s in ipairs({ 12, 24, 42 }) do util.PrecacheModel(NRACK.RackModel(s)) end
util.PrecacheModel("models/nrack/wallport.mdl")
util.PrecacheModel("models/nrack/antenna_5g.mdl")
