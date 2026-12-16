-- Fiber point: a shared ISP termination box placed by admins (weapons/nrack_pointtool.lua, server/points.lua).
-- Nobody owns it; anyone may plug a gateway into a free port and pays their own broadband plan for that line.
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Fiber point"
ENT.Category = "Neural Rack"
ENT.Spawnable = false
ENT.NrackDef = "fiber"

function ENT:SetupDataTables()
    self:NetworkVar("Bool", 0, "Public")
end
