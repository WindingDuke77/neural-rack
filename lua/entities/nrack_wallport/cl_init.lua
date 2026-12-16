include("shared.lua")

-- Link light next to the line socket: green when a cable runs to a gateway.
ENT.RenderGroup = RENDERGROUP_BOTH
local W = NRACK.World
local glow = Material("sprites/light_glow02_add")

function ENT:Draw(flags)
    self:DrawModel(flags)
end

function ENT:DrawTranslucent()
    if EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    local lv = W.PortLevel(self, 1)
    if lv == nil then return end
    local a = self:GetAttachment(self:LookupAttachment("port1") or 0)
    if not a then return end
    render.SetMaterial(glow)
    render.DrawSprite(a.Pos + self:GetUp() * 1.2, 1.4, 1.4, W.LevelColor(lv, true))
end
