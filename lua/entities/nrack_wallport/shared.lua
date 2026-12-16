ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "ISP wall port"
ENT.Category = "Neural Rack"
ENT.Spawnable = false
ENT.NrackDef = "wall"

function ENT:SetupDataTables()
    self:NetworkVar("Entity", 0, "owning_ent") -- DarkRP
end
