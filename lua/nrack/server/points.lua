-- Fiber points: shared ISP termination boxes admins place with the fiber point tool (weapons/nrack_pointtool.lua).
-- Saved per map in data/nrack/points/<map>.json and put back on every map start and cleanup. Nobody owns them and
-- players cannot move, remove or tool them; anyone may plug in (shared/geometry.lua CanTouch), and only the owner of
-- the other end may unplug a line (weapons/nrack_cabletool.lua).
NRACK = NRACK or {}
local DIR = "nrack/points"
local function file_() return DIR .. "/" .. game.GetMap() .. ".json" end

function NRACK.MapPoints()
    local list = {}
    for _, e in ipairs(ents.FindByClass("nrack_fiberpoint")) do if e:GetPublic() then list[#list + 1] = e end end
    return list
end

-- except: a point being removed this tick (it still shows in FindByClass). Demo points (!nrack demo multi) are never saved.
function NRACK.SavePoints(except)
    local out = {}
    for _, e in ipairs(NRACK.MapPoints()) do
        if e == except or e.nrDemo then continue end
        local p, a = e:GetPos(), e:GetAngles()
        out[#out + 1] = { p.x, p.y, p.z, a.p, a.y, a.r }
    end
    file.CreateDir(DIR)
    file.Write(file_(), util.TableToJSON(out))
    return #out
end

function NRACK.SpawnPoint(pos, ang)
    local e = ents.Create("nrack_fiberpoint")
    e:SetPos(pos) e:SetAngles(ang)
    e:Spawn()
    e:SetPublic(true)
    return e
end

local function load()
    for _, e in ipairs(NRACK.MapPoints()) do e:Remove() end
    local list = util.JSONToTable(file.Read(file_(), "DATA") or "") or {}
    for _, t in ipairs(list) do NRACK.SpawnPoint(Vector(t[1], t[2], t[3]), Angle(t[4], t[5], t[6])) end
    if #list > 0 then print("[Neural Rack] " .. #list .. " fiber points placed on " .. game.GetMap()) end
end
hook.Add("InitPostEntity", "nrack_points", load)
hook.Add("PostCleanupMap", "nrack_points", load)

-- players never move, tool or take a map point; admins can only remove it with the point tool
local function public(e) return IsValid(e) and e:GetClass() == "nrack_fiberpoint" and e:GetPublic() end
hook.Add("PhysgunPickup", "nrack_points", function(ply, e) if public(e) then return false end end)
hook.Add("GravGunPickupAllowed", "nrack_points", function(ply, e) if public(e) then return false end end)
hook.Add("CanTool", "nrack_points", function(ply, tr, tool) if public(tr.Entity) then return false end end)
hook.Add("CanProperty", "nrack_points", function(ply, prop, e) if public(e) then return false end end)
hook.Add("canPocket", "nrack_points", function(ply, e) if public(e) then return false, "Fiber points stay where they are." end end)
