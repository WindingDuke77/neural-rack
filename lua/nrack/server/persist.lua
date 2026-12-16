-- Keeps players' racks over server restarts and while they are away (config SaveRacks).
-- One file per player, data/nrack/saved/<steamid64>.json: racks (server/itemstore.lua PackRack plus position, money and
-- contracts), wall ports and antennas, loose devices, and the cables between racks and to the wall ports / antennas.
-- Saved on leave, on shutdown and every AutosaveMinutes. When the owner next joins they go into their ItemStore inventory
-- (config RestoreTo "inventory", the default: the spot may have been built on meanwhile), or back where they stood ("world",
-- also used when ItemStore is not installed).
NRACK = NRACK or {}
local DIR = "nrack/saved"
local function cfg(k, d) local v = NRACK.GetConfig(k) if v == nil then return d end return v end
local function path(sid) return DIR .. "/" .. sid .. ".json" end
local function leftPath(sid) return DIR .. "/" .. sid .. "_left.json" end -- did not fit in the inventory: autosaves never overwrite it
-- A player's SteamID64, remembered while valid: during server shutdown it reads "0", which would lose the save.
local function sidOf(ply)
    local s = ply:SteamID64()
    if s and s ~= "0" and s ~= "" then ply.nrSid = s end
    return ply.nrSid
end
local function owns(ply, e) return NRACK.RackOwner(e) == ply end
local function vec(v) return { v.x, v.y, v.z } end
local function ang(a) return { a.p, a.y, a.r } end
-- Deep copy for JSON: a table met twice is copied twice (JSON reads sharing as a loop); real loops, functions and
-- entities are dropped.
local function plain(v, seen)
    if type(v) ~= "table" then return (type(v) == "string" or type(v) == "number" or type(v) == "boolean") and v or nil end
    seen = seen or {}
    if seen[v] then return nil end
    seen[v] = true
    local out = {}
    for k, x in pairs(v) do if type(k) == "string" or type(k) == "number" then out[k] = plain(x, seen) end end
    seen[v] = nil
    return out
end

