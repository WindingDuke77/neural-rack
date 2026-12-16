-- Random trouble: ISP line faults (by plan fault rate), mains power cuts (the UPS carries the rack until its battery runs out)
-- and power supply failures. Chances are per 5 seconds and scaled by OutageRate (0 turns all of it off).
NRACK = NRACK or {}

local function cfg(k, d)
    local v = NRACK.GetConfig and NRACK.GetConfig(k)
    if v == nil then return d end
    return v
end

-- Chance per 5 s of a line fault: High is about 1.4 faults an hour, Very low one every 7 hours.
NRACK.FaultChance = { ["Very low"] = 0.0002, Low = 0.0005, Medium = 0.001, High = 0.002 }

local function say(rack, nr, kind, text, title)
    NRACK.HackLog(nr, kind, text)
    local o = NRACK.RackOwner(rack)
    if IsValid(o) then NRACK.Toast(o, kind, title or text, rack:GetRackName()) end
end

local function devName(d) return d:GetLabel() ~= "" and d:GetLabel() or d:DefT().name end

function NRACK.OutageTick(rack, nr, R, dt, roll)
    local now, rate = CurTime(), cfg("OutageRate", 1)
    local scale = rate * dt / 5
    -- ISP line faults
    nr.ispFault = nr.ispFault or {}
    for id, ends in pairs(nr.ispFault) do
        if now >= ends then
            nr.ispFault[id], nr.wanDown[id] = nil, nil
            say(rack, nr, "good", "Internet line restored", "Line fixed")
        end
    end
    for _, w in ipairs(R.wans or {}) do
        local id, p = w.e and w.e.id, NRACK.FaultChance[w.plan and w.plan.fault]
        if id and p and not nr.ispFault[id] and not nr.wanDown[id] and roll() < p * scale then
            local mins = math.random(2, 5)
            nr.ispFault[id], nr.wanDown[id] = now + mins * 60, "fault"
            say(rack, nr, "bad", "WAN " .. w.n .. " (" .. w.plan.name .. ") line fault: the ISP is fixing it, about " .. mins .. " min", "Internet line down")
        end
    end
    -- mains power cut: the UPS battery (R.ups Wh) drains at the rack's draw, recharges in 30 min afterwards
    nr.upsWh = math.min(nr.upsWh or R.ups or 0, R.ups or 0)
    local cut = nr.powerCut
    if cut then
        if now >= cut.ends then
            nr.powerCut = nil
            if cut.dark and cut.setBreaker then nr.breaker = false end
            say(rack, nr, "good", "Mains power is back", "Power restored")
        elseif cut.dark then
            nr.breaker = true -- a reset during the cut cannot bring power back
        else
            nr.upsWh = nr.upsWh - (R.total or 0) * dt / 3600
            if nr.upsWh <= 0 then
                nr.upsWh, cut.dark, cut.setBreaker = 0, true, not nr.breaker
                nr.breaker = true
                say(rack, nr, "bad", "UPS battery empty: the rack is off until mains power returns", "Rack is off")
            end
        end
    else
        nr.upsWh = math.min(R.ups or 0, nr.upsWh + (R.ups or 0) * dt / 1800)
        if roll() < cfg("PowerCutChance", 0.0003) * scale then
            local dark = (nr.upsWh or 0) <= 0
            nr.powerCut = { ends = now + math.random(60, 240), dark = dark, setBreaker = dark and not nr.breaker }
            if dark then nr.breaker = true end
            local mins = R.total and R.total > 0 and math.floor(nr.upsWh / R.total * 60) or 0
            say(rack, nr, "bad", dark and "Mains power cut: no UPS battery, the rack is off" or ("Mains power cut: running on the UPS, about " .. mins .. " min of battery"), "Power cut")
        end
    end
    -- power supply failures: a server with one supply stops; with a spare redundant supply it keeps running
    for _, d in pairs(rack:Devices()) do
        local psu = d.parts and d.parts.psu
        if psu and #psu > 0 and d:GetPowered() and roll() < cfg("PsuFaultChance", 0.00005) * scale then
            local dead = table.remove(psu)
            d:PartsChanged()
            say(rack, nr, "bad", devName(d) .. ": its " .. NRACK.Part("psu", dead).name .. " failed. "
                .. (#psu > 0 and "It runs on the other supply if that is enough." or "It is off until you fit a new supply in the server builder."), "Power supply failed")
        end
    end
end

-- NRACK.Tick also runs on quick re-evaluations, so time is measured instead of counting calls.
hook.Add("NRACK.Tick", "nrack_outages", function(rack, nr, R)
    local now = CurTime()
    local dt = math.min(now - (nr.outageAt or now), 30)
    nr.outageAt = now
    -- no random trouble while a rack is still being set up (same grace as bills: until its first contract)
    if dt > 0 and nr.hadContract then NRACK.OutageTick(rack, nr, R, dt, math.random) end
end)
