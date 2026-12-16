--[[ 5G signal of an antenna: outdoors and higher is clearly better.

  sky      share of 12 upward rays (1 straight up, 6 at 30°, 5 at 55° from vertical) that reach the skybox
  indoors  the straight-up ray hits a ceiling
  height   metres above street level: the lowest ground found under it and 10 m around it (so a roof counts)
  blocked  share of 8 sideways rays that hit a wall within 5 m

  indoors:  5% + 20% x sky                                  (never above 25%)
  outdoors: 35% + 35% x sky + 30% x min(height / 12 m, 1) - 15% x blocked
]]
NRACK = NRACK or {}

local UP = { Vector(0, 0, 1) }
for i = 0, 5 do local a = math.rad(i * 60) UP[#UP + 1] = Vector(math.cos(a) * 0.5, math.sin(a) * 0.5, 0.866) end
for i = 0, 4 do local a = math.rad(i * 72 + 36) UP[#UP + 1] = Vector(math.cos(a) * 0.82, math.sin(a) * 0.82, 0.57) end
local SIDE = {}
for i = 0, 7 do local a = math.rad(i * 45) SIDE[#SIDE + 1] = Vector(math.cos(a), math.sin(a), 0) end
local AROUND = { Vector(0, 0, 0), Vector(400, 0, 0), Vector(-400, 0, 0), Vector(0, 400, 0), Vector(0, -400, 0) }

local HEAD = Vector(0, 0, 62)   -- panel antenna height above the model origin (floor)
local M = 0.0254                 -- metres per unit
local tr = {}
local trace = { output = tr, mask = MASK_SOLID_BRUSHONLY }

local function ray(from, to)
    trace.start, trace.endpos = from, to
    util.TraceLine(trace)
    return tr
end

function NRACK.AntennaSignalCalc(ent)
    local base, head = ent:GetPos(), ent:LocalToWorld(HEAD)
    local open, indoors = 0, false
    for k = 1, #UP do
        local t = ray(head, head + UP[k] * 16000)
        local sky = t.HitSky or not t.Hit
        if sky then open = open + 1 elseif k == 1 then indoors = true end
    end
    local ground = math.huge
    for k = 1, #AROUND do
        local from = base + AROUND[k] + Vector(0, 0, 8)
        local t = ray(from, from - Vector(0, 0, 30000))
        if t.Hit and not t.StartSolid then ground = math.min(ground, t.HitPos.z) end
    end
    local height = ground < math.huge and math.max(0, (base.z - ground) * M) or 0
    local hits = 0
    for k = 1, #SIDE do
        if ray(head, head + SIDE[k] * 200).Hit then hits = hits + 1 end
    end
    local sky, blocked = open / #UP, hits / #SIDE
    local f
    if indoors then
        f = 0.05 + 0.20 * sky
    else
        f = 0.35 + 0.35 * sky + 0.30 * math.min(height / 12, 1) - 0.15 * blocked
    end
    return math.Clamp(f, 0.05, 1), { sky = sky, height = height, indoors = indoors, blocked = blocked }
end

-- Short reason, e.g. "outdoors · 4.5 m up" or "indoors".
function NRACK.SignalWhy(why)
    if why.indoors then return "indoors" end
    return "outdoors · " .. string.format("%.1f", why.height) .. " m up" .. (why.blocked >= 0.5 and " · walls close by" or "")
end

-- Cached for 5 s, or until the antenna moves more than 4 units. The server also networks it on the antenna.
function NRACK.AntennaSignal(ent)
    local pos = ent:GetPos()
    if not ent.nrSig or CurTime() > ent.nrSigAt or pos:DistToSqr(ent.nrSigPos) > 16 then
        local f, why = NRACK.AntennaSignalCalc(ent)
        ent.nrSig, ent.nrSigWhy, ent.nrSigAt, ent.nrSigPos = f, why, CurTime() + 5, pos
        if SERVER and ent.SetSignal then
            ent:SetSignal(f)
            ent:SetSignalWhy(NRACK.SignalWhy(why))
        end
    end
    return ent.nrSig, ent.nrSigWhy
end
