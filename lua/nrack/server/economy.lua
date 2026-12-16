-- Economy: offers, contracts, pay, bills, breaker. The functions in NRACK.Econ take plain tables so tests/runtime_test.lua can run them anywhere.
NRACK = NRACK or {}
local Econ = {}
NRACK.Econ = Econ
local H = NRACK.SimHelpers

Econ.TYPES = {
    { type = "Web hosting", cores = { 1, 6 }, ram = { 2, 24 }, gu = { 0, 0 }, tb = { 1, 2 }, up = { 5, 150 }, nas = { 0, 0 }, len = { 30, 90 }, target = { 95, 99 }, rep = 0, names = { "Forum", "Blog", "Shop", "Wiki", "Paste" } },
    { type = "Game server", cores = { 4, 16 }, ram = { 16, 64 }, gu = { 0, 0 }, tb = { 1, 2 }, up = { 40, 300 }, nas = { 0, 0 }, len = { 45, 120 }, target = { 97, 99 }, rep = 0, names = { "SMP", "Hosting", "Arena", "Realms" } },
    { type = "Video streaming", cores = { 4, 8 }, ram = { 16, 32 }, gu = { 0, 0 }, tb = { 2, 4 }, up = { 300, 800 }, nas = { 0, 0 }, len = { 60, 120 }, target = { 98, 99 }, rep = 1, names = { "Video", "TV", "Live" } },
    { type = "Backup storage", cores = { 2, 4 }, ram = { 8, 16 }, gu = { 0, 0 }, tb = { 20, 100 }, up = { 60, 150 }, nas = { 150, 400 }, len = { 90, 200 }, target = { 99, 99 }, rep = 1, names = { "Backup", "Records", "Archive" } },
    { type = "Rendering", cores = { 16, 48 }, ram = { 64, 256 }, gu = { 4, 8 }, tb = { 4, 8 }, up = { 20, 60 }, nas = { 300, 950 }, len = { 60, 150 }, target = { 96, 98 }, rep = 2, names = { "Studios", "Animation", "VFX" } },
    { type = "AI training", cores = { 32, 64 }, ram = { 256, 512 }, gu = { 12, 24 }, tb = { 8, 8 }, up = { 30, 60 }, nas = { 1000, 2000 }, len = { 120, 180 }, target = { 97, 97 }, rep = 3, names = { "AI", "Labs", "Neural" } },
}
Econ.PREFIX = { "Pixel", "Maple", "Drift", "North", "Lumen", "Raid", "Corner", "Vault", "Atlas", "Copper", "Harbor", "Quill", "Nimbus", "Ember", "Orbit", "Juniper" }
Econ.OFFER_LIFE = 600   -- seconds an offer stays on the board
Econ.TICK = 5

-- Contracts a rack can run at once: reputation is how a rack grows (tools/balance.py reads this line).
function Econ.MaxContracts(rep) return 3 + 2 * (rep or 0) end
-- Slots including upgrades and VIP (nr.perks, set by runtime Snapshot from shared/perks.lua).
function Econ.Slots(nr) return Econ.MaxContracts(nr.rep) + (nr.perks and nr.perks.slots or 0) end
local function perk(nr, k, d) return nr.perks and nr.perks[k] or d end

