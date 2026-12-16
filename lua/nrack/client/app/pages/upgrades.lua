-- Upgrades page: buy rack upgrades (contract slots, pay, offers, bills) and see the owner's VIP perks.
-- Data: ctx.nr.shop / perks / vip / tier from server/runtime.lua; the buy is the buyUpgrade action.
if not (NRACK.App and NRACK.App.RegisterPage) then return end

local function pct(f) return math.Round(f * 100) .. "%" end

-- What `levels` levels of an upgrade do, in words.
local function effect(key, per, levels)
    local v = per * levels
    if key == "slots" then return "+" .. math.floor(v) .. " contract slot" .. (v == 1 and "" or "s") end
    if key == "pay" then return "+" .. pct(v) .. " pay" end
    if key == "offers" then return "+" .. math.floor(v) .. " offer" .. (v == 1 and "" or "s") .. " on the board" end
    if key == "bills" then return "-" .. pct(v) .. " bills" end
    return "level " .. levels
end

-- A row of level pips: filled up to level.
local function pips(parent, level, max)
    local S, C = NRUI.S, NRUI.Theme.Color
    local p = NRUI.Blank(parent)
    p:Dock(TOP) p:SetTall(S(10)) p:DockMargin(0, S(10), 0, 0)
    p.Paint = function(_, w, h)
        local gap = S(4)
        local pw = math.min(S(40), (w - gap * (max - 1)) / max)
        for i = 1, max do draw.RoundedBox(S(3), (i - 1) * (pw + gap), 0, pw, h, i <= level and C.primary or C.panelHi) end
    end
end

local function vipText(v)
    local parts = {}
    if (v.contractSlots or 0) > 0 then parts[#parts + 1] = "+" .. v.contractSlots .. " contract slot" .. (v.contractSlots == 1 and "" or "s") .. " per rack" end
    if (v.payMultiplier or 1) ~= 1 then parts[#parts + 1] = "+" .. pct(v.payMultiplier - 1) .. " pay" end
    if (v.billDiscount or 0) > 0 then parts[#parts + 1] = "-" .. pct(v.billDiscount) .. " bills" end
    if (v.upgradeDiscount or 0) > 0 then parts[#parts + 1] = pct(v.upgradeDiscount) .. " off upgrades" end
    if (v.extraRacks or 0) > 0 then parts[#parts + 1] = "+" .. v.extraRacks .. " rack" .. (v.extraRacks == 1 and "" or "s") end
    if (v.extraDevices or 0) > 0 then parts[#parts + 1] = "+" .. v.extraDevices .. " devices" end
    return table.concat(parts, ", ")
end

NRACK.App.RegisterPage("upgrades", { title = "Upgrades", icon = "money", order = 85, build = function(parent, ctx)
    local nr, S = ctx.nr or {}, NRUI.S
    local shop, perks, tier = nr.shop or {}, nr.perks or { slots = 0, pay = 1, offers = 0, bills = 0 }, nr.tier or {}

    -- VIP: the owner's tier, or what the tiers give
    if nr.vip then
        NRUI.Alert(parent, { kind = "good", title = nr.vip.name .. " perks on this rack", body = vipText(nr.vip) .. ".", dock = TOP, margin = { 0, 0, 0, 16 } })
    else
        local tiers = NRACK.GetConfig("VipEnabled") ~= false and NRACK.GetConfig("VIP") or {}
        if #tiers > 0 then
            local lines = {}
            for _, t in ipairs(tiers) do lines[#lines + 1] = t.name .. ": " .. vipText(t) end
            NRUI.Alert(parent, { kind = "info", title = "VIP perks", body = table.concat(lines, "\n"), dock = TOP, margin = { 0, 0, 0, 16 } })
        end
    end

    NRUI.StatStrip(NRUI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 16 } }), { dock = TOP, items = {
        { value = tostring(tier.slots or 3), label = "Contract slots (" .. (tier.base or 3) .. " from reputation)" },
        { value = "+" .. pct((perks.pay or 1) - 1), label = "Pay bonus" },
        { value = "+" .. (perks.offers or 0), label = "Extra offers" },
        { value = "-" .. pct(perks.bills or 0), label = "Bill discount" },
    } })

    if #shop == 0 then
        return NRUI.Empty(parent, { title = "Upgrades are off", body = "The server has switched rack upgrades off.", dock = TOP })
    end
    local cols = NRUI.Columns(parent, { widths = { 0, 0 } })
    for i, u in ipairs(shop) do
        local card = NRUI.SectionPanel(cols[(i - 1) % 2 + 1], { title = u.name, dock = TOP, margin = { 0, 0, 0, 16 }, right = function(h)
            NRUI.Badge2(h, { text = "Level " .. u.level .. " / " .. u.max, dock = RIGHT, margin = { 0, 4, 0, 3 } })
        end })
        NRUI.Text(card, { text = u.desc .. " per level.", color = "textDim", dock = TOP, wrap = true })
        pips(card, u.level, u.max)
        NRUI.KV(card, { dock = TOP, margin = { 0, 12, 0, 0 }, rows = {
            { "Now", u.level > 0 and effect(u.key, u.per, u.level) or "Nothing yet" },
            { "Next level", u.price and effect(u.key, u.per, u.level + 1) or { "Maxed", "good" } },
        } })
        local bar = NRUI.Blank(card)
        bar:Dock(TOP) bar:SetTall(S(36)) bar:DockMargin(0, S(12), 0, 0)
        NRUI.Btn(bar, { text = u.price and ("Buy level " .. (u.level + 1) .. " · " .. NRACK.Fmt.money(u.price)) or "Top level reached", kind = u.price and "primary" or nil,
            disabled = not u.price, dock = LEFT, onClick = function()
                NRUI.Confirm({ title = "Buy " .. u.name .. " level " .. (u.level + 1) .. "?", confirmText = "Buy for " .. NRACK.Fmt.money(u.price),
                    message = effect(u.key, u.per, u.level + 1) .. " on this rack. Upgrades stay with the rack, also when you stow it.",
                    onConfirm = function() ctx.send("buyUpgrade", { key = u.key }) end })
            end })
    end
end })
