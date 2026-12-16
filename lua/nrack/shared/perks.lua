-- Rack upgrades (bought per rack) and VIP perks (by user group), both from nrack_config.lua. Shared so the client can
-- show them; the server applies them (server/economy.lua, shared/darkrp.lua limits, server/actions.lua buyUpgrade).
NRACK = NRACK or {}
local function cfg(k, d) local v = NRACK.GetConfig(k) if v == nil then return d end return v end

-- The highest VIP tier the player's groups match, or nil.
function NRACK.VipOf(ply)
    if not cfg("VipEnabled", true) or not IsValid(ply) or not ply:IsPlayer() then return nil end
    local tiers = cfg("VIP", {})
    local named = hook.Run("NRACK.VipTier", ply)
    for i = #tiers, 1, -1 do
        local t = tiers[i]
        if named and t.name == named then return t end
        for _, g in ipairs(t.groups or {}) do if ply:IsUserGroup(g) then return t end end
    end
end

function NRACK.UpgradeDefs() return cfg("UpgradesEnabled", true) and cfg("Upgrades", {}) or {} end
function NRACK.UpgradeLevel(nr, key) return (nr and nr.upgrades and nr.upgrades[key]) or 0 end

-- Price of the next level of key for a rack owned by ply (nil when maxed or unknown).
function NRACK.UpgradePrice(key, level, ply)
    local u = NRACK.UpgradeDefs()[key]
    if not u or level >= (u.max or #u.prices) then return nil end
    local base = u.prices[level + 1] or u.prices[#u.prices]
    local vip = NRACK.VipOf(ply)
    return math.Round(base * cfg("UpgradePriceMultiplier", 1) * (1 - (vip and vip.upgradeDiscount or 0)))
end

-- What a rack gets from its upgrades plus its owner's VIP tier.
function NRACK.RackPerks(nr, owner)
    local U, vip = NRACK.UpgradeDefs(), NRACK.VipOf(owner)
    local function up(k) local u = U[k] return u and NRACK.UpgradeLevel(nr, k) * (u.per or 0) or 0 end
    return {
        slots = math.floor(up("slots") + (vip and vip.contractSlots or 0)),
        pay = (1 + up("pay")) * (vip and vip.payMultiplier or 1),
        offers = math.floor(up("offers")),
        bills = math.Clamp(up("bills") + (vip and vip.billDiscount or 0), 0, 0.9),
        vip = vip and vip.name or nil,
    }
end

-- Extra racks / devices a player may own.
function NRACK.VipLimit(ply, key) local v = NRACK.VipOf(ply) return v and v[key] or 0 end
