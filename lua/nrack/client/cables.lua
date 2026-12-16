-- Receives the cable list and draws every cable: a plug model seated in each port, a straight lead-out along the
-- face normal, then a hanging cubic curve. Geometry refreshes 10 times a second; frames only draw.
net.Receive("nrack_cables", function()
    local list = {}
    for i = 1, net.ReadUInt(12) do
        local ai, ap, bi, bp = net.ReadUInt(13), net.ReadUInt(7), net.ReadUInt(13), net.ReadUInt(7)
        list[i] = { ai = ai, a = Entity(ai), ap = ap, bi = bi, b = Entity(bi), bp = bp, t = net.ReadString() }
    end
    NRACK.CableList = list
end)

-- Ends whose entity had not reached this client yet (just spawned) are looked up again until they arrive.
timer.Create("nrack_cable_resolve", 0.25, 0, function()
    for _, c in ipairs(NRACK.CableList or {}) do
        if c.ai and not IsValid(c.a) then c.a = Entity(c.ai) end
        if c.bi and not IsValid(c.b) then c.b = Entity(c.bi) end
    end
end)

local cableMat = Material("cable/cable2")
NRACK.CableColor = { cat5e = Color(60, 120, 220), cat6a = Color(225, 228, 232), dac = Color(34, 36, 40), fibre = Color(235, 170, 30) }
local WIDTH = { cat5e = 0.22, cat6a = 0.22, dac = 0.25, fibre = 0.12 }
local SEG, LEAD = 16, 2 -- curve points; inches the cable runs straight out before it sags

local LIGHT, DARK = {}, {}
for k, c in pairs(NRACK.CableColor) do
    LIGHT[k] = Color(math.min(255, c.r + 45), math.min(255, c.g + 45), math.min(255, c.b + 45))
    DARK[k] = Color(c.r * .7, c.g * .7, c.b * .7)
end

-- Plug models (tools/build_models.py): origin at the port mouth, +X out of the port, modelled for a nominal port size.
-- One shared clientside model per part; each plug end is drawn by moving it. Boot parts take the cable colour.
local NOMINAL = { rj45 = { .52, .42 }, sfp = { .70, .32 } }
local SETS = {
    rj45 = { len = 1.0, "plug_rj45", "plug_boot" },
    dac = { len = 0.9, "plug_sfp", "plug_tab" },
    fibre = { len = 1.3, "plug_sfp", "plug_lc", "plug_lcboot" },
}
local TINTED = { plug_boot = true, plug_tab = true, plug_lcboot = true }
for _, e in pairs(NRACK.PlugEnts or {}) do if IsValid(e) then e:Remove() end end -- Lua refresh: drop the old shared models
NRACK.PlugEnts = {}
local csents = NRACK.PlugEnts
local function csent(name)
    local e = csents[name]
    if not IsValid(e) then
        e = ClientsideModel("models/nrack/" .. name .. ".mdl", RENDERGROUP_OPAQUE)
        if not IsValid(e) then return nil end
        e:SetNoDraw(true)
        csents[name] = e
    end
    return e
end

-- Which model set, its scale and the length it sticks out, for one end. sfp ports take a module (DAC or fibre).
local function plugSet(conn, t, w, h)
    local set = conn == "rj45" and SETS.rj45 or (t == "fibre" and SETS.fibre or SETS.dac)
    local nom = NOMINAL[conn] or NOMINAL.rj45
    local s = math.min(w / nom[1], h / nom[2])
    return set, s, set.len * s
end

-- Port mouth, frame and size of one cable end, written into E. Devices use their cached port boxes.
local function endGeo(E, ent, port, t)
    local w, h, conn, flip
    if ent:GetClass() == "nrack_device" then
        if not ent.DefT or not ent:DefT() then return false end
        local boxes = NRACK.World and NRACK.World.Boxes(ent) or NRACK.PortBoxes(ent:GetDef(), ent:NicList())
        for k = 1, #boxes do
            local b = boxes[k]
            if b.p.i == port then
                E.pos = ent:LocalToWorld(NRACK.FaceLocal(ent:GetDef(), b.x + b.w / 2, b.y + b.h / 2))
                w, h, conn = b.w, b.h, b.p.conn
                flip = conn == "rj45" and b.y + b.h / 2 > ent:DefT().u * NRACK.U / 2 -- bottom-row sockets are latch-down
                break
            end
        end
        if not w then return false end
        E.ang, E.n = ent:GetAngles(), ent:GetForward()
        if flip then E.ang:RotateAroundAxis(E.n, 180) end
    else
        local a = ent:GetAttachment(ent:LookupAttachment("port" .. port) or 0) or ent:GetAttachment(ent:LookupAttachment("port1") or 0)
        if not a then return false end
        local p = NRACK.EntPorts(ent)[port] or NRACK.EntPorts(ent)[1]
        conn = p and p.conn or "rj45"
        if conn == "any" then conn = NRACK.Cables[t] and NRACK.Cables[t].conn or "rj45" end
        w, h = conn == "sfp" and .55 or .5, conn == "sfp" and .35 or .4
        E.pos, E.ang, E.n = a.Pos, a.Ang, a.Ang:Forward()
    end
    if E.w ~= w or E.h ~= h or E.t ~= t then E.set, E.s, E.len = plugSet(conn, t, w, h) E.w, E.h, E.t = w, h, t end
    E.out = E.pos + E.n * E.len -- where the cable leaves the boot
    return true