local function log(nr, kind, text)
    nr.log[#nr.log + 1] = { t = os.date("%H:%M"), kind = kind, text = text }
    if #nr.log > 50 then table.remove(nr.log, 1) end
end
Econ.Log = log

-- Reputation tiers: every 3 finished contracts (repXP) move a rack up one.
Econ.TIERS = { [0] = "Hobbyist", "Host", "Provider", "Carrier", "Datacentre", "Hyperscaler" }
Econ.XP_PER_LEVEL = 3
function Econ.TierInfo(rep, xp)
    rep = rep or 0
    local function unlocks(r)
        local types = {}
        for _, t in ipairs(Econ.TYPES) do if t.rep == r then types[#types + 1] = t.type end end
        return types
    end
    local nxt = Econ.TIERS[rep + 1]
    return { name = Econ.TIERS[rep] or "Hyperscaler", rep = rep, xp = xp or 0, xpNeed = Econ.XP_PER_LEVEL, slots = Econ.MaxContracts(rep),
        payBonus = math.Round(Econ.PAY.repBonus * rep * 100),
        next = nxt and { name = nxt, slots = Econ.MaxContracts(rep + 1), payBonus = math.Round(Econ.PAY.repBonus * (rep + 1) * 100), types = unlocks(rep + 1) } or nil }
end

local function payMul() return NRACK.GetConfig("PayMultiplier") or 1 end

-- Finishing on time pays CompletionBonus minutes of pay, scaled 50-100% by how far uptime beat the target.
function Econ.CompletionBonus(c)
    local q = math.Clamp((c.uptime - c.target) / math.max(100 - c.target, 0.5), 0, 1)
    return math.Round((NRACK.GetConfig("CompletionBonus") or 10) * c.pay * (0.5 + 0.5 * q) * payMul())
end
function Econ.Penalty(c) return math.Round((NRACK.GetConfig("FailPenalty") or 5) * c.pay * payMul()) end

-- Demand spike: can the rack carry spike.mul x the contract's traffic of one kind on top of everything else?
-- shortcut: two spikes on the same link each see the full headroom; only one spike runs per rack, so fine.
function Econ.SpikeCarried(c, R)
    local s = c.spike
    if c.state ~= "ok" then return false end
    for _, f in ipairs(c.flows or {}) do
        if f.to == s.to then
            if not f.path then return false end
            local extra = f.need * (s.mul - 1)
            for _, k in ipairs(f.path) do
                local L = R.links[k]
                if not L or L.cap - L.used < extra then return false end
            end
        end
    end
    return true
end
function Econ.SpikeBonus(c) return math.Round((c.spike.payMul - 1) * c.pay * c.spike.minutes * payMul()) end

-- Disks and power supplies wear while their server runs; a part at 100% fails and takes the server down.
Econ.LIFE_H = { disk = 8, psu = 12 }   -- hours of running at WearRate 1
function Econ.Wear(nr, state, dt)
    local rate = NRACK.GetConfig("WearRate") or 1
    nr.wear, nr.failed, nr.restarting = nr.wear or {}, nr.failed or {}, nr.restarting or {}
    if rate <= 0 then return end
    for _, d in ipairs(state.devs or {}) do
        if d.parts and not nr.failed[d.id] and H.running(state, d) then
            local w = nr.wear[d.id] or {}
            nr.wear[d.id] = w
            for t, life in pairs(Econ.LIFE_H) do
                -- shortcut: wear is kept per slot index, so a rebuild that reorders parts carries wear over; fine for a mild mechanic
                local list = d.parts[t] or {}
                w[t] = w[t] or {}
                for i = #w[t], #list + 1, -1 do w[t][i] = nil end
                for i = 1, #list do
                    w[t][i] = (w[t][i] or 0) + dt / (life * 3600) * rate
                    if w[t][i] >= 1 and not nr.failed[d.id] then
                        nr.failed[d.id] = { type = t, index = i, key = list[i] }
                        local name = d.name or NRACK.Defs[d.def].name
                        log(nr, "bad", name .. ": " .. NRACK.Part(t, list[i]).name .. " failed. Replace it on the dashboard to restart the server")
                    end
                end
            end
        end
    end
    for id in pairs(nr.failed) do nr.restarting[id] = math.huge end
end

local seq = 0
local function id(prefix) seq = seq + 1 return prefix .. seq end

-- $ per minute a contract pays: scale x (weighted size ^ exp) x (1 + repBonus x reputation). Size weights: per core, GB RAM,
-- GPU power, TB, Mbps upload, Mbps NAS traffic. exp below 1 keeps small contracts worth taking: a rack grows by contract
-- slots (reputation) more than by contract size. tools/balance.py reads this table, so keep it one line per key.
Econ.PAY = {
    cores = 1.2,
    ram = 0.08,
    gu = 12,
    tb = 0.25,
    up = 0.06,
    nas = 0.03,
    scale = 200,
    exp = 0.25,
    repBonus = 0.08,
    min = 3,
}
function Econ.Pay(o, rep)
    local P = Econ.PAY
    local base = o.cores * P.cores + o.ram * P.ram + o.gu * P.gu + o.tb * P.tb + o.up * P.up + o.nas * P.nas
    return math.max(P.min, math.Round(P.scale * base ^ P.exp * (1 + P.repBonus * (rep or 0))))
end

-- One random offer. rnd(a, b) defaults to math.random; tests pass a fixed one.
-- maxRep: highest contract tier to draw from (default rep + 1, so one locked tier shows what is coming)
function Econ.MakeOffer(rep, now, rnd, maxRep)
    rnd = rnd or math.random
    local pool = {}
    for _, t in ipairs(Econ.TYPES) do if t.rep <= (maxRep or rep + 1) then pool[#pool + 1] = t end end
    local t = pool[rnd(1, #pool)]
    local function r(range) return range[1] == range[2] and range[1] or rnd(range[1], range[2]) end
    local o = { id = id("o"), who = Econ.PREFIX[rnd(1, #Econ.PREFIX)] .. " " .. t.names[rnd(1, #t.names)], type = t.type,
        cores = r(t.cores), ram = r(t.ram), gu = r(t.gu), tb = r(t.tb), up = r(t.up), nas = r(t.nas),
        target = r(t.target), len = r(t.len), expires = (now or 0) + Econ.OFFER_LIFE }
    o.up = math.Round(o.up / 10) * 10
    o.nas = math.Round(o.nas / 50) * 50
    if t.rep > rep then o.lockRep = t.rep end
    o.pay = Econ.Pay(o, rep)
    return o
end

-- Keep 3 to 6 offers, dropping expired ones. With freeUp (spare internet upload, Mbps), at least one open offer fits it,
-- so a fresh rack on a slow line always has something it can be paid for.
function Econ.RefreshOffers(nr, now, rnd, freeUp)
    rnd = rnd or math.random
    for i = #nr.offers, 1, -1 do if nr.offers[i].expires <= now then table.remove(nr.offers, i) end end
    local want = 3 + math.min(3, nr.rep) + perk(nr, "offers", 0)
    while #nr.offers < want do nr.offers[#nr.offers + 1] = Econ.MakeOffer(nr.rep, now + rnd(0, 120), rnd) end
    -- never a dead end: at least two offers the rack's current reputation can take
    local openCount = 0
    for _, o in ipairs(nr.offers) do if not o.lockRep then openCount = openCount + 1 end end
    for i = #nr.offers, 1, -1 do
        if openCount >= 2 then break end
        if nr.offers[i].lockRep then nr.offers[i] = Econ.MakeOffer(nr.rep, now + rnd(0, 120), rnd, nr.rep) openCount = openCount + 1 end
    end
    if not freeUp or freeUp < 10 then return end
    local open
    for _, o in ipairs(nr.offers) do
        if not o.lockRep then
            if o.up <= freeUp then return end
            open = open or o
        end
    end
    if not open then return end
    -- scale the first open offer down to the spare upload; pay follows its new size
    open.up = math.max(10, math.floor(freeUp * 0.8 / 10) * 10)
    open.nas = math.min(open.nas, open.up * 2)
    open.pay = Econ.Pay(open, nr.rep)
end

-- Why contract c cannot run on server d of state, or nil. ignoreId leaves one contract out (when moving it).
function Econ.FitProblem(state, d, c, ignoreId)
    if not d or NRACK.Defs[d.def].kind ~= "server" then return "Pick a server." end
    local max = state.rep and Econ.MaxContracts(state.rep) + (state.extraSlots or 0)
    if not ignoreId and max and #state.contracts >= max then
        return "This rack runs at most " .. max .. " contracts at once. Finish one first, or buy more slots on the Upgrades page."
    end
    local cap, used = H.capacity(state, d), { cpu = 0, ram = 0, gpu = 0, disk = 0 }
    for _, x in ipairs(state.contracts) do
        if x.server == d.id and x.id ~= ignoreId then used.cpu = used.cpu + x.cores used.ram = used.ram + x.ram used.gpu = used.gpu + x.gu used.disk = used.disk + x.tb end
    end
    local function short(need, have, have0, unit) return need > have - have0 and string.format("Needs %d %s, %s has %d free", need, unit, d.name or NRACK.Defs[d.def].name, have - have0) end
    return short(c.cores, cap.cpu, used.cpu, "cores") or short(c.ram, cap.ram, used.ram, "GB RAM")
        or short(c.gu, cap.gpu, used.gpu, "GPU power") or short(c.tb, cap.disk, used.disk, "TB") or nil
end

-- Validate a server build sent by a client. Returns clean parts or nil, why.
function Econ.CleanBuild(defKey, parts, mode)
    local slots = NRACK.Defs[defKey] and NRACK.Defs[defKey].slots
    if not slots or type(parts) ~= "table" then return nil, "Not a server." end
    if mode ~= "combined" and mode ~= "redundant" then return nil, "Bad power supply mode." end
    local out = {}
    for t, max in pairs(slots) do
        local list = parts[t] or {}
        if type(list) ~= "table" or #list > max then return nil, "Too many parts in " .. t .. "." end
        out[t] = {}
        for i, k in ipairs(list) do
            if type(k) ~= "string" or not (NRACK.Parts[t] and NRACK.Parts[t].items[k]) then return nil, "Unknown part." end
            out[t][i] = k
        end
    end
    for t in pairs(parts) do if not slots[t] then return nil, "This server has no " .. tostring(t) .. " slots." end end
    return out
end

-- Price of going from old to new parts, using spare parts first. Returns cost and the spare table afterwards.
function Econ.BuildCost(old, new, spare)
    local after, cost = table.Copy(spare or {}), 0
    for t in pairs(new) do
        local have = {}
        for _, k in ipairs(old[t] or {}) do have[k] = (have[k] or 0) + 1 end
        for _, k in ipairs(new[t]) do
            if (have[k] or 0) > 0 then have[k] = have[k] - 1
            else
                after[t] = after[t] or {}
                if (after[t][k] or 0) > 0 then after[t][k] = after[t][k] - 1 else cost = cost + (NRACK.Price(k) or NRACK.Part(t, k).price) end
            end
        end
        for k, n in pairs(have) do
            if n > 0 then after[t] = after[t] or {} after[t][k] = (after[t][k] or 0) + n end
        end
    end
    return cost, after
end

-- Bills since the last one: internet per WAN (plan bill is per 5 minutes) and electricity from the kWh counter.
function Econ.Bills(nr, state, seconds, kwhPrice)
    local keep = 1 - perk(nr, "bills", 0) -- Bulk deals upgrade and VIP discount
    local b = { wans = {}, power = math.Round((nr.kwh or 0) * kwhPrice * keep), total = 0 }
    for _, e in ipairs(state.ext) do
        local plan = NRACK.Plans[state.plans[e.id]]
        if plan then b.wans[e.id] = math.Round(plan.bill * seconds / 300 * keep) b.total = b.total + b.wans[e.id] end
    end
    b.total = b.total + b.power
    return b
end


-- Money through DarkRP; without DarkRP everything is free.
function Econ.CanAfford(ply, n) return n <= 0 or not ply.canAfford or ply:canAfford(n) end
function Econ.Charge(ply, n) if n > 0 and ply.addMoney then ply:addMoney(-n) end end
function Econ.Give(ply, n) if n > 0 and ply.addMoney then ply:addMoney(n) end end

-- Unpaid bills switch things off: an unpaid WAN goes down, unpaid power trips the breaker.
function Econ.Settle(owner, nr, bills)
    nr.unpaid = nr.unpaid or {}
    local paid = 0
    local function try(key, amount, onFail)
        amount = amount + (nr.unpaid[key] or 0)
        if amount <= 0 then return end
        if Econ.CanAfford(owner, amount) then Econ.Charge(owner, amount) paid = paid + amount nr.unpaid[key] = nil
        else nr.unpaid[key] = amount onFail() end
    end
    try("power", bills.power, function() nr.breaker = true log(nr, "bad", "Power bill unpaid (" .. NRACK.Fmt.money(nr.unpaid.power) .. "): the breaker is off until you pay") end)
    for ext, amount in pairs(bills.wans) do
        try(ext, amount, function() nr.wanDown[ext] = "unpaid" log(nr, "bad", "Internet bill unpaid: that line is cut off until you pay") end)
    end
    nr.kwh = 0
    return paid
end

-- One economy step for a rack whose owner is online. state/R come from the runtime's latest evaluation.
local function notify(owner, kind, title, body)
    if SERVER and NRACK.Toast and isentity(owner) and IsValid(owner) then NRACK.Toast(owner, kind, title, body) end
end

function Econ.EndContract(rack, nr, c, reason, owner)
    if reason == "done" then
        local bonus = Econ.CompletionBonus(c)
        nr.uncollected = nr.uncollected + bonus
        nr.repXP = (nr.repXP or 0) + 1
        log(nr, "good", "Contract finished: " .. c.who .. " (+" .. NRACK.Fmt.money(bonus) .. " bonus for " .. string.format("%.1f", c.uptime) .. "% uptime)")
        notify(owner, "success", c.who .. " finished", "Completion bonus " .. NRACK.Fmt.money(bonus) .. " added to uncollected.")
        if nr.repXP >= Econ.XP_PER_LEVEL and nr.rep < 5 then
            nr.rep, nr.repXP = nr.rep + 1, 0
            local tier = Econ.TierInfo(nr.rep)
            log(nr, "good", "Reputation up: " .. tier.name .. " (" .. tier.slots .. " contract slots)")
            notify(owner, "success", "You are now a " .. tier.name, tier.slots .. " contract slots and +" .. tier.payBonus .. "% pay on new offers.")
        end
    else
        local pen = math.min(Econ.Penalty(c), math.floor(nr.uncollected))
        nr.uncollected = nr.uncollected - pen
        if reason == "uptime" then nr.rep, nr.repXP = math.max(0, nr.rep - 1), 0 end
        local why = reason == "uptime" and ("uptime fell below " .. c.target .. "%") or "cancelled"
        log(nr, "bad", c.who .. " left: " .. why .. " (-" .. NRACK.Fmt.money(pen) .. " penalty)")
        notify(owner, "error", c.who .. " left", "Reason: " .. why .. ". Penalty " .. NRACK.Fmt.money(pen) .. ", reputation down.")
    end
    -- a chime for a finished contract, a low buzz for one that left (Econ.EndContract also runs in tests without a rack)
    if IsValid(rack) and rack.EmitSound then rack:EmitSound(reason == "done" and "garrysmod/content_downloaded.wav" or "buttons/button10.wav", 65, 100) end
    hook.Run("NRACK.ContractEnded", rack, c, reason)
end

-- Reputation belongs to the player, not the rack (saved in PData), so it survives a rack being picked up, destroyed,
-- sold or replaced, and every rack of a player shares it. Pull before changing nr.rep, push after.
local function repOf(ply)
    if not ply.nrRep then
        local r, x = tostring(ply:GetPData("nrack_rep", "")):match("^(%d+):(%d+)$")
        ply.nrRep = r and { rep = tonumber(r), xp = tonumber(x) } or { fresh = true }
    end
    return ply.nrRep
end
local function realPlayer(ply) return IsValid(ply) and ply.GetPData and not ply:IsBot() end
function Econ.PushRep(nr, ply)
    if not realPlayer(ply) then return end
    local p = repOf(ply)
    if p.fresh or p.rep ~= nr.rep or p.xp ~= (nr.repXP or 0) then
        p.fresh, p.rep, p.xp = nil, nr.rep, nr.repXP or 0
        ply:SetPData("nrack_rep", p.rep .. ":" .. p.xp)
    end
end
function Econ.PullRep(nr, ply)
    if not realPlayer(ply) then return end
    local p = repOf(ply)
    if p.fresh then return Econ.PushRep(nr, ply) end -- first rack seen for this player: its reputation becomes theirs
    nr.rep, nr.repXP = p.rep, p.xp
end

function Econ.Tick(rack, nr, state, R, owner, now, rnd)
    rnd = rnd or math.random
    local dt = Econ.TICK
    local net = R.links and R.links.net
    Econ.RefreshOffers(nr, now, nil, net and math.max(0, net.cap - net.load) or nil)
    nr.kwh = (nr.kwh or 0) + R.total / 1000 * dt / 3600

    -- breaker: 10 seconds over the feed limit
    if not nr.breaker and R.total > R.feedW then
        nr.over = nr.over + dt
        if nr.over >= 10 then nr.breaker = true nr.over = 0 log(nr, "bad", "Breaker tripped: draw went over the " .. nr.feed .. " A feed limit") end
    else
        nr.over = 0
    end

    -- contracts: pay, uptime, time left, completion
    local failBelow = NRACK.GetConfig("UptimeFailBelow") or 0
    if #nr.contracts > 0 then nr.hadContract = true end
    nr.uncollected = nr.uncollected + H.income(state) * payMul() * perk(nr, "pay", 1) * dt / 60
    for i = #nr.contracts, 1, -1 do
        local c = nr.contracts[i]
        local st = c.state or "offline"
        c.len0 = c.len0 or c.left
        c.uptime = math.Clamp(c.uptime + (st == "ok" and 0.02 or -0.15), 0, 100)
        c.left = c.left - dt / 60
        if c.uptime < c.target - failBelow then
            table.remove(nr.contracts, i)
            Econ.EndContract(rack, nr, c, "uptime", owner)
        elseif c.left <= 0 then
            table.remove(nr.contracts, i)
            Econ.EndContract(rack, nr, c, "done", owner)
        end
    end

    -- demand spikes: one at a time per rack
    local spiking
    for _, c in ipairs(nr.contracts) do
        local s = c.spike
        if s then
            if not Econ.SpikeCarried(c, R) then s.ok = false end
            if now >= s.ends then
                c.spike = nil
                if s.ok then
                    local bonus = Econ.SpikeBonus({ pay = c.pay, spike = s })
                    nr.uncollected = nr.uncollected + bonus
                    log(nr, "good", c.who .. " demand spike handled: +" .. NRACK.Fmt.money(bonus))
                    notify(owner, "success", "Spike handled", c.who .. " paid " .. NRACK.Fmt.money(bonus) .. " extra.")
                else
                    log(nr, "warn", c.who .. " demand spike missed: not enough headroom")
                end
            else
                spiking = true
            end
        end
    end
    if not spiking then
        local chance = NRACK.GetConfig("SpikeChance") or 0.001
        for _, c in ipairs(nr.contracts) do
            if c.state == "ok" and rnd() < chance then
                local to = (c.nas > 0 and (c.up <= 0 or rnd() < 0.5)) and "nas" or "net"
                local minutes = 3 + math.floor(rnd() * 3)
                c.spike = { to = to, mul = 2, payMul = NRACK.GetConfig("SpikePayMultiplier") or 3, minutes = minutes, ends = now + minutes * 60, ok = true }
                log(nr, "warn", c.who .. " needs 2x " .. (to == "nas" and "NAS traffic" or "upload") .. " for " .. minutes .. " min")
                notify(owner, "info", "Demand spike: " .. c.who, "Carry 2x " .. (to == "nas" and "NAS traffic" or "upload") .. " for " .. minutes .. " min to earn " .. NRACK.Fmt.money(Econ.SpikeBonus(c)) .. ".")
                break
            end
        end
    end

    Econ.Wear(nr, state, dt)

    -- bills: nothing until the rack's first contract, so learning the ropes costs nothing
    local interval = NRACK.GetConfig("BillInterval") or 300
    if not nr.hadContract and NRACK.GetConfig("BillGrace") ~= false then
        nr.billIn, nr.kwh = interval, 0
        return
    end
    nr.billIn = (nr.billIn or interval) - dt
    if nr.billIn <= 0 then
        nr.billIn = interval
        local bills = Econ.Bills(nr, state, interval, NRACK.GetConfig("KWhPrice") or NRACK.KWH)
        local paid = Econ.Settle(owner, nr, bills)
        log(nr, "warn", "Bills paid: " .. NRACK.Fmt.money(paid) .. (next(nr.unpaid) and " (some unpaid)" or ""))
        hook.Run("NRACK.Billed", rack, bills)
    end
end

-- Upgrade advisor: what holds this rack back right now, and roughly what the cheapest fix is worth per hour.
local function devName(state, id) local d = H.dev(state, id) return d and (d.name or NRACK.Defs[d.def].name) or "?" end
local function nextPlan(state, R)
    local best
    for _, w in ipairs(R.wans or {}) do
        if NRACK.Defs[w.e.def] and NRACK.Defs[w.e.def].kind == "wall" and w.c then
            local cur = NRACK.Plans[state.plans[w.e.id]]
            for k, p in SortedPairsByMemberValue(NRACK.Plans, "up") do
                if not p.wireless and p.up > (cur and cur.up or 0) then
                    if not best or p.up < best.plan.up then best = { key = k, plan = p, extra = (p.bill - (cur and cur.bill or 0)) * 12 } end
                    break
                end
            end
        end
    end
    return best
end

function Econ.Advise(state, R, nr)
    local out, pm = {}, payMul()
    local function add(a) out[#out + 1] = a end
    local servers = 0
    for _, d in ipairs(state.devs or {}) do if NRACK.Defs[d.def].kind == "server" then servers = servers + 1 end end

    -- slow contracts: by bottleneck
    local byNeck = {}
    for _, c in ipairs(nr.contracts) do
        if c.state == "slow" then for _, f in ipairs(c.flows or {}) do if f.neck then byNeck[f.neck] = (byNeck[f.neck] or 0) + c.pay end end end
    end
    for k, pay in pairs(byNeck) do
        if k == "net" then
            local np = nextPlan(state, R)
            add({ kind = "upload", title = "Internet upload is the limit", gain = pay * 60 * pm - (np and np.extra or 0), page = "internet",
                body = "Slow contracts are not paying " .. NRACK.Fmt.money(pay * 60 * pm) .. "/h." .. (np and (" " .. np.plan.name .. " gives " .. NRACK.Fmt.mbps(np.plan.up) .. " up for " .. NRACK.Fmt.money(np.extra) .. "/h more in bills.") or " Add a second line or use load balancing.") })
        elseif R.links[k] then
            local L = R.links[k]
            add({ kind = "link", title = "A link is full", gain = pay * 60 * pm, page = "ports", sel = L.a,
                body = devName(state, L.a) .. " ↔ " .. devName(state, L.b) .. " carries " .. NRACK.Fmt.mbps(L.cap) .. ". A second cable between them adds the same again; costs " .. NRACK.Fmt.money(NRACK.Cables.cat6a.price) .. "." })
        end
    end

    -- power
    if R.feedW and R.total > R.feedW * 0.9 then
        local nextFeed = nr.feed == 10 and 16 or nr.feed == 16 and 32 or nil
        add({ kind = "power", title = "Power feed nearly full", gain = H.income(state) * 60 * pm * 0.5, page = "power",
            body = NRACK.Fmt.w(R.total) .. " of " .. NRACK.Fmt.w(R.feedW) .. ". Going over for 10 s trips the breaker and stops every contract." .. (nextFeed and (" A " .. nextFeed .. " A feed costs " .. NRACK.Fmt.money(NRACK.Feeds[nextFeed][2]) .. ".") or "") })
    end

    -- offers the rack cannot take
    if servers == 0 then
        add({ kind = "server", title = "No server yet", gain = 0, f4 = true, body = "Buy a Compact server in F4, carry it into the rack and fit a CPU and power supply." })
    else
        local netLeft = (R.links.net and (R.links.net.cap - R.links.net.load)) or 0
        local best
        for _, o in ipairs(nr.offers) do
            if not o.lockRep or o.lockRep <= nr.rep then
                local why
                if #nr.contracts >= Econ.Slots(nr) then why = "slots"
                elseif o.up > netLeft then why = "upload"
                else
                    local fitsAny, need = false, nil
                    for _, d in ipairs(state.devs) do
                        if NRACK.Defs[d.def].kind == "server" and H.running(state, d) then
                            local p = Econ.FitProblem(state, d, o)
                            if not p then fitsAny = true break end
                            need = need or p
                        end
                    end
                    if not fitsAny then why = need or "no running server" end
                end
                if why and (not best or o.pay > best.o.pay) then best = { o = o, why = why } end
            end
        end
        if best then
            local o, gain = best.o, best.o.pay * 60 * pm
            if best.why == "slots" then
                local tier = Econ.TierInfo(nr.rep, nr.repXP)
                add({ kind = "slots", title = "Contract slots are full", gain = gain, page = "contracts",
                    body = tier.name .. " allows " .. tier.slots .. " contracts." .. (tier.next and (" Finish " .. (tier.xpNeed - tier.xp) .. " more to become a " .. tier.next.name .. " (" .. tier.next.slots .. " slots).") or "") })
            elseif best.why == "upload" then
                local np = nextPlan(state, R)
                add({ kind = "upload", title = o.who .. " needs more upload", gain = gain - (np and np.extra or 0), page = "internet",
                    body = "It pays " .. NRACK.Fmt.money(o.pay) .. "/min but needs " .. NRACK.Fmt.mbps(o.up) .. " up; you have " .. NRACK.Fmt.mbps(math.max(0, netLeft)) .. " free." .. (np and (" " .. np.plan.name .. " fixes it.") or "") })
            else
                add({ kind = "parts", title = "No server can take " .. o.who, gain = gain, page = "servers",
                    body = best.why .. ". It pays " .. NRACK.Fmt.money(o.pay) .. "/min: fit more parts or add a server." })
            end
        end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    while #out > 2 do out[#out] = nil end
    for _, a in ipairs(out) do a.gain = math.max(0, math.Round(a.gain)) end
    return out
end

-- Cancelling (actions.lua) costs the same penalty as failing; reputation is handled there.
hook.Add("NRACK.ContractEnded", "nrack_cancel_penalty", function(rack, c, reason)
    if reason ~= "cancelled" or not rack.nr then return end
    local pen = math.min(Econ.Penalty(c), math.floor(rack.nr.uncollected))
    rack.nr.uncollected = rack.nr.uncollected - pen
    if pen > 0 then log(rack.nr, "bad", "Cancellation penalty for " .. c.who .. ": -" .. NRACK.Fmt.money(pen)) end
end)
