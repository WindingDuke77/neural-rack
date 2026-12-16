include("shared.lua")

local W = NRACK.World
local C = W.C
local SCALE = W.SCALE
local MINS = Vector(-NRACK.DevDepth, -9.5, 0)
local MAXS1 = Vector(0.5, 9.5, 0) -- z filled per draw

-- Name plate on the front of the roof band: name, then contracts and income when known.
function ENT:Draw(flags)
    self:DrawModel(flags)
    if EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    local top = NRACK.RackBase + self:GetSize() * NRACK.U + 3
    local info = W.Info(self)
    cam.Start3D2D(self:LocalToWorld(Vector(1.6, -9, top - 0.35)), self:LocalToWorldAngles(Angle(0, 90, 90)), 1 / SCALE)
        draw.RoundedBox(8, 0, 0, 18 * SCALE, 2.3 * SCALE, C.plate)
        draw.SimpleText(self:GetRackName(), "NRACK.W40", .4 * SCALE, .85 * SCALE, C.plateText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(info and info.plateLine or (self:GetSize() .. "U rack"), "NRACK.W22", .4 * SCALE, 1.75 * SCALE, info and info.breaker and C.full or C.plateDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    cam.End3D2D()
end

-- Where held devices will land (green), and the taken space the holder is aiming at (red).
function ENT:DrawTranslucent()
    local list = W.snapping
    for k = 1, #list do
        local e = list[k]
        if IsValid(e) and e:GetSnapRack() == self then
            local h = e:DefT().u * NRACK.U
            MAXS1.z = h
            render.DrawWireframeBox(self:LocalToWorld(NRACK.MountPos(e:GetSnapU())), self:GetAngles(), MINS, MAXS1, C.good, true)
            if e.nrBlockU then
                render.DrawWireframeBox(self:LocalToWorld(NRACK.MountPos(e.nrBlockU)), self:GetAngles(), MINS, MAXS1, C.bad, true)
            end
        end
    end
end
