AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:Initialize()
    self:SetModel("models/nrack/antenna_5g.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:SetMass(25) phys:Wake() end
end

-- Keep the networked signal fresh even when no rack reads it yet (the hover card and bars show it).
function ENT:Think()
    NRACK.AntennaSignal(self)
    self:NextThink(CurTime() + 1)
    return true
end

-- health and destruction: server/health.lua
function ENT:OnTakeDamage(dmg) NRACK.TakeDamage(self, dmg) end
