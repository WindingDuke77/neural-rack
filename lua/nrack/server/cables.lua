-- Cable list on the server: plugging, unplugging, sending it to clients, dropping cables pulled too far.
util.AddNetworkString("nrack_cables")

function NRACK.SendCables(to)
    net.Start("nrack_cables")
    net.WriteUInt(#NRACK.CableList, 12)
    for _, c in ipairs(NRACK.CableList) do
        -- indexes, not entities: a device spawned this tick (a rack dropped from the inventory) is not on the client yet
        net.WriteUInt(c.a:EntIndex(), 13) net.WriteUInt(c.ap, 7)
        net.WriteUInt(c.b:EntIndex(), 13) net.WriteUInt(c.bp, 7)
        net.WriteString(c.t)
    end
    if to then net.Send(to) else net.Broadcast() end
end

local function changed(c)
    for _, e in ipairs({ c.a, c.b }) do
        local r = IsValid(e) and e.GetRack and e:GetRack()
        if IsValid(r) then r:DevicesChanged() end
    end
    NRACK.SendCables()
end

function NRACK.Connect(a, ap, b, bp, t)
    local why = NRACK.CableProblem(a, ap, b, bp, t)
    if why then return false, why end
    local c = { a = a, ap = ap, b = b, bp = bp, t = t }
    NRACK.CableList[#NRACK.CableList + 1] = c
    changed(c)
    hook.Run("NRACK.CableChanged", c, true)
    return c
end

function NRACK.Unplug(c)
    for k, x in ipairs(NRACK.CableList) do
        if x == c then table.remove(NRACK.CableList, k) break end
    end
    changed(c)
    hook.Run("NRACK.CableChanged", c, false)
end

-- Drop cables whose ends were removed or pulled too far apart.
timer.Create("nrack_cable_check", 1, 0, function()
    for i = #NRACK.CableList, 1, -1 do
        local c = NRACK.CableList[i]
        if not IsValid(c.a) or not IsValid(c.b) or NRACK.PortWorld(c.a, c.ap):Distance(NRACK.PortWorld(c.b, c.bp)) > NRACK.CableMax * 1.15 then
            if IsValid(c.a) then c.a:EmitSound("physics/plastic/plastic_box_impact_soft1.wav", 60, 140) end
            NRACK.Unplug(c)
        end
    end
end)

hook.Add("PlayerInitialSpawn", "nrack_cables", function(ply) timer.Simple(3, function() if IsValid(ply) then NRACK.SendCables(ply) end end) end)
