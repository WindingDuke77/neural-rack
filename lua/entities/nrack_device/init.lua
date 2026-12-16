AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:SetupParts()
    local d = self:DefT()
    if not d.slots then return end
    self.parts = self.parts or {}
    for t in pairs(d.slots) do self.parts[t] = self.parts[t] or {} end
    self.psuMode = self.psuMode or "combined"
end

-- Set by the Q menu entry (see nrack/shared/spawnmenu.lua) before Spawn.
function ENT:KeyValue(k, v)
    if k == "nrack_def" and NRACK.Defs[v] then self:SetDef(v) end
end

function ENT:Initialize()
    if not NRACK.Defs[self:GetDef()] or NRACK.Defs[self:GetDef()].ext then self:SetDef("sw8") end
    local d = self:DefT()
    self:SetModel(NRACK.DevModel[d.u])
    if d.kind == "gateway" or d.kind == "switch" or d.kind == "firewall" or d.kind == "patch" then self:SetSkin(1) end -- silver body
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:SetMass(NRACK.DevMass[d.u] or 20) phys:Wake() end
    for i, m in ipairs(self:GetMaterials()) do
        if m:find("front", 1, true) then self:SetSubMaterial(i - 1, "nrack/fronts/" .. self:GetDef()) end
    end
    self:SetupParts()
    NRACK.Unstick(self)
end

function ENT:PartsChanged()
    self:SetNics(table.concat(self.parts and self.parts.nic or {}, ","))
    local rack = self:GetRack()
    if IsValid(rack) then rack:DevicesChanged() end
end

-- Nearest free bottom U to `want`, searching outward up to `reach` U.
local function nearestFree(rack, defKey, want, ignore, reach)
    for off = 0, reach do
        for _, u in ipairs(off == 0 and { want } or { want - off, want + off }) do
            if rack:FreeAt(defKey, u, ignore) then return u end
        end
    end
end

-- Rack and U the holder is aiming at: where the aim ray crosses a rack's front face.
function ENT:FindAimSnap(ply)
    local eye, aim = ply:GetShootPos(), ply:GetAimVector()
    local h, best, bestU, bestT = self:DefT().u, nil, nil, 250
    for _, rack in ipairs(ents.FindInSphere(eye, 250)) do
        if rack:GetClass() == "nrack_rack" and NRACK.CanTouch(ply, rack) then
            local o = rack:WorldToLocal(eye)
            local d = rack:WorldToLocal(eye + aim) - o
            if o.x > 0 and d.x < -0.01 then
                local t = -o.x / d.x
                local hit = o + d * t
                local top = NRACK.RackBase + rack:GetSize() * NRACK.U
                if t < bestT and math.abs(hit.y) < 11 and hit.z > NRACK.RackBase - 2 and hit.z < top + 2 then
                    local aimU = math.floor((hit.z - NRACK.RackBase) / NRACK.U) + 1
                    local want = math.Clamp(aimU - math.floor((h - 1) / 2), 1, rack:GetSize() - h + 1)
                    local u = nearestFree(rack, self:GetDef(), want, self, 2)
                    if u then best, bestU, bestT = rack, u, t end
                end
            end
        end
    end
    return best, bestU
end

-- Rack and U this device would snap to right now, or nil: where the holder aims, else the closest opening.
function ENT:FindSnap()
    local holder = self.nrackHolder
    if IsValid(holder) and holder:IsPlayer() then
        local r, u = self:FindAimSnap(holder)
        if r then return r, u end
    end
    local best, bestU, bestDist = nil, nil, math.huge
    local reach = NRACK.GetConfig and NRACK.GetConfig("SnapDistance") or 16
    for _, rack in ipairs(ents.FindInSphere(self:GetPos(), 110)) do
        if rack:GetClass() == "nrack_rack" and (not IsValid(holder) or NRACK.CanTouch(holder, rack)) then
            -- the device's front-bottom-centre in rack space: in front of the opening and within its width
            local lp = rack:WorldToLocal(self:GetPos())
            if lp.x > -NRACK.DevDepth and lp.x < reach and math.abs(lp.y) < 10 then
                local h = self:DefT().u
                local want = math.Round((lp.z - NRACK.RackBase) / NRACK.U) + 1
                want = math.Clamp(want, 1, rack:GetSize() - h + 1)
                local u = nearestFree(rack, self:GetDef(), want, self, 3)
                if u then
                    local dist = math.abs(lp.x) + math.abs(lp.z - NRACK.UBottom(u))
                    if dist < bestDist then best, bestU, bestDist = rack, u, dist end
                end
            end
        end
    end
    return best, bestU
