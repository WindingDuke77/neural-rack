include("shared.lua")

-- A small light beside each port: lit by the link state of the cable plugged into it.
ENT.RenderGroup = RENDERGROUP_BOTH
local W = NRACK.World
local glow = Material("sprites/light_glow02_add")

function ENT:Draw(flags)
    self:DrawModel(flags)
end

function ENT:DrawTranslucent()
    if not W or EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    render.SetMaterial(glow)
    for i = 1, #NRACK.EntPorts(self) do
        local lv = W.PortLevel(self, i)
        if lv ~= nil then render.DrawSprite(NRACK.PortWorld(self, i) + self:GetUp() * 1, 1.2, 1.2, W.LevelColor(lv, true)) end
    end
end
