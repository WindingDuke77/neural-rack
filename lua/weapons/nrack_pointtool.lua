-- Fiber point tool (admins): left click places a fiber point flat on the wall you aim at, right click removes the one
-- you aim at. Points are saved for this map at once (server/points.lua). Reload shows how many this map has.
SWEP.PrintName = "Fiber point tool"
SWEP.Author = "Neural Rack"
SWEP.Category = "Neural Rack"
SWEP.Instructions = "Left click: place a fiber point on a wall. Right click: remove one. Reload: count."
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.ViewModel = "models/weapons/c_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"
SWEP.UseHands = true
SWEP.Slot = 5
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }

local function allowed(ply) return IsValid(ply) and (NRACK.IsAdmin and NRACK.IsAdmin(ply) or ply:IsSuperAdmin()) end
local function say(ply, msg) if SERVER then NRACK.Toast(ply, "info", "Fiber points", msg) end end

-- Where a point goes: on the wall hit, its back against the surface, front (+X) facing out, upright.
local function placement(tr)
    local ang = tr.HitNormal:Angle()
    if math.abs(tr.HitNormal.z) > 0.7 then ang = Angle(0, (tr.StartPos - tr.HitPos):Angle().y, 0) end -- floor or ceiling: stand it up facing you
    return tr.HitPos + tr.HitNormal * 0.1, ang
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + 0.4)
    if CLIENT then return end
    local ply = self:GetOwner()
    if not allowed(ply) then return say(ply, "Only admins can place fiber points.") end
    local tr = ply:GetEyeTrace()
    if not tr.Hit or tr.HitPos:Distance(ply:GetShootPos()) > 300 then return say(ply, "Aim at a wall within reach.") end
    local pos, ang = placement(tr)
    NRACK.SpawnPoint(pos, ang)
    say(ply, "Fiber point placed. This map has " .. NRACK.SavePoints() .. ".")
    self:EmitSound("buttons/button14.wav")
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + 0.4)
    if CLIENT then return end
    local ply = self:GetOwner()
    if not allowed(ply) then return end
    local e = ply:GetEyeTrace().Entity
    if not (IsValid(e) and e:GetClass() == "nrack_fiberpoint") then return say(ply, "Aim at a fiber point to remove it.") end
    for i = #NRACK.CableList, 1, -1 do local c = NRACK.CableList[i] if c.a == e or c.b == e then NRACK.Unplug(c) end end
    local left = NRACK.SavePoints(e)
    e:Remove()
    say(ply, "Removed. This map has " .. left .. ".")
    self:EmitSound("buttons/button15.wav")
end

function SWEP:Reload()
    if CLIENT or (self.nextReload or 0) > CurTime() then return end
    self.nextReload = CurTime() + 1
    say(self:GetOwner(), "This map has " .. #NRACK.MapPoints() .. " fiber points.")
end

if SERVER then return end

-- Preview: a ghost box where the point would go.
function SWEP:DrawHUD()
    local tr = LocalPlayer():GetEyeTrace()
    if not tr.Hit or tr.HitPos:Distance(LocalPlayer():GetShootPos()) > 300 then return end
    local pos, ang = placement(tr)
    cam.Start3D()
    render.DrawWireframeBox(pos, ang, Vector(0, -3.5, -4.5), Vector(2.5, 3.5, 4.5), Color(80, 200, 120), true)
    cam.End3D()
    draw.SimpleTextOutlined("Left click: place fiber point   Right click: remove   Reload: count", "DermaDefaultBold", ScrW() / 2, ScrH() * 0.62, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, color_black)
end
