-- Keeps players' racks over server restarts and while they are away (config SaveRacks).
-- One file per player, data/nrack/saved/<steamid64>.json: racks (server/itemstore.lua PackRack plus position, money and
-- contracts), wall ports and antennas, loose devices, and the cables between racks and to the wall ports / antennas.
-- Saved on leave, on shutdown and every AutosaveMinutes; restored when the owner next joins.
NRACK = NRACK or {}
local DIR = "nrack/saved"
local function cfg(k, d) local v = NRACK.GetConfig(k) if v == nil then return d end return v end
local function path(sid) return DIR .. "/" .. sid .. ".json" end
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

function NRACK.RestoreOwner(ply)
    local sid = sidOf(ply)
    local raw = sid and file.Read(path(sid), "DATA")
    local data = raw and util.JSONToTable(raw)
    if not data then return false end
    file.Delete(path(sid))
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
    for i, x in ipairs(data.loose or {}) do made.loose[i] = NRACK.SpawnDevice(x, toVec(x.pos), toAng(x.ang), ply) end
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
        rack:SetPos(toVec(pack.pos)) rack:SetAngles(toAng(pack.ang))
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
    return true, #(data.racks or {})
end

hook.Add("PlayerDisconnected", "nrack_persist", function(ply) NRACK.SaveOwner(ply, true) end)
hook.Add("ShutDown", "nrack_persist", function() for _, ply in ipairs(player.GetHumans()) do NRACK.SaveOwner(ply, false) end end)
hook.Add("PlayerInitialSpawn", "nrack_persist", function(ply)
    sidOf(ply)
    timer.Simple(5, function()
        if not IsValid(ply) or not cfg("SaveRacks", true) then return end
        for _, rack in ipairs(ents.FindByClass("nrack_rack")) do if owns(ply, rack) then return end end -- already has racks out
        local ok, n = NRACK.RestoreOwner(ply)
        if ok and NRACK.Toast then NRACK.Toast(ply, "success", "Your racks are back", n .. " rack" .. (n == 1 and "" or "s") .. " restored where you left " .. (n == 1 and "it" or "them") .. ".") end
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
