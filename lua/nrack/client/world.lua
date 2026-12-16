-- What the player reads on the hardware: shared colours, fonts, LED rules, cached per-rack info,
-- snap targets for held devices and the crosshair hover card. Entity cl_init files draw with these.
NRACK = NRACK or {}
local W = {}
NRACK.World = W

W.SCALE = 40 -- 3D2D pixels per inch on device fronts and plates

W.C = {
    ok = Color(63, 191, 116), warn = Color(232, 172, 47), full = Color(240, 96, 92), idle = Color(55, 120, 80),
    dim = Color(74, 79, 87), off = Color(30, 33, 38), port = Color(11, 13, 16), screen = Color(8, 17, 32),
    lcd = Color(12, 26, 19), lcdText = Color(120, 230, 160), scrText = Color(127, 184, 255), scrDim = Color(70, 104, 150),
    plate = Color(18, 21, 26, 245), plateText = Color(235, 239, 245), plateDim = Color(150, 160, 175),
    card = Color(13, 15, 19, 235), cardText = Color(241, 242, 246), cardDim = Color(176, 184, 197),
    good = Color(63, 191, 116), bad = Color(240, 96, 92), white = Color(255, 255, 255), accent = Color(59, 135, 240),
    ledWhite = Color(225, 235, 245), track = Color(30, 40, 58), spark = Color(59, 135, 240),
}
local C = W.C
local LEVEL = { [0] = C.idle, [1] = C.ok, [2] = C.warn, [3] = C.full, [4] = C.warn, [5] = C.full } -- 4 STP blocking, 5 broadcast storm

local function font(name, size, weight)
    surface.CreateFont(name, { font = "Roboto", size = size, weight = weight or 500, antialias = true, extended = true })
end
-- 3D2D fonts are sized in 1/SCALE inch, so they never change with screen size.
font("NRACK.W14", 14) font("NRACK.W18", 18, 700) font("NRACK.W22", 22) font("NRACK.W40", 40, 700)
-- the 6U status display is read from 3-4 m away
font("NRACK.W26", 26, 500) font("NRACK.W32", 32, 600) font("NRACK.W48", 48, 700) font("NRACK.W64", 64, 700)
local function hudFonts()
    local s = math.max(0.8, ScrH() / 1080)
    font("NRACK.HUD.Title", math.Round(18 * s), 700)
    font("NRACK.HUD.Body", math.Round(15 * s), 500)
    W.hudScale = s
end
hudFonts()
hook.Add("OnScreenSizeChanged", "NRACK.World", hudFonts)

-- Light distance squared, read from config at most once a second.
local distSqr, distAt = 600 * 600, 0
function W.LightDistSqr()
    if CurTime() > distAt then
        local d = NRACK.GetConfig and NRACK.GetConfig("LightDistance") or 600
        distSqr, distAt = d * d, CurTime() + 1
    end
    return distSqr
end

-- Link light colour for a cable level (0 idle, 1 ok, 2 at 80 %+, 3 full, 4 STP blocking: steady amber,
-- 5 broadcast storm: fast red flashing); unpowered ends are dim.
function W.LevelColor(level, powered)
    if not powered then return C.dim end
    if level == 5 and (CurTime() * 8) % 1 < 0.5 then return C.dim end
    return LEVEL[level or 1] or C.ok
end

-- Activity flicker: busier devices blink faster; idle links stay solid.
function W.Blink(seed, load)
    if not load or load <= 0.02 then return true end
    return (CurTime() * (2 + load * 12) + seed * 0.37) % 1 < 0.75
end

-- Port boxes of a device, cached until its network cards change.
function W.Boxes(dev)
    local key = dev:GetDef() .. "|" .. dev:GetNics()
    if dev.nrBoxKey ~= key then
        dev.nrBoxKey, dev.nrBoxes, dev.nrBuiltIn = key, NRACK.PortBoxes(dev:GetDef(), dev:NicList()), dev:BuiltInPorts()
    end
    return dev.nrBoxes, dev.nrBuiltIn
end

