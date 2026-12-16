-- Rack one-shot sounds: breaker trip, alarm while under attack, UPS beeps during a power cut, slow beeps while a contract fails.
-- The running hum is client-side (client/sounds.lua). Plug/unplug clicks live in the cable code.
hook.Add("NRACK.Tick", "nrack_sounds", function(rack, nr, R)
    if nr.breaker and not rack.nrSndBreaker then
        rack:EmitSound("buttons/lever7.wav", 75, 90)
        rack:EmitSound("ambient/energy/zap1.wav", 70)
    end
    rack.nrSndBreaker = nr.breaker
    local now = CurTime()
    if (rack.nrSndNext or 0) > now then return end
    local attacked, failing = false, false
    for _, a in pairs(NRACK.Attacks or {}) do if a.target == rack then attacked = true break end end
    for _, c in ipairs(nr.contracts) do if c.state and c.state ~= "ok" then failing = true break end end
    if R and R.storm then                        -- broadcast storm: every switch on the loop screams
        rack:EmitSound("ambient/alarms/alarm1.wav", 70, 140, 0.35)
        rack.nrSndNext = now + 6
    elseif attacked then
        rack:EmitSound("ambient/alarms/klaxon1.wav", 70, 120, 0.4)
        rack.nrSndNext = now + 8
    elseif nr.powerCut and not nr.breaker then   -- the UPS is carrying the rack
        rack:EmitSound("hl1/fvox/beep.wav", 65)
        rack.nrSndNext = now + 5
    elseif failing then
        rack:EmitSound("buttons/blip1.wav", 60, 90)
        rack.nrSndNext = now + 15
    end
end)
