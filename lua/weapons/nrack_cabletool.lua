-- Cable tool: click a port, click another port. Right click cancels, or unplugs the port you aim at. R changes cable type.
SWEP.PrintName = "Cable tool"
SWEP.Author = "Neural Rack"
SWEP.Category = "Neural Rack"
SWEP.Instructions = "Left click: plug. Right click: cancel or unplug. R: change cable."
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.ViewModel = "models/weapons/c_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"
SWEP.UseHands = true
SWEP.Slot = 5
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }

function SWEP:SetupDataTables()
    self:NetworkVar("Entity", 0, "FromEnt")
    self:NetworkVar("Int", 0, "FromPort")
    self:NetworkVar("Int", 1, "CableType")
end

function SWEP:Initialize()
    self:SetHoldType("pistol")
    if SERVER then self:SetCableType(2) end
end

local function say(ply, msg, bad)
    if CLIENT then return end
    if DarkRP then DarkRP.notify(ply, bad and 1 or 0, 4, msg) else ply:ChatPrint(msg) end
end

function SWEP:Aim()
    local ply = self:GetOwner()
    return NRACK.AimPort(ply, 120)
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + 0.3)
    if CLIENT then return end
    local ply = self:GetOwner()
    local e, p = self:Aim()
    if not p then return say(ply, "Aim at a port.", true) end
    if not NRACK.CanTouch(ply, e) then return say(ply, "That belongs to someone else.", true) end
    local from = self:GetFromEnt()
    if not IsValid(from) then
        if NRACK.CableAt(e, p) then return say(ply, "That port already has a cable. Right click it to unplug.", true) end
        self:SetFromEnt(e) self:SetFromPort(p)
        e:EmitSound("buttons/lightswitch2.wav", 55, 130)
        return
    end
    local t = NRACK.CableOrder[self:GetCableType()]
    local why = NRACK.CableProblem(from, self:GetFromPort(), e, p, t)
    if why then return say(ply, why, true) end
    local price = NRACK.Price and NRACK.Price(t) or NRACK.Cables[t].price
    if ply.canAfford and not ply:canAfford(price) then return say(ply, "You cannot afford this cable.", true) end
    if ply.addMoney then ply:addMoney(-price) end
    NRACK.Connect(from, self:GetFromPort(), e, p, t)
    self:SetFromEnt(NULL) self:SetFromPort(0)
    e:EmitSound("buttons/lightswitch2.wav", 60, 100)
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + 0.3)
    if CLIENT then return end
    if IsValid(self:GetFromEnt()) then self:SetFromEnt(NULL) self:SetFromPort(0) return end
    local ply = self:GetOwner()
    local e, p = self:Aim()
    local c = p and NRACK.CableAt(e, p)
    if not c then return end
    if not NRACK.CanTouch(ply, e) then return say(ply, "That belongs to someone else.", true) end
    if e.GetPublic and e:GetPublic() then -- a shared fiber point: the cable is whoever's device is at the other end
        local other = c.a == e and c.b or c.a
        if not NRACK.CanTouch(ply, other) then return say(ply, "That line belongs to someone else.", true) end
    end
    NRACK.Unplug(c)
    e:EmitSound("buttons/lightswitch2.wav", 60, 80)
end

