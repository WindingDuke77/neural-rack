-- ItemStore support: a rack goes into the inventory with every device, its parts and the cables inside it,
-- and comes back mounted and cabled when dropped. The item definitions are lua/itemstore/items/nrack_*.lua.
NRACK = NRACK or {}

local function owner(e)
    local o = e.CPPIGetOwner and e:CPPIGetOwner()
    if not IsValid(o) and e.Getowning_ent then o = e:Getowning_ent() end
    return IsValid(o) and o or nil
end

local function setOwner(e, ply)
    if not IsValid(ply) then return end
    if e.CPPISetOwner then e:CPPISetOwner(ply) end
    if e.Setowning_ent then e:Setowning_ent(ply) end
    e:SetCreator(ply)
end

-- ItemStore ignores owners on this kind of server (IgnoreOwner), so we check ourselves.
function NRACK.CanStow(ply, ent)
    if owner(ent) ~= ply and not NRACK.IsAdmin(ply) then return false, "That belongs to someone else." end
    local rack = ent:GetClass() == "nrack_rack" and ent or (ent.GetRack and ent:GetRack())
    for target, a in pairs(NRACK.Attacks or {}) do
        if IsValid(rack) and (target == rack or a.from == rack) then return false, "Not while an attack is running on this rack." end
    end
    return true
end

function NRACK.PackDevice(d)
    return { def = d:GetDef(), label = d:GetLabel(), wans = d.GetWans and d:GetWans() ~= "" and d:GetWans() or nil, parts = d.parts and table.Copy(d.parts) or nil, psuMode = d.psuMode, hp = d:GetNW2Int("nrHP", 0) > 0 and d:GetNW2Int("nrHP") or nil }
end

-- Plain table for the item. Contracts and uncollected money stay out: they are settled when the rack is stowed.
function NRACK.PackRack(rack)
    local nr = NRACK.RackData(rack)
    local devs, index = {}, {}
    for u, d in SortedPairs(rack:Devices()) do
        local id, dv = tostring(d:EntIndex()), NRACK.PackDevice(d)
        dv.u, dv.prio, dv.fw, dv.miner = u, nr.prio[id], nr.firmware[id], (nr.miner and nr.minerOn == id) or nil
        devs[#devs + 1] = dv
        index[d] = #devs
    end
    local cables = {}
    for _, c in ipairs(NRACK.CableList) do
        if index[c.a] and index[c.b] then cables[#cables + 1] = { a = index[c.a], ap = c.ap, b = index[c.b], bp = c.bp, t = c.t } end
    end
    local log = {}
    for i = math.max(1, #nr.log - 19), #nr.log do log[#log + 1] = nr.log[i] end
    local keep = { rep = nr.rep, repXP = nr.repXP, upgrades = nr.upgrades, wanMode = nr.wanMode, scan = nr.scan, feed = nr.feed, spare = nr.spare, log = log, lastScan = nr.lastScan,
        minerFound = nr.minerFound, minerBy = nr.minerBy, minerByName = nr.minerByName, minerPay = nr.minerPay, minerSince = nr.minerSince }
    return { size = rack:GetSize(), name = rack:GetRackName(), devs = devs, cables = cables, nr = keep, hp = rack:GetNW2Int("nrHP", 0) > 0 and rack:GetNW2Int("nrHP") or nil }
end

-- Called after ItemStore accepted the rack, just before it removes the entity.
function NRACK.StowRack(ply, rack)
    local nr = NRACK.RackData(rack)
    local pay = math.floor(nr.uncollected or 0)
    if pay > 0 then NRACK.Econ.Give(ply, pay) end
    nr.uncollected = 0
    for _, c in ipairs(nr.contracts or {}) do hook.Run("NRACK.ContractEnded", rack, c, "stowed") end
    nr.contracts = {}
    for _, d in pairs(rack:Devices()) do
        for i = #NRACK.CableList, 1, -1 do
            local c = NRACK.CableList[i]
            if c.a == d or c.b == d then NRACK.Unplug(c) end
        end
        d:SetParent(nil) -- or the rack's OnRemove would drop it on the floor
        d:Remove()
    end
    if NRACK.Toast and pay > 0 then NRACK.Toast(ply, "good", "Rack stowed", "Paid out " .. NRACK.Fmt.money(pay) .. " uncollected. Its contracts ended.") end
end

function NRACK.StowDevice(ply, d)
    for i = #NRACK.CableList, 1, -1 do
        local c = NRACK.CableList[i]
        if c.a == d or c.b == d then NRACK.Unplug(c) end
    end
    local rack = d.GetRack and d:GetRack()
    d:SetParent(nil)
    if IsValid(rack) then timer.Simple(0, function() if IsValid(rack) then rack:DevicesChanged() end end) end
end

function NRACK.SpawnDevice(dv, pos, ang, ply)
    local e = ents.Create("nrack_device")
    e:SetDef(dv.def)
    if dv.label and dv.label ~= "" then e:SetLabel(dv.label) end
    if dv.wans then e:SetWans(dv.wans) end
    e.parts, e.psuMode = dv.parts and table.Copy(dv.parts) or nil, dv.psuMode
    e:SetPos(pos)
    e:SetAngles(ang)
    e:Spawn()
    if dv.hp and NRACK.SetHealth then NRACK.SetHealth(e, dv.hp) end
    if e.parts then e:PartsChanged() end
    setOwner(e, ply)
    return e
end

-- Dropped rack: mount every device again, re-plug the inside cables and restore settings.
-- done(made): optional, called with the new device entities in pack.devs order (server/persist.lua re-plugs outside cables).
function NRACK.RestoreRack(ply, rack, pack, done)
    if not pack then return end
    timer.Simple(0, function()
        if not IsValid(rack) then return end
        setOwner(rack, ply)
        if pack.hp and NRACK.SetHealth then NRACK.SetHealth(rack, pack.hp) end
        local made = {}
        for i, dv in ipairs(pack.devs or {}) do
            if NRACK.Defs[dv.def] and rack:FreeAt(dv.def, dv.u) then
                local e = NRACK.SpawnDevice(dv, rack:LocalToWorld(NRACK.MountPos(dv.u)), rack:GetAngles(), ply)
                e:MountTo(rack, dv.u)
                made[i] = e
            end
        end
        for _, c in ipairs(pack.cables or {}) do
            if made[c.a] and made[c.b] and NRACK.Cables[c.t] then NRACK.Connect(made[c.a], c.ap, made[c.b], c.bp, c.t) end
        end
        local nr = NRACK.RackData(rack)
        for k, v in pairs(pack.nr or {}) do nr[k] = v end
        for i, dv in ipairs(pack.devs or {}) do
            local e = made[i]
            if e then
                local id = tostring(e:EntIndex())
                if dv.prio then nr.prio[id] = dv.prio end
                if dv.fw then nr.firmware[id] = dv.fw end
                if dv.miner then nr.miner, nr.minerOn = true, id end -- malware travels with the rack
            end
        end
        rack:DevicesChanged()
        if done then done(made) end
    end)
end
