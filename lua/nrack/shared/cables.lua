-- Physical cables between real ports: list kept by the server, sent to every client, drawn as hanging cables.
NRACK = NRACK or {}
NRACK.CableList = NRACK.CableList or {}   -- { a = ent, ap = port, b = ent, bp = port, t = cableKey }
NRACK.CableMax = 400                      -- longest cable in units (about 10 m)
NRACK.CableOrder = { "cat5e", "cat6a", "dac", "fibre" }

local PORT_CLASS = { nrack_device = true, nrack_wallport = true, nrack_antenna = true, nrack_fiberpoint = true }
local function portEnt(e) return IsValid(e) and PORT_CLASS[e:GetClass()] or false end

-- Ports of any cable-able entity.
function NRACK.EntPorts(e)
    if not portEnt(e) then return {} end
    if e:GetClass() == "nrack_device" then return e.DefT and e:DefT() and NRACK.Ports(e:GetDef(), e:NicList(), e:GetWans()) or {} end
    return NRACK.Ports(e.NrackDef or (e:GetClass() == "nrack_wallport" and "wall" or "ant"), {})
end

-- World position of a port's mouth.
function NRACK.PortWorld(e, i)
    if e:GetClass() ~= "nrack_device" then
        local a = e:GetAttachment(e:LookupAttachment("port" .. (i or 1)) or 0)
        if a then return a.Pos end
        -- a model without this port's attachment: ports in a row to the right of port1, 1.4 in apart
        local p1 = e:GetAttachment(e:LookupAttachment("port1") or 0)
        return (p1 and p1.Pos or e:GetPos()) + e:GetRight() * 1.4 * ((i or 1) - 1)
    end
    for _, b in ipairs(NRACK.PortBoxes(e:GetDef(), e:NicList())) do
        if b.p.i == i then return e:LocalToWorld(NRACK.FaceLocal(e:GetDef(), b.x + b.w / 2, b.y + b.h / 2) + Vector(0.15, 0, 0)) end
    end
    return e:GetPos()
end

-- Which port the player is pointing at, from a trace hit position.
function NRACK.PortAt(e, hit)
    if not portEnt(e) then return end
    if e:GetClass() ~= "nrack_device" then
        local best, bestD = nil, (#NRACK.EntPorts(e) > 1 and 0.9 or 5) ^ 2
        for i in ipairs(NRACK.EntPorts(e)) do
            local d = hit:DistToSqr(NRACK.PortWorld(e, i))
            if d < bestD then best, bestD = i, d end
        end
        return best
    end
    local l = e:WorldToLocal(hit)
    if l.x < -0.6 then return end -- not the front face
    local fx, fy, pad = l.y + 9.5, NRACK.DevH(e:GetDef()) - l.z, .08
    for _, b in ipairs(NRACK.PortBoxes(e:GetDef(), e:NicList())) do
        if fx >= b.x - pad and fx <= b.x + b.w + pad and fy >= b.y - pad and fy <= b.y + b.h + pad then return b.p.i end
    end
end

-- The entity and port a player aims at. Mounted devices are parented to their rack and traces usually hit the rack,
-- so a rack hit is resolved to the device whose U the aim crosses, then the aim ray is intersected with its front face.
function NRACK.AimPort(ply, maxDist)
    maxDist = maxDist or 120
    local eye, dir = ply:GetShootPos(), ply:GetAimVector()
    local tr = util.TraceLine({ start = eye, endpos = eye + dir * maxDist, filter = ply })
    local e = tr.Entity
    if IsValid(e) and e:GetClass() == "nrack_rack" then e = e.DeviceAimedAt and e:DeviceAimedAt(ply) end
    if not IsValid(e) then return tr.Entity, nil end
    if e:GetClass() ~= "nrack_device" then return e, NRACK.PortAt(e, tr.HitPos) end
    local o = e:WorldToLocal(eye)
    local d = e:WorldToLocal(eye + dir) - o
    if o.x <= 0 or d.x >= -0.001 then return e, nil end
    local t = -o.x / d.x
    if t > maxDist then return e, nil end
    return e, NRACK.PortAt(e, e:LocalToWorld(o + d * t))
end

function NRACK.CableAt(e, i)
    for k, c in ipairs(NRACK.CableList) do
        if (c.a == e and c.ap == i) or (c.b == e and c.bp == i) then return c, k end
    end
end

-- Why a cable of type t cannot join these two ports, or nil when it can.
function NRACK.CableProblem(a, ap, b, bp, t)
    local A, B = NRACK.EntPorts(a)[ap], NRACK.EntPorts(b)[bp]
    if not A or not B then return "That is not a port." end
    if a == b then
        -- a switch cabled into itself is the classic broadcast loop, so it is allowed (STP or a storm decides the rest)
        local kind = a.DefT and a:DefT() and a:DefT().kind
        if ap == bp then return "Pick two different ports." end
        if kind ~= "switch" and kind ~= "gateway" then return "Both ends are on the same device." end
    end
    if NRACK.CableAt(a, ap) or NRACK.CableAt(b, bp) then return "That port already has a cable." end
    local c = NRACK.Cables[t]
    local function fits(P) return P.conn == "any" or P.conn == c.conn end
    if not fits(A) or not fits(B) then
        if A.conn == "any" then A = B end -- name the side that refuses
        return c.name .. " has " .. (c.conn == "sfp" and "SFP" or "RJ45") .. " plugs; these ports need " .. (A.conn == "sfp" and "SFP" or "RJ45") .. (A.conn ~= B.conn and " and " .. (B.conn == "sfp" and "SFP" or "RJ45") or "") .. "."
    end
    if c.short and not (a.GetRack and b.GetRack and IsValid(a:GetRack()) and a:GetRack() == b:GetRack()) then return "DAC cables only reach inside one rack." end
    local wanA, wanB = A.kind == "wan", B.kind == "wan"
    local ext = function(e) return e:GetClass() ~= "nrack_device" end
    if (ext(a) or ext(b)) and not ((ext(a) and wanB) or (ext(b) and wanA)) then return "Internet lines only plug into a gateway WAN port." end
    if NRACK.PortWorld(a, ap):Distance(NRACK.PortWorld(b, bp)) > NRACK.CableMax then return "Too far: cables reach about 10 m." end
end