-- Link level of one port: from the runtime's NRACK.Leds, else 1 when a cable is plugged, else nil.
function W.PortLevel(dev, port)
    local l = NRACK.Leds and NRACK.Leds[dev:EntIndex()]
    if l then return l[port] end
    return NRACK.CableAt(dev, port) and 1 or nil
end

function W.DevLoad(dev)
    return NRACK.DevLoad and NRACK.DevLoad[dev:EntIndex()] or 0
end

local function money(n) return NRACK.Fmt and NRACK.Fmt.money(n) or ("$" .. math.Round(n)) end
local function mbps(n) return NRACK.Fmt and NRACK.Fmt.mbps(n) or (math.Round(n) .. " Mbps") end
local function watts(n) return NRACK.Fmt and NRACK.Fmt.w(n) or (math.Round(n) .. " W") end

--[[ Rack info for screens and cards, rebuilt only when new state arrives.
Sources: NRACK.ClientState[rackIndex] (full payload, players with the app open) or
NRACK.RackInfo[rackIndex] (small payload from nrack_leds for everyone nearby:
{ income, paying, contracts, upUsed, upCap, upsMin, total, breaker, wans = {{ label, state }} }). ]]
local infoCache = {}
function W.Info(rack)
    if not IsValid(rack) then return end
    local idx = rack:EntIndex()
    local p = NRACK.ClientState and NRACK.ClientState[idx]
    local f = NRACK.RackInfo and NRACK.RackInfo[idx]
    local src = p or f
    if not src then return end
    local i = infoCache[idx]
    if i and i.src == src then return i end
    i = { src = src, perServer = {}, disks = {}, power = {} }
    if p then
        local S, R = p.S or {}, p.R or {}
        local states = R.states or {}
        i.income, i.paying, i.contracts = 0, 0, #(S.contracts or {})
        for _, c in ipairs(S.contracts or {}) do
            if (c.state or states[c.id]) == "ok" then i.paying = i.paying + 1 i.income = i.income + (c.pay or 0) end
            if c.server then i.perServer[c.server] = (i.perServer[c.server] or 0) + 1 end
        end
        for _, d in ipairs(S.devs or {}) do i.disks[d.id] = d.parts and d.parts.disk and #d.parts.disk or 0 end
        for id, x in pairs(R.pw or {}) do i.power[tostring(id)] = x.now end
        local net = R.links and R.links.net
        i.upUsed, i.upCap = net and net.used or 0, net and net.cap or 0
        i.total, i.breaker, i.storm = R.total or 0, S.breaker or (p.nr and p.nr.breaker), R.storm
        i.upsMin = (R.ups and R.ups > 0 and (R.total or 0) > 0) and R.ups / R.total * 60 or nil
        i.wans = {}
        local active = {}
        for _, a in ipairs(R.active or {}) do active[a.n or 0] = true end
        for _, w in ipairs(R.wans or {}) do
            local wireless = w.plan and w.plan.wireless
            local state = not (w.c or w.gwPort) and "NO CABLE" or not w.ok and "DOWN" or active[w.n] and "UP" or "STBY"
            i.wans[#i.wans + 1] = { label = wireless and "5G" or ("WAN" .. (w.n or "")), state = state }
        end
    else
        i.income, i.paying, i.contracts = f.income or 0, f.paying or 0, f.contracts or 0
        i.upUsed, i.upCap, i.upsMin, i.total, i.breaker, i.wans, i.storm = f.upUsed or 0, f.upCap or 0, f.upsMin, f.total or 0, f.breaker, f.wans or {}, f.storm
        if f.perServer then i.perServer = f.perServer end
        if f.disks then i.disks = f.disks end
    end
    -- text built once per update, not per frame
    i.displayLine = i.breaker and "BREAKER TRIPPED · no power" or i.storm and "BROADCAST STORM · network down" or
        (money(i.income) .. "/min · " .. i.paying .. " of " .. i.contracts .. " paying · up " .. (i.upCap > 0 and (math.Round(i.upUsed / i.upCap * 100) .. "%") or "offline"))
    i.plateLine = i.contracts > 0 and (i.paying .. " of " .. i.contracts .. " contracts paying · " .. money(i.income * 60) .. "/h") or "No contracts yet"
    i.upsLine1 = i.upsMin and (math.Round(i.upsMin) .. " min") or "-- min"
    i.upsLine2 = watts(i.total)
    for _, w in ipairs(i.wans) do
        w.text = w.label .. " " .. w.state
        w.color = w.state == "UP" and C.ok or w.state == "STBY" and C.scrDim or C.full
    end
    i.upText = i.upCap > 0 and (mbps(i.upUsed) .. " of " .. mbps(i.upCap) .. " upload") or "No internet"
    -- 6U status display
    i.feedW = p and p.R and p.R.feedW or f and f.feedW
    i.hist = p and p.nr and p.nr.hist and p.nr.hist.up or f and f.histUp
    i.histMax = 1
    for k = 1, i.hist and #i.hist or 0 do i.histMax = math.max(i.histMax, i.hist[k] or 0) end
    i.incomeText = money(i.income * 60) .. "/h"
    i.paidText = i.paying .. " of " .. i.contracts
    i.upFrac = i.upCap > 0 and math.min(1, i.upUsed / i.upCap) or 0
    i.upValue = i.upCap > 0 and (mbps(i.upUsed) .. " / " .. mbps(i.upCap)) or "offline"
    i.pwFrac = i.feedW and i.feedW > 0 and math.min(1, i.total / i.feedW) or 0
    i.pwValue = i.feedW and (watts(i.total) .. " / " .. watts(i.feedW)) or watts(i.total)
    local down
    for _, w in ipairs(i.wans) do if w.state == "DOWN" then down = w.label break end end
    i.warn = i.breaker and "Breaker tripped: no power" or i.storm and "Broadcast storm: a cable loop took the network down" or down and (down .. " is down") or
        i.paying < i.contracts and ((i.contracts - i.paying) .. " contract" .. (i.contracts - i.paying > 1 and "s are" or " is") .. " not being paid") or
        i.upFrac >= .98 and "Upload is full" or i.pwFrac >= .9 and "Power close to the feed limit" or nil
    i.status = i.warn and ((i.breaker or i.storm) and "PROBLEM" or "CHECK") or "ALL GOOD"
    i.statusColor = (i.breaker or i.storm) and C.full or i.warn and C.warn or C.ok
    infoCache[idx] = i
    return i
end
hook.Add("EntityRemoved", "NRACK.World", function(e) infoCache[e:EntIndex()] = nil end)

--[[ Held devices: the server networks SnapRack/SnapU (where it will land, the nearest free space to the holder's aim).
Here we also work out, for the local player, the U they aim at; when that space is taken we keep why, so the rack
can draw it red and the card can say so. Updated 10 times a second, read every frame. ]]
W.snapping = {}
local function aimU(rack, h)
    local ply = LocalPlayer()
    local eye = ply:GetShootPos()
    local o = rack:WorldToLocal(eye)
    local d = rack:WorldToLocal(eye + ply:GetAimVector()) - o
    if o.x <= 0 or d.x >= -0.01 then return end
    local hit = o + d * (-o.x / d.x)
    local top = NRACK.RackBase + rack:GetSize() * NRACK.U
    if math.abs(hit.y) >= 11 or hit.z < NRACK.RackBase - 2 or hit.z > top + 2 then return end
    local u = math.floor((hit.z - NRACK.RackBase) / NRACK.U) + 1
    return math.Clamp(u - math.floor((h - 1) / 2), 1, rack:GetSize() - h + 1)
end

timer.Create("NRACK.World.Snap", 0.1, 0, function()
    local list = {}
    if not IsValid(LocalPlayer()) then W.snapping = list return end
    local me = LocalPlayer():GetPos()
    for _, e in ipairs(ents.FindByClass("nrack_device")) do
        local r = e.GetSnapRack and e:GetSnapRack() -- the entity table can arrive a frame after the entity
        if IsValid(r) and e:GetSnapU() > 0 and e:DefT() and e:GetPos():DistToSqr(me) < 600 * 600 then
            e.nrBlockU, e.nrBlockBy, e.nrMine = nil, nil, false
            local want = aimU(r, e:DefT().u)
            if want then
                e.nrMine = true -- our aim is on the rack it is snapping to, so we are almost surely the holder
                if want ~= e:GetSnapU() and not r:FreeAt(e:GetDef(), want, e) then
                    e.nrBlockU = want
                    local top = want + e:DefT().u - 1
                    for bu, o in pairs(r.Devices and r:Devices() or {}) do
                        if o ~= e and o.DefT and o:DefT() and want <= bu + o:DefT().u - 1 and top >= bu then e.nrBlockBy = o:DisplayName() break end
                    end
                end
            end
            list[#list + 1] = e
        end
    end
    W.snapping = list
end)

-- Status words for a device, the same wording as the app.
function W.Status(dev, info)
    if not dev:IsMounted() then return "Not in a rack", C.cardDim end
    if dev:GetPowered() then return "Running", C.good end
    if info and info.breaker then return "No power: breaker tripped", C.bad end
    return "No power", C.bad
end

--[[ Crosshair card. Lines are rebuilt 10 times a second into reused tables. ]]
local card = { n = 0, text = {}, color = {}, target = nil }
local function line(text, color)
    card.n = card.n + 1
    card.text[card.n], card.color[card.n] = text, color or C.cardDim
end

local function buildCard()
    card.n = 0
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    -- the cable tool draws its own port panel; this card would cover the port being plugged
    local wep = ply:GetActiveWeapon()
    if IsValid(wep) and wep:GetClass() == "nrack_cabletool" then return end
    -- a device we are carrying to a rack comes first
    for _, e in ipairs(W.snapping) do
        if IsValid(e) and e.nrMine then
            local d = e:DefT()
            line(e:DisplayName(), C.cardText)
            line(d.name .. " · " .. d.u .. "U")
            if e.nrBlockU then line("U" .. e.nrBlockU .. " is taken" .. (e.nrBlockBy and (" by " .. e.nrBlockBy) or ""), C.bad) end
            line("Let go to fit at U" .. e:GetSnapU() .. (d.u > 1 and ("-" .. (e:GetSnapU() + d.u - 1)) or ""), C.good)
            return
        end
    end
    local tr = ply:GetEyeTrace()
    if not tr then return end -- nil while the map is still loading
    local e = tr.Entity
    if not IsValid(e) or tr.HitPos:DistToSqr(EyePos()) > 150 * 150 then return end
    local cls = e:GetClass()
    if cls == "nrack_device" then
        local d = e.DefT and e:DefT(); if not d then return end
        local info = e:IsMounted() and W.Info(e:GetRack())
        local id = tostring(e:EntIndex())
        line(e:DisplayName(), C.cardText)
        line(d.name .. " · " .. d.u .. "U · " .. (e:IsMounted() and ("U" .. e:GetU() .. (d.u > 1 and ("-" .. (e:GetU() + d.u - 1)) or "")) or "loose"))
        local st, col = W.Status(e, info)
        line(st, col)
        local hf = NRACK.HealthFrac and NRACK.HealthFrac(e) or 1
        if hf < 0.99 then line("Health " .. math.Round(hf * 100) .. "%" .. (hf < 0.35 and " · sparking" or ""), hf < 0.35 and C.bad or C.warn) end
        if info and info.power[id] then line("Drawing " .. watts(info.power[id])) end
        if d.kind == "server" then
            local n = info and info.perServer[id] or 0
            line(n == 0 and "No contracts on this server" or (n .. " contract" .. (n > 1 and "s" or "") .. " on this server"))
        end
        local port = NRACK.PortAt(e, tr.HitPos)
        if port then
            local p = NRACK.EntPorts(e)[port]
            local lv = W.PortLevel(e, port)
            line("Port " .. port .. " · " .. mbps(p.speed) .. " " .. (p.conn == "sfp" and "SFP" or "RJ45") .. " · " ..
                (lv == nil and "free" or lv == 5 and "broadcast storm" or lv == 4 and "STP blocking (loop)" or lv == 3 and "full" or lv == 2 and "over 80% used" or "linked"),
                (lv == 3 or lv == 5) and C.bad or (lv == 2 or lv == 4) and C.warn or nil)
        end
    elseif cls == "nrack_rack" then
        local used = 0
        if not e.Devices then return end -- just spawned: its script table is not attached on this client yet
        for _, d in pairs(e:Devices()) do local dt = d.DefT and d:DefT() if dt then used = used + dt.u end end
        local info = W.Info(e)
        line(e:GetRackName(), C.cardText)
        line(e:GetSize() .. "U rack · " .. used .. " of " .. e:GetSize() .. " U used")
        if info then
            line(info.breaker and "Breaker tripped: no power" or info.plateLine, info.breaker and C.bad or nil)
            line(info.upText)
            local hf = NRACK.HealthFrac and NRACK.HealthFrac(e) or 1
            if hf < 0.99 then line("Frame health " .. math.Round(hf * 100) .. "%", hf < 0.35 and C.bad or C.warn) end
            if info.warn and not info.breaker then line(info.warn, info.storm and C.bad or C.warn) end
        end
    elseif cls == "nrack_fiberpoint" then
        line(e.PrintName, C.cardText)
        local free, n = 0, #NRACK.EntPorts(e)
        for i = 1, n do if W.PortLevel(e, i) == nil then free = free + 1 end end
        line(free .. " of " .. n .. " ports free · anyone can plug in", free > 0 and C.good or C.warn)
        line("Run fibre or DAC to a gateway WAN port. You pay your own plan.")
    elseif cls == "nrack_wallport" or cls == "nrack_antenna" then
        local lv = W.PortLevel(e, 1)
        line(e.PrintName, C.cardText)
        if cls == "nrack_antenna" then
            local s = e:GetSignal()
            line("Signal " .. math.Round(s * 100) .. "% · " .. (e:GetSignalWhy() ~= "" and e:GetSignalWhy() or "measuring"), s < .3 and C.bad or s < .6 and C.warn or C.good)
            if s < .9 then line(e:GetSignalWhy():find("indoors", 1, true) and "Indoors caps it at 25%: put it outside" or "Move it higher or further from walls for more") end
        end
        line(lv == nil and "Not plugged in: run a cable to a gateway WAN port" or "Plugged into a gateway", lv == nil and C.warn or C.good)
    end
end
-- protected: an error would make GMod remove the timer and the card would stop for the rest of the session
timer.Create("NRACK.World.Card", 0.1, 0, function() ProtectedCall(buildCard) end)

hook.Add("HUDPaint", "nrack_aim", function()
    if card.n == 0 then return end
    local s = W.hudScale or 1
    local pad, lh, th = math.Round(10 * s), math.Round(19 * s), math.Round(22 * s)
    surface.SetFont("NRACK.HUD.Title")
    local w = surface.GetTextSize(card.text[1])
    surface.SetFont("NRACK.HUD.Body")
    for i = 2, card.n do w = math.max(w, (surface.GetTextSize(card.text[i]))) end
    local x, y = ScrW() / 2 + math.Round(26 * s), ScrH() / 2 - math.Round(20 * s)
    local hgt = th + (card.n - 1) * lh + pad * 2
    draw.RoundedBox(math.Round(8 * s), x, y, w + pad * 2, hgt, C.card)
    -- thin accent like the app's selected nav item, in the colour of the most important status line
    local accent = C.accent
    for i = 2, card.n do if card.color[i] == C.bad or card.color[i] == C.warn or card.color[i] == C.good then accent = card.color[i] break end end
    surface.SetDrawColor(accent)
    surface.DrawRect(x, y + math.Round(8 * s), math.max(2, math.Round(3 * s)), hgt - math.Round(16 * s))
    draw.SimpleText(card.text[1], "NRACK.HUD.Title", x + pad, y + pad, C.cardText)
    for i = 2, card.n do draw.SimpleText(card.text[i], "NRACK.HUD.Body", x + pad, y + pad + th + (i - 2) * lh, card.color[i]) end
end)