function SWEP:Reload()
    if CLIENT or (self.nextReload or 0) > CurTime() then return end
    self.nextReload = CurTime() + 0.3
    self:SetCableType(self:GetCableType() % #NRACK.CableOrder + 1)
end

if SERVER then return end

local GOOD, BAD, FROM = Color(63, 191, 116), Color(235, 72, 72), Color(0, 111, 255)
local GOOD_F, BAD_F, FROM_F = Color(63, 191, 116, 60), Color(235, 72, 72, 60), Color(0, 111, 255, 70)
local C_BG, C_KEY, C_KEYTXT, C_TXT, C_DIM = Color(13, 15, 19, 230), Color(236, 239, 244), Color(20, 22, 26), Color(232, 236, 242), Color(160, 167, 178)
local SCALE = 40 -- 3D2D pixels per inch, as on the device fronts
local FACE_ANG = Angle(0, 90, 90)

surface.CreateFont("NRACK.Tool.Title", { font = "Roboto", size = 18, weight = 600, extended = true })
surface.CreateFont("NRACK.Tool.Body", { font = "Roboto", size = 16, weight = 400, extended = true })
surface.CreateFont("NRACK.Tool.Key", { font = "Roboto", size = 14, weight = 700, extended = true })

local function portLabel(e, i)
    if e:GetClass() ~= "nrack_device" then return "line" end
    local ports, wans = NRACK.EntPorts(e), 0
    for _, p in ipairs(ports) do if p.kind == "wan" then wans = wans + 1 end end
    local p = ports[i]
    return p and p.kind == "wan" and ("WAN " .. i) or ("port " .. (i - wans))
end

-- Box of port i in face inches (devices) or nil (wall port / antenna, highlighted around their socket).
local function faceBox(e, i)
    if e:GetClass() ~= "nrack_device" or not e.DefT or not e:DefT() then return end
    local boxes = NRACK.World and NRACK.World.Boxes(e) or NRACK.PortBoxes(e:GetDef(), e:NicList())
    for k = 1, #boxes do if boxes[k].p.i == i then return boxes[k] end end
end

-- What the crosshair is on, refreshed 10 times a second (CableProblem walks the cable list, too much per frame).
function SWEP:Think()
    if (self.nrNext or 0) > CurTime() then return end
    self.nrNext = CurTime() + 0.1
    local e, p = self:Aim()
    local h = self.nrHover or {}
    self.nrHover = h
    h.e, h.p, h.box, h.why, h.text = nil, nil, nil, nil, nil
    if p then
        local pt = NRACK.EntPorts(e)[p]
        h.e, h.p, h.box = e, p, faceBox(e, p)
        local from, t = self:GetFromEnt(), NRACK.CableOrder[self:GetCableType()]
        if not NRACK.CanTouch(LocalPlayer(), e) then h.why = "That belongs to someone else."
        elseif IsValid(from) then h.why = NRACK.CableProblem(from, self:GetFromPort(), e, p, t)
        elseif NRACK.CableAt(e, p) then h.why = "In use: right click to unplug it." end
        h.text = (e.DisplayName and e:DisplayName() or e.PrintName) .. " " .. portLabel(e, p) .. " · " .. NRACK.Fmt.mbps(pt.speed) .. " " .. (pt.conn == "sfp" and "SFP" or "RJ45")
    end
    local from = self:GetFromEnt()
    self.nrFromBox = IsValid(from) and faceBox(from, self:GetFromPort()) or nil
end

-- Outline + soft fill over one port, on the device face or around a wall port / antenna socket.
local function highlight(e, i, box, line, fill)
    if not IsValid(e) then return end
    local pos, ang, x, y, w, h
    if box then
        pos, ang = e:LocalToWorld(Vector(0.05, -9.5, e:DefT().u * NRACK.U)), e:LocalToWorldAngles(FACE_ANG)
        x, y, w, h = box.x - .06, box.y - .06, box.w + .12, box.h + .12
    else
        local a = e:GetAttachment(e:LookupAttachment("port1") or 0)
        if not a then return end
        local _, wang = LocalToWorld(vector_origin, FACE_ANG, vector_origin, a.Ang)
        pos, ang, x, y, w, h = a.Pos + a.Ang:Forward() * 0.05, wang, -.45, -.4, .9, .8
    end
    cam.Start3D2D(pos, ang, 1 / SCALE)
        surface.SetDrawColor(fill)
        surface.DrawRect(x * SCALE, y * SCALE, w * SCALE, h * SCALE)
        surface.SetDrawColor(line)
        surface.DrawOutlinedRect(x * SCALE, y * SCALE, w * SCALE, h * SCALE, 3)
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables", "nrack_cabletool_hl", function(depth, sky)
    if sky then return end
    local w = LocalPlayer():GetActiveWeapon()
    if not IsValid(w) or w:GetClass() ~= "nrack_cabletool" then return end
    local from = w:GetFromEnt()
    if IsValid(from) then highlight(from, w:GetFromPort(), w.nrFromBox, FROM, FROM_F) end
    local h = w.nrHover
    if h and IsValid(h.e) and not (h.e == from and h.p == w:GetFromPort()) then
        highlight(h.e, h.p, h.box, h.why and BAD or GOOD, h.why and BAD_F or GOOD_F)
    end
end)

local function keycap(k, x, y)
    surface.SetFont("NRACK.Tool.Key")
    local kw = math.max(24, surface.GetTextSize(k) + 12)
    draw.RoundedBox(4, x, y, kw, 22, C_KEY)
    draw.SimpleText(k, "NRACK.Tool.Key", x + kw / 2, y + 11, C_KEYTXT, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    return kw
end

function SWEP:DrawHUD()
    local t = NRACK.Cables[NRACK.CableOrder[self:GetCableType()] or "cat6a"]
    local from, h = self:GetFromEnt(), self.nrHover or {}
    local title = "Cable tool · " .. t.name .. " · up to " .. NRACK.Fmt.mbps(t.max) .. " · " .. (t.conn == "sfp" and "SFP" or "RJ45") .. " plugs"
    local l1 = IsValid(from) and ("From " .. (from.DisplayName and from:DisplayName() or from.PrintName) .. " " .. portLabel(from, self:GetFromPort())) or "Click a port to start"
    local l2, col2 = "Aim at a port", C_DIM
    if h.text then
        l2 = h.text .. (h.why and ("  ·  " .. h.why) or (IsValid(from) and "  ·  click to plug" or "  ·  free"))
        col2 = h.why and BAD or GOOD
    end
    local keys = { { "LMB", "Plug" }, { "RMB", "Cancel / unplug" }, { "R", "Change cable" } }
    surface.SetFont("NRACK.Tool.Title")
    local w = surface.GetTextSize(title)
    surface.SetFont("NRACK.Tool.Body")
    w = math.max(w, surface.GetTextSize(l1), surface.GetTextSize(l2), 420)
    local x, y = ScrW() / 2 - w / 2 - 14, ScrH() - 168
    draw.RoundedBox(8, x, y, w + 28, 112, C_BG)
    draw.SimpleText(title, "NRACK.Tool.Title", x + 14, y + 10, C_TXT)
    draw.SimpleText(l1, "NRACK.Tool.Body", x + 14, y + 34, IsValid(from) and FROM or C_DIM)
    draw.SimpleText(l2, "NRACK.Tool.Body", x + 14, y + 54, col2)
    local kx = x + 14
    for _, k in ipairs(keys) do
        kx = kx + keycap(k[1], kx, y + 80) + 6
        surface.SetFont("NRACK.Tool.Body")
        draw.SimpleText(k[2], "NRACK.Tool.Body", kx, y + 91, C_TXT, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        kx = kx + surface.GetTextSize(k[2]) + 18
    end
end
