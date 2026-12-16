AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:KeyValue(k, v)
    if k == "nrack_size" and NRACK.RackSizes[tonumber(v)] then self:SetSize(tonumber(v)) end
end

function ENT:Initialize()
    if not NRACK.RackSizes[self:GetSize()] then self:SetSize(42) end
    if self:GetRackName() == "" then self:SetRackName("Rack") end
    self:SetModel(NRACK.RackModel(self:GetSize()))
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:SetMass(200) phys:Wake() end
    NRACK.Unstick(self)
end

function ENT:DevicesChanged()
    self.nrackDirty = true
    hook.Run("NRACK.RackChanged", self)
end

-- E opens the rack app (pulling devices out has its own held key, see client/interact.lua).
function ENT:Use(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    -- the same E press that let go of a device (which then snapped in) must not also open the app
    if (ply.nrackMountedAt or 0) > CurTime() - 0.6 then return end
    if not NRACK.CanTouch(ply, self) then
        if DarkRP then DarkRP.notify(ply, 1, 4, "This rack belongs to someone else.") end
        return
    end
    hook.Run("NRACK.OpenRack", ply, self)
end

-- Removing a rack drops its devices on the floor in front of it instead of deleting them.
function ENT:OnRemove()
    for _, e in pairs(self:Devices()) do
        if IsValid(e) then e:Unmount() end
    end
end

-- health and destruction: server/health.lua
function ENT:OnTakeDamage(dmg) NRACK.TakeDamage(self, dmg) end