-- Everything ply owns, as a plain table (nil when they own nothing).
function NRACK.PackOwner(ply)
    local data = { racks = {}, exts = {}, loose = {}, cables = {}, points = {} }
    local where = {} -- entity -> { kind, index, device index }
    for _, rack in ipairs(ents.FindByClass("nrack_rack")) do
        if owns(ply, rack) then
            local nr = NRACK.RackData(rack)
            local pack = NRACK.PackRack(rack)
            pack.pos, pack.ang = vec(rack:GetPos()), ang(rack:GetAngles())
            pack.nr.uncollected, pack.nr.contracts, pack.nr.hadContract, pack.nr.breaker = math.floor(nr.uncollected or 0), plain(nr.contracts or {}), nr.hadContract, nr.breaker
            data.racks[#data.racks + 1] = pack
            local di = 0
            pack.oldIds = {}
            for _, d in SortedPairs(rack:Devices()) do di = di + 1 where[d] = { "rack", #data.racks, di } pack.oldIds[di] = tostring(d:EntIndex()) end -- PackRack's order
        end
    end
    for _, cls in ipairs({ "nrack_wallport", "nrack_antenna" }) do
        for _, e in ipairs(ents.FindByClass(cls)) do
            if owns(ply, e) then
                local id, plan = tostring(e:EntIndex()), nil
                for _, rack in ipairs(ents.FindByClass("nrack_rack")) do plan = plan or (rack.nr and rack.nr.plans[id]) end
                data.exts[#data.exts + 1] = { class = cls, pos = vec(e:GetPos()), ang = ang(e:GetAngles()), plan = plan }
                where[e] = { "ext", #data.exts }
            end
        end
    end
    -- shared map fiber points are nobody's: remember where they are, to re-plug into the same one on restore
    for _, e in ipairs(NRACK.MapPoints and NRACK.MapPoints() or {}) do
        data.points[#data.points + 1] = vec(e:GetPos())
        where[e] = { "point", #data.points }
    end
    for _, d in ipairs(ents.FindByClass("nrack_device")) do
        if owns(ply, d) and not d:IsMounted() then
            local pack = NRACK.PackDevice(d)
            pack.pos, pack.ang = vec(d:GetPos()), ang(d:GetAngles())
            data.loose[#data.loose + 1] = pack
            where[d] = { "loose", #data.loose }
        end
    end
    -- cables a rack's own pack does not hold: between racks, to wall ports / antennas, to loose devices
    for _, c in ipairs(NRACK.CableList) do
        local A, B = where[c.a], where[c.b]
        if A and B and not (A[1] == "rack" and B[1] == "rack" and A[2] == B[2]) then
            -- copies: JSON refuses a table that appears twice (it reads it as a loop)
            data.cables[#data.cables + 1] = { a = { A[1], A[2], A[3] }, ap = c.ap, b = { B[1], B[2], B[3] }, bp = c.bp, t = c.t }
        end
    end
    if #data.racks + #data.exts + #data.loose == 0 then return nil end
    return data
end

function NRACK.SaveOwner(ply, remove)
    if not cfg("SaveRacks", true) or not IsValid(ply) or ply:IsBot() then return end
    local sid = sidOf(ply)
    if not sid then return end
    local ok, data = pcall(NRACK.PackOwner, ply)
    if not ok then ErrorNoHalt("[Neural Rack] saving " .. ply:Nick() .. "'s racks: " .. tostring(data) .. "\n") return end
    if not data then return end
    file.CreateDir(DIR)
    file.Write(path(sid), util.TableToJSON(plain(data)))
    if not remove then return end
    for _, rack in ipairs(ents.FindByClass("nrack_rack")) do
        if owns(ply, rack) then
            for _, d in pairs(rack:Devices()) do d:SetParent(nil) d:Remove() end
            rack:Remove()
        end
    end
    for _, cls in ipairs({ "nrack_wallport", "nrack_antenna", "nrack_device" }) do
        for _, e in ipairs(ents.FindByClass(cls)) do if IsValid(e) and owns(ply, e) then e:Remove() end end
    end
end

local function toVec(t) return Vector(t[1], t[2], t[3]) end
local function toAng(t) return Angle(t[1], t[2], t[3]) end
local function setOwner(e, ply)
    if e.CPPISetOwner then e:CPPISetOwner(ply) end
    if e.Setowning_ent then e:Setowning_ent(ply) end
    e:SetCreator(ply)
end

-- Puts saved racks and loose devices into ply's inventory (bank when that is full). Uncollected money is paid out and
-- wall ports / 5G antennas are refunded (they are not inventory items); cables between racks are not kept. What does not
-- fit stays saved for the next join. Returns racks stored, devices stored, money paid, items left over.
function NRACK.RestoreToInventory(ply, data)
    local left = { racks = {}, exts = {}, loose = {}, cables = {}, points = {} }
    local racks, devs, paid = 0, 0, 0
    local function put(item)
        for _, con in ipairs({ ply.Inventory, ply.BankLoaded and ply.Bank or false }) do
            if con and con:CanFit(item) and con:AddItem(item) then return true end
        end
    end
    for _, pack in ipairs(data.racks or {}) do
        local nr = pack.nr or {}
        local item = itemstore.Item("nrack_rack")
        pack.pos, pack.ang, pack.oldIds = nil, nil, nil
        item:SetData("Rack", pack)
        item:SetData("Title", (pack.size or 42) .. "U rack: " .. (pack.name or "Rack") .. " (" .. #(pack.devs or {}) .. " devices)")
        item:SetModel("models/nrack/rack_" .. (pack.size or 42) .. "u.mdl")
        if put(item) then
            -- settled like a stowed rack: money paid out, contracts end (the item keeps everything else)
            paid, racks = paid + math.floor(nr.uncollected or 0), racks + 1
            nr.uncollected, nr.contracts, nr.breaker = nil, nil, nil
        else
            left.racks[#left.racks + 1] = pack
        end
    end
    for _, dv in ipairs(data.loose or {}) do
        local d = NRACK.Defs[dv.def]
        if d then
            dv.pos, dv.ang = nil, nil
            local item = itemstore.Item("nrack_device")
            item:SetData("Device", dv)
            item:SetData("Title", ((dv.label and dv.label ~= "") and dv.label or d.name) .. " (" .. d.u .. "U)")
            item:SetModel("models/nrack/dev_" .. d.u .. "u.mdl")
            if put(item) then devs = devs + 1 else left.loose[#left.loose + 1] = dv end
        end
    end
    for _, x in ipairs(data.exts or {}) do paid = paid + (NRACK.Price(x.class == "nrack_wallport" and "wall" or "ant") or 0) end
    if paid > 0 then NRACK.Econ.Give(ply, paid) end
    if ply.QueueInventorySave then ply:QueueInventorySave() end
    local nLeft = #left.racks + #left.loose
    if nLeft > 0 then file.CreateDir(DIR) file.Write(leftPath(sidOf(ply)), util.TableToJSON(plain(left))) end
    return racks, devs, paid, nLeft
end

function NRACK.RestoreOwner(ply)
    local sid = sidOf(ply)
    local raw = sid and file.Read(path(sid), "DATA")
    local data = raw and util.JSONToTable(raw)
    -- items that did not fit in the inventory last time come along too
    local rawLeft = sid and file.Read(leftPath(sid), "DATA")
    local extra = rawLeft and util.JSONToTable(rawLeft)
    if extra then
        data = data or { racks = {}, exts = {}, loose = {}, cables = {}, points = {} }
        for _, k in ipairs({ "racks", "loose" }) do data[k] = data[k] or {} for _, x in ipairs(extra[k] or {}) do data[k][#data[k] + 1] = x end end
        file.Delete(leftPath(sid))
    end
    if not data then return false end
    file.Delete(path(sid))
    if itemstore and cfg("RestoreTo", "inventory") ~= "world" then return "inventory", NRACK.RestoreToInventory(ply, data) end
    local made = { rack = {}, ext = {}, loose = {}, point = {} }
    for i, p in ipairs(data.points or {}) do
        local pos = toVec(p)
        for _, e in ipairs(NRACK.MapPoints and NRACK.MapPoints() or {}) do if e:GetPos():DistToSqr(pos) < 16 then made.point[i] = e end end
    end
    for i, x in ipairs(data.exts or {}) do
        local e = ents.Create(x.class)
        e:SetPos(toVec(x.pos)) e:SetAngles(toAng(x.ang)) e:Spawn()
        setOwner(e, ply)
        local phys = e:GetPhysicsObject() if IsValid(phys) then phys:EnableMotion(false) end
        made.ext[i] = e
    end
    for i, x in ipairs(data.loose or {}) do made.loose[i] = NRACK.SpawnDevice(x, x.pos and toVec(x.pos) or ply:GetPos() + ply:GetForward() * 40 + Vector(0, 0, 20 + i * 8), x.ang and toAng(x.ang) or Angle(), ply) end
    local pending = #(data.racks or {})
    local function finish()
        local function ent(w) return w[1] == "rack" and made.rack[w[2]] and made.rack[w[2]][w[3]] or w[1] ~= "rack" and made[w[1]][w[2]] end
        for _, c in ipairs(data.cables or {}) do
            local a, b = ent(c.a), ent(c.b)
            if IsValid(a) and IsValid(b) and NRACK.Cables[c.t] and not NRACK.CableProblem(a, c.ap, b, c.bp, c.t) then NRACK.Connect(a, c.ap, b, c.bp, c.t) end
        end
        -- broadband plans were keyed by the old wall port / antenna entities
        for i, x in ipairs(data.exts or {}) do
            if x.plan and IsValid(made.ext[i]) then
                for _, rack in pairs(made.racks or {}) do if IsValid(rack) then NRACK.RackData(rack).plans[tostring(made.ext[i]:EntIndex())] = x.plan end end
            end
        end
        for _, rack in pairs(made.racks or {}) do if IsValid(rack) then hook.Run("NRACK.RackChanged", rack) end end
    end
    made.racks = {}
    for i, pack in ipairs(data.racks or {}) do
        local rack = ents.Create("nrack_rack")
        rack:SetSize(pack.size or 42)
        -- a leftover from an inventory restore has no position: in front of the owner
        rack:SetPos(pack.pos and toVec(pack.pos) or ply:GetPos() + ply:GetForward() * (60 + i * 30)) rack:SetAngles(pack.ang and toAng(pack.ang) or Angle(0, ply:EyeAngles().y + 180, 0))
        rack:Spawn()
        setOwner(rack, ply)
        if pack.name then rack:SetRackName(pack.name) end
        local phys = rack:GetPhysicsObject() if IsValid(phys) then phys:EnableMotion(false) end
        made.racks[i] = rack
        NRACK.RestoreRack(ply, rack, pack, function(devs)
            made.rack[i] = devs
            -- contracts name their server by entity index, which changed: point them at the new devices
            local map = {}
            for di, old in pairs(pack.oldIds or {}) do if IsValid(devs[di]) then map[old] = tostring(devs[di]:EntIndex()) end end
            local nr, keep = NRACK.RackData(rack), {}
            for _, c in ipairs(nr.contracts or {}) do if map[c.server] then c.server = map[c.server] keep[#keep + 1] = c end end
            nr.contracts = keep
            if nr.minerOn and map[nr.minerOn] then nr.minerOn = map[nr.minerOn] end
            pending = pending - 1
            if pending == 0 then finish() end
        end)
    end
    if pending == 0 then finish() end
    return "world", #(data.racks or {})
end

hook.Add("PlayerDisconnected", "nrack_persist", function(ply) NRACK.SaveOwner(ply, true) end)
hook.Add("ShutDown", "nrack_persist", function() for _, ply in ipairs(player.GetHumans()) do NRACK.SaveOwner(ply, false) end end)
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
hook.Add("PlayerInitialSpawn", "nrack_persist", function(ply)
    local sid = sidOf(ply)
    if not sid then return end
    local tries = 0
    -- every 2 s until the player's ItemStore inventory has loaded (adding items before that would be overwritten)
    timer.Create("nrack_restore_" .. sid, 2, 0, function()
        tries = tries + 1
        if not IsValid(ply) or not cfg("SaveRacks", true) or tries > 60 then timer.Remove("nrack_restore_" .. sid) return end
        if tries < 3 then return end -- let the player finish spawning
        if itemstore and cfg("RestoreTo", "inventory") ~= "world" and not (ply.Inventory and ply.InventoryLoaded) then return end
        timer.Remove("nrack_restore_" .. sid)
        local toInv = itemstore and cfg("RestoreTo", "inventory") ~= "world"
        if not toInv then -- world: never drop saved racks on top of ones already out
            for _, rack in ipairs(ents.FindByClass("nrack_rack")) do if owns(ply, rack) then return end end
        end
        local how, racks, devs, paid, nLeft = NRACK.RestoreOwner(ply)
        if not how or not NRACK.Toast then return end
        if how == "inventory" then
            if racks + devs == 0 and paid == 0 and (nLeft or 0) == 0 then return end
            local body = {}
            if racks + devs > 0 then body[#body + 1] = (racks > 0 and plural(racks, "rack") or "") .. (racks > 0 and devs > 0 and " and " or "") .. (devs > 0 and plural(devs, "device") or "") .. " put in your inventory: drop them where you want them." end
            if paid > 0 then body[#body + 1] = "Paid out " .. NRACK.Fmt.money(paid) .. " (uncollected money and refunds for wall ports and antennas)." end
            if nLeft > 0 then body[#body + 1] = plural(nLeft, "item") .. " did not fit and stay saved: make room and rejoin." end
            NRACK.Toast(ply, nLeft > 0 and "warn" or "success", "Your racks are in your inventory", table.concat(body, " "))
        else
            NRACK.Toast(ply, "success", "Your racks are back", plural(racks, "rack") .. " restored where you left " .. (racks == 1 and "it" or "them") .. ".")
        end
    end)
end)
hook.Add("PlayerSpawn", "nrack_persist", function(ply) sidOf(ply) end)
timer.Create("nrack_autosave", 60, 0, function()
    for _, ply in ipairs(player.GetHumans()) do sidOf(ply) end -- remembered for the shutdown save
    local m = cfg("AutosaveMinutes", 5)
    if not m or m <= 0 then return end
    NRACK.nextAutosave = NRACK.nextAutosave or CurTime() + m * 60
    if CurTime() < NRACK.nextAutosave then return end
    NRACK.nextAutosave = CurTime() + m * 60
    for _, ply in ipairs(player.GetHumans()) do NRACK.SaveOwner(ply, false) end
end)