end

function ENT:MountTo(rack, u)
    DropEntityIfHeld(self)
    self:SetParent(nil)
    self:PhysicsDestroy()
    self:SetMoveType(MOVETYPE_NONE)
    self:SetPos(rack:LocalToWorld(NRACK.MountPos(u)))
    self:SetAngles(rack:GetAngles())
    self:SetParent(rack)
    self:SetSolid(SOLID_OBB)  -- no physics object while mounted, but still hit by use and tool traces
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
    self:SetRack(rack)
    self:SetU(u)
    self:SetSnapRack(NULL)
    self:SetSnapU(0)
    self:SetPowered(true)
    self:EmitSound("physics/metal/metal_box_impact_hard" .. math.random(1, 3) .. ".wav", 65, 120)
    rack:DevicesChanged()
    hook.Run("NRACK.DeviceMounted", self, rack, u)
end

function ENT:Unmount(ply)
    local rack = self:GetRack()
    if not IsValid(rack) then return end
    local out = rack:LocalToWorld(NRACK.MountPos(self:GetU()) + Vector(12, 0, 0))
    self:SetParent(nil)
    self:SetRack(NULL)
    self:SetU(0)
    self:SetPowered(false)
    self:SetPos(out)
    self:SetAngles(rack:GetAngles())
    self:PhysicsInit(SOLID_VPHYSICS)
    NRACK.Unstick(self) -- taken out in front of the rack: maybe where the player stands
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetCollisionGroup(COLLISION_GROUP_NONE)
    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:SetMass(NRACK.DevMass[self:DefT().u] or 20) phys:Wake() end
    self:EmitSound("physics/metal/metal_box_impact_soft" .. math.random(1, 3) .. ".wav", 65, 110)
    rack:DevicesChanged()
    hook.Run("NRACK.DeviceUnmounted", self, rack, ply)
    if IsValid(ply) then
        self.nrackHolder = ply
        ply:PickupObject(self)
    end
end

function ENT:Use(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if not NRACK.CanTouch(ply, self) then
        if DarkRP then DarkRP.notify(ply, 1, 4, "This device belongs to someone else.") end
        return
    end
    if self:IsMounted() then return self:GetRack():Use(ply, ply, USE_ON, 1) end -- same as E on the rack
    self.nrackHolder = ply
    ply:PickupObject(self)
end

-- IsPlayerHolding covers hands, gravity gun and physics gun; snap on the frame it is let go.
function ENT:Think()
    local held = not self:IsMounted() and self:IsPlayerHolding()
    if held or self.nrackWasHeld then
        local rack, u = self:FindSnap()
        if held then
            self:SetSnapRack(rack or NULL)
            self:SetSnapU(u or 0)
        elseif self.nrackWasHeld and rack then
            if IsValid(self.nrackHolder) then self.nrackHolder.nrackMountedAt = CurTime() end
            self:MountTo(rack, u)
        else
            self:SetSnapRack(NULL)
            self:SetSnapU(0)
        end
    end
    self.nrackWasHeld = held
    self:NextThink(CurTime() + (held and 0.05 or 0.2))
    return true
end

function ENT:OnRemove()
    local rack = self:GetRack()
    if IsValid(rack) and rack.DevicesChanged then timer.Simple(0, function() if IsValid(rack) then rack:DevicesChanged() end end) end
end

local function holder(ply, ent) if IsValid(ent) and ent:GetClass() == "nrack_device" then ent.nrackHolder = ply end end
hook.Add("OnPhysgunPickup", "nrack_holder", holder)
hook.Add("GravGunOnPickedUp", "nrack_holder", holder)
hook.Add("OnPlayerPhysicsPickup", "nrack_holder", holder)

-- Mounted devices move with the rack; physgun/gravgun must grab the rack, not the parented device.
local function noGrab(ply, ent) if IsValid(ent) and ent:GetClass() == "nrack_device" and ent:IsMounted() then return false end end
hook.Add("PhysgunPickup", "nrack_mounted", noGrab)
hook.Add("GravGunPickupAllowed", "nrack_mounted", noGrab)
hook.Add("AllowPlayerPickup", "nrack_mounted", noGrab)

-- health and destruction: server/health.lua
function ENT:OnTakeDamage(dmg) NRACK.TakeDamage(self, dmg) end