end
NRACK.CableEndGeo = endGeo

-- Leaves each plug straight along its face normal, then sags: cubic Bezier between the two lead-out points.
-- n2 nil = a free end (the cable tool's crosshair).
local function curve(pts, s1, n1, s2, n2)
    local d = s1:Distance(s2)
    local sag, k = math.min(40, d * 0.3), math.max(2, d * 0.25)
    local a = s1 + n1 * LEAD
    local b = n2 and (s2 + n2 * LEAD) or s2
    local c1 = a + n1 * k
    local c2 = n2 and (b + n2 * k) or Vector(b)
    c1.z, c2.z = c1.z - sag, c2.z - sag
    pts[0] = s1
    for s = 1, SEG - 1 do
        local t = (s - 1) / (SEG - 2)
        local u = 1 - t
        pts[s] = u * u * u * a + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * b
    end
    pts[SEG] = s2
end
NRACK.CableCurve = curve

local function beam(pts, w, col, lift)
    render.StartBeam(SEG + 1)
    for s = 0, SEG do render.AddBeam(lift and (pts[s] + lift) or pts[s], w, s / SEG * 4, col) end
    render.EndBeam()
end

local SHINE = Vector(0, 0, 0.04)
local function drawPlug(E, tint)
    local set = E.set
    for k = 1, #set do
        local e = csent(set[k])
        if e then
            e:SetPos(E.pos) e:SetAngles(E.ang) e:SetModelScale(E.s, 0) e:SetupBones()
            if TINTED[set[k]] then render.SetColorModulation(tint.r / 255, tint.g / 255, tint.b / 255) end
            e:DrawModel()
            render.SetColorModulation(1, 1, 1)
        end
    end
end

local function drawCable(pts, t, E1, E2)
    local w = WIDTH[t] or .22
    render.SetMaterial(cableMat)
    beam(pts, w, DARK[t] or color_white)
    beam(pts, w * .35, LIGHT[t] or color_white, SHINE)
    local tint = NRACK.CableColor[t] or color_white
    if E1 then drawPlug(E1, tint) end
    if E2 then drawPlug(E2, tint) end
end
NRACK.DrawCable = drawCable

local nextGeo, toolNext = 0, 0
local tool = { pts = {}, E = {} }
hook.Add("PostDrawTranslucentRenderables", "nrack_cables", function(depth, sky)
    if sky or not NRACK.World then return end
    local list = NRACK.CableList
    local eye, max = EyePos(), NRACK.World.LightDistSqr() * 4
    local now = CurTime()
    local refresh = now > nextGeo
    if refresh then nextGeo = now + 0.1 end
    for k = 1, #list do
        local c = list[k]
        if IsValid(c.a) and IsValid(c.b) then
            if refresh or not c.pts then
                c.e1, c.e2 = c.e1 or {}, c.e2 or {}
                local ok = endGeo(c.e1, c.a, c.ap, c.t) and endGeo(c.e2, c.b, c.bp, c.t)
                if ok and (not c.pts or c.p1:DistToSqr(c.e1.out) > 0.0001 or c.p2:DistToSqr(c.e2.out) > 0.0001) then
                    c.pts = c.pts or {}
                    curve(c.pts, c.e1.out, c.e1.n, c.e2.out, c.e2.n)
                    c.p1, c.p2 = c.e1.out, c.e2.out
                end
            end
            if c.pts and (eye:DistToSqr(c.p1) < max or eye:DistToSqr(c.p2) < max) then drawCable(c.pts, c.t, c.e1, c.e2) end
        end
    end
    -- the cable held by the cable tool, from its plug to the crosshair (20 updates a second)
    local w = LocalPlayer():GetActiveWeapon()
    if IsValid(w) and w:GetClass() == "nrack_cabletool" and IsValid(w:GetFromEnt()) then
        local t = NRACK.CableOrder[w:GetCableType()] or "cat6a"
        if now > toolNext or not tool.ok then
            toolNext = now + 0.05
            tool.ok = endGeo(tool.E, w:GetFromEnt(), w:GetFromPort(), t)
            if tool.ok then curve(tool.pts, tool.E.out, tool.E.n, LocalPlayer():GetEyeTrace().HitPos, nil) end
        end
        if tool.ok then drawCable(tool.pts, t, tool.E, nil) end
    else
        tool.ok = false
    end
end)
