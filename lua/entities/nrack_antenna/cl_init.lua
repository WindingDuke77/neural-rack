include("shared.lua")

-- Five signal bars beside the base socket, plus the link light above it.
local W = NRACK.World
local C = W.C
local SCALE = W.SCALE
local glow = Material("sprites/light_glow02_add")
local BARS_AT = Vector(8.07, 0.75, 3.88) -- top-left of the dark bar window on the base housing (tools/build_models.py antenna()), beside port1 (8, 0, 3)
local FACE = Angle(0, 90, 90)

function ENT:Draw(flags)
    self:DrawModel(flags)
    if EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    local lit = math.ceil(self:GetSignal() * 5)
    local col = lit <= 1 and C.full or lit <= 2 and C.warn or C.ok
    cam.Start3D2D(self:LocalToWorld(BARS_AT), self:LocalToWorldAngles(FACE), 1 / SCALE)
        draw.NoTexture()
        for i = 1, 5 do
            local h = .24 * i * SCALE
            surface.SetDrawColor(i <= lit and col or C.off)
            surface.DrawRect((i - 1) * .4 * SCALE, 1.2 * SCALE - h, .3 * SCALE, h)
        end
    cam.End3D2D()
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
