-- Health limits, shared so the hover card and the rack app can show them (damage itself: server/health.lua).
NRACK = NRACK or {}
local function cfg(k, d) local v = NRACK.GetConfig(k) if v == nil then return d end return v end

function NRACK.MaxHealth(e)
    local c = e:GetClass()
    if c == "nrack_rack" then return cfg("RackHealth", 800) end
    if c == "nrack_device" then return cfg("DeviceHealth", 250) end
    return cfg("WorldItemHealth", 150)
end
function NRACK.Health(e) return e:GetNW2Int("nrHP", NRACK.MaxHealth(e)) end
-- 0..1
function NRACK.HealthFrac(e) local m = NRACK.MaxHealth(e) return m > 0 and math.Clamp(NRACK.Health(e) / m, 0, 1) or 1 end
