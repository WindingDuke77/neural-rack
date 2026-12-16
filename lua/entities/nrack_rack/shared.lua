ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Server rack"
ENT.Category = "Neural Rack"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH

function ENT:SetupDataTables()
    self:NetworkVar("Int", 0, "Size")
    self:NetworkVar("String", 0, "RackName")
    self:NetworkVar("Entity", 0, "owning_ent") -- DarkRP
end

-- Mounted devices, keyed by bottom U.
function ENT:Devices()
    local out = {}
    for _, e in ipairs(self:GetChildren()) do
        -- e.GetU: a device that just reached this client can be a child before its network vars are set up
        if e:GetClass() == "nrack_device" and e.GetU and e:GetU() > 0 then out[e:GetU()] = e end
    end
    return out
end

-- Can a device of defKey sit with its bottom at U `u`? `ignore` is a device to leave out (the one being moved).
function ENT:FreeAt(defKey, u, ignore)
    local h = NRACK.Defs[defKey].u
    local top = u + h - 1
    if u < 1 or top > self:GetSize() then return false end
    for bu, e in pairs(self:Devices()) do
        if e ~= ignore and u <= bu + e:DefT().u - 1 and top >= bu then return false end
    end
    return true
end

-- Mounted device whose U range the player's aim crosses on the rack front, if any.
function ENT:DeviceAimedAt(ply)
    local o = self:WorldToLocal(ply:GetShootPos())
    local d = self:WorldToLocal(ply:GetShootPos() + ply:GetAimVector()) - o
    if o.x <= 0 or d.x >= -0.01 then return end
    local hit = o + d * (-o.x / d.x)
    if math.abs(hit.y) > 10.5 then return end
    local u = math.floor((hit.z - NRACK.RackBase) / NRACK.U) + 1
    for bu, e in pairs(self:Devices()) do
        if u >= bu and u < bu + e:DefT().u then return e end
    end
end
