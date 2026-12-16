-- Neural Rack: a whole server rack in the inventory, with its devices, parts and inside cables (lua/nrack/server/itemstore.lua).
ITEM.Name = "Server rack"
ITEM.Description = "Drop it to place the rack with everything mounted and cabled again."
ITEM.Model = "models/nrack/rack_42u.mdl"
ITEM.Base = "base_darkrp"
ITEM.Stackable = false
ITEM.DontNetwork = { Rack = true } -- a full rack is too big to send on every inventory sync

function ITEM:GetName()
    return self:GetData("Title") or self.Name
end

function ITEM:SaveData(ent)
    local pack = NRACK.PackRack(ent)
    self:SetData("Rack", pack)
    self:SetData("Title", pack.size .. "U rack: " .. pack.name .. " (" .. #pack.devs .. " devices)")
    self:SetModel(ent:GetModel())
end

function ITEM:CanPickup(pl, ent)
    -- crouch+E only when the config allows it; otherwise the app's Pick up button (A.stow sets nrStowing)
    if not ent.nrStowing and not NRACK.GetConfig("StowWithKey") then return false end
    local ok, why = NRACK.CanStow(pl, ent)
    if not ok then pl:ChatPrint("[Neural Rack] " .. why) end
    return ok
end

function ITEM:Pickup(pl, con, slot, ent)
    NRACK.StowRack(pl, ent)
end

function ITEM:LoadData(ent)
    local pack = self:GetData("Rack") or {}
    if pack.size then ent:SetSize(pack.size) end
    if pack.name then ent:SetRackName(pack.name) end
end

function ITEM:Drop(pl, con, slot, ent)
    NRACK.RestoreRack(pl, ent, self:GetData("Rack"))
end
