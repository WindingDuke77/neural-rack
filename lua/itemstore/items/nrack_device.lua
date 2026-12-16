-- Neural Rack: one rack device (switch, server with its parts, UPS...) in the inventory.
ITEM.Name = "Rack device"
ITEM.Description = "Drop it, then carry it to a rack and let go in front of a free space."
ITEM.Model = "models/nrack/dev_1u.mdl"
ITEM.Base = "base_darkrp"
ITEM.Stackable = false

function ITEM:GetName()
    return self:GetData("Title") or self.Name
end

function ITEM:SaveData(ent)
    local dv = NRACK.PackDevice(ent)
    self:SetData("Device", dv)
    local d = NRACK.Defs[dv.def]
    self:SetData("Title", (dv.label ~= "" and dv.label or d.name) .. " (" .. d.u .. "U)")
    self:SetModel(ent:GetModel())
end

function ITEM:CanPickup(pl, ent)
    -- a mounted device: crouch+E only when the config allows it (loose devices can always be picked up)
    if IsValid(ent.GetRack and ent:GetRack()) and not NRACK.GetConfig("StowWithKey") then return false end
    local ok, why = NRACK.CanStow(pl, ent)
    if not ok then pl:ChatPrint("[Neural Rack] " .. why) end
    return ok
end

function ITEM:Pickup(pl, con, slot, ent)
    NRACK.StowDevice(pl, ent)
end

function ITEM:LoadData(ent)
    local dv = self:GetData("Device")
    if not dv then return end
    ent:SetDef(dv.def)
    if dv.label and dv.label ~= "" then ent:SetLabel(dv.label) end
    ent.parts, ent.psuMode = dv.parts and table.Copy(dv.parts) or nil, dv.psuMode
end

function ITEM:Drop(pl, con, slot, ent)
    if ent.parts then ent:PartsChanged() end
end
