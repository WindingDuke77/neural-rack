-- Server-room hum for each powered rack near the player: one looping sound per rack, louder and higher with more draw.
local HUM = "ambient/machines/lab_loop1.wav"
local patches = {}

timer.Create("nrack_hum", 0.5, 0, function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end
    local pos = lp:GetPos()
    for _, r in ipairs(ents.FindByClass("nrack_rack")) do
        local info = istable(NRACK.RackInfo) and NRACK.RackInfo[r:EntIndex()]
        local total = info and not info.breaker and info.total or 0
        local p = patches[r]
        if total > 0 and pos:DistToSqr(r:GetPos()) < 900 * 900 then
            if not p then
                p = CreateSound(r, HUM)
                p:SetSoundLevel(60)
                p:PlayEx(0, 100)
                patches[r] = p
            end
            local f = math.min(1, total / 3000)
            p:ChangeVolume(0.12 + 0.3 * f, 0.5)
            p:ChangePitch(92 + 16 * f, 0.5)
        elseif p then
            p:Stop()
            patches[r] = nil
        end
    end
    for r, p in pairs(patches) do
        if not IsValid(r) then p:Stop() patches[r] = nil end
    end
end)
