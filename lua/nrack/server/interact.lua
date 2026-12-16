-- Pull a mounted device out of its rack: the client sends this after the player held the pull key (client/interact.lua).
util.AddNetworkString("nrack_pull")

net.Receive("nrack_pull", function(_, ply)
    if (ply.nrackPullAt or 0) > CurTime() - 0.25 then return end
    ply.nrackPullAt = CurTime()
    local dev = net.ReadEntity()
    if not IsValid(dev) or dev:GetClass() ~= "nrack_device" or not dev:IsMounted() then return end
    local rack = dev:GetRack()
    if not ply:Alive() or ply:GetShootPos():DistToSqr(dev:WorldSpaceCenter()) > 160 * 160 then return end
    -- the player must really be looking at that device, not just near it
    if rack:DeviceAimedAt(ply) ~= dev and ply:GetEyeTrace().Entity ~= dev then return end
    if not NRACK.CanTouch(ply, dev) then
        if DarkRP then DarkRP.notify(ply, 1, 4, "This device belongs to someone else.") end
        return
    end
    dev:Unmount(ply)
end)
