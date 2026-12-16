ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Rack device"
ENT.Category = "Neural Rack"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH

function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "Def")
    self:NetworkVar("String", 1, "Label")
    self:NetworkVar("String", 2, "Nics")          -- comma list of fitted network card keys, for drawing their ports
    self:NetworkVar("String", 3, "Wans")          -- gateways with wanPorts: built-in ports set to WAN ("1,4"); "" = catalogue default
    self:NetworkVar("Entity", 0, "Rack")
    self:NetworkVar("Entity", 1, "owning_ent")    -- DarkRP
    self:NetworkVar("Entity", 2, "SnapRack")      -- rack it would snap into if let go now
    self:NetworkVar("Int", 0, "U")                -- bottom U when mounted, 0 when loose
    self:NetworkVar("Int", 1, "SnapU")
    self:NetworkVar("Bool", 0, "Powered")
end

function ENT:DefT() return NRACK.Defs[self:GetDef()] end
function ENT:DisplayName()
    local l = self:GetLabel()
    return l ~= "" and l or (self:DefT() and self:DefT().name or "Device")
end
function ENT:NicList()
    local s = self:GetNics()
    return s == "" and {} or string.Explode(",", s)
end
function ENT:BuiltInPorts()
    local n = 0
    for _, p in ipairs(self:DefT().ports or {}) do n = n + p[3] end
    return n
end
function ENT:IsMounted() return self:GetU() > 0 and IsValid(self:GetRack()) end
