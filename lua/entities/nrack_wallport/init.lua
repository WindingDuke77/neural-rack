AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:Initialize()
    self:SetModel("models/nrack/wallport.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:SetMass(3) phys:Wake() end
end

-- health and destruction: server/health.lua
function ENT:OnTakeDamage(dmg) NRACK.TakeDamage(self, dmg) end
