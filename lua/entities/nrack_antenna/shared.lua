ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "5G antenna"
ENT.Category = "Neural Rack"
ENT.Spawnable = false
ENT.NrackDef = "ant"
ENT.RenderGroup = RENDERGROUP_BOTH

function ENT:SetupDataTables()
    self:NetworkVar("Entity", 0, "owning_ent") -- DarkRP
    self:NetworkVar("Float", 0, "Signal")      -- 0..1, from NRACK.AntennaSignal (shared/signal.lua)
    self:NetworkVar("String", 0, "SignalWhy")  -- e.g. "outdoors · 4.5 m up"
end
