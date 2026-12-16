-- Runtime: per-rack data, snapshots for the simulation, the 5-second tick and the state/LED messages (RUNTIME_API.md 1-2).
NRACK = NRACK or {}
NRACK.TICK = 5
local H, Econ = NRACK.SimHelpers, NRACK.Econ

util.AddNetworkString("nrack_open")
util.AddNetworkString("nrack_state")
util.AddNetworkString("nrack_leds")
util.AddNetworkString("nrack_toast")

function NRACK.RackData(rack)
    if not rack.nr then
        rack.nr = { contracts = {}, offers = {}, rep = 0, repXP = 0, uncollected = 0, plans = {}, wanMode = "failover", scan = true, feed = 10,
            breaker = false, over = 0, wanDown = {}, prio = {}, firmware = {}, log = {}, miner = nil, minerOn = nil, restarting = {},
            spare = {}, shed = {}, unpaid = {}, kwh = 0, hist = { up = {}, nas = {}, pw = {} }, subs = {}, stp = {} }
    end
    rack.nr.stp = rack.nr.stp or {} -- racks created before STP existed
    return rack.nr
end

function NRACK.RackOwner(rack)
    local o = rack.CPPIGetOwner and rack:CPPIGetOwner()
    if not IsValid(o) and rack.Getowning_ent then o = rack:Getowning_ent() end
    if not IsValid(o) and rack.GetCreator then o = rack:GetCreator() end -- plain sandbox: whoever spawned it
    return IsValid(o) and o:IsPlayer() and o or nil
end

local function eid(e) return tostring(e:EntIndex()) end
local EXT = { nrack_wallport = "wall", nrack_antenna = "ant", nrack_fiberpoint = "fiber" }
local DEFAULT_PLAN = { wall = "cable", ant = "g5", fiber = "fibre" }

-- Racks joined to this one by cables, the rack itself first. They share one network (routing, bandwidth, gateway).
function NRACK.RackGroup(rack)
    local racks, seen, i = { rack }, { [rack] = true }, 1
    while racks[i] do
        local set = {}
        for _, e in pairs(racks[i]:Devices()) do set[e] = true end
        for _, c in ipairs(NRACK.CableList) do
            local other = set[c.a] and c.b or set[c.b] and c.a
            local r2 = IsValid(other) and other.GetRack and other:GetRack()
            if IsValid(r2) and not seen[r2] then seen[r2] = true racks[#racks + 1] = r2 end
        end
        i = i + 1
    end
    return racks
end

-- One or more racks as plain tables shaped like design/app.js S. Also returns the real cable for each snapshot cable.
-- racks defaults to { rack }. With several racks: devices carry their rack's EntIndex in d.rack, each rack's breaker
-- switches its own devices off (restarting), and wanMode/scan/feed come from racks[1] (the caller puts the gateway rack first).
function NRACK.Snapshot(rack, racks)
    racks = racks or { rack }
    local now, many = CurTime(), #racks > 1
    local ents_, devs, ext, contracts, plans, wanDown, restarting = {}, {}, {}, {}, {}, {}, {}
    local entNr, antSignal, minerNr = {}, nil, nil
    for _, r in ipairs(racks) do
        local nr = NRACK.RackData(r)
        for u, e in SortedPairs(r:Devices(), true) do
            local id = eid(e)
            ents_[e], entNr[e] = id, nr
            nr.firmware[id] = nr.firmware[id] or { ver = "1.0.0", latest = "1.0.0", since = 0 }
            devs[#devs + 1] = { id = id, ent = e:EntIndex(), rack = r:EntIndex(), def = e:GetDef(), u = u, name = e:GetLabel() ~= "" and e:GetLabel() or nil,
                parts = e.parts, wans = e:GetWans() ~= "" and e:GetWans() or nil, psuMode = e.psuMode, prio = nr.prio[id] or "normal", stp = nr.stp[id], hp = e:GetNW2Int("nrHP", -1) }   -- stp: false = turned off; nil = default (on if managed)
            if many and nr.breaker then restarting[id] = true end
        end
        for _, c in ipairs(nr.contracts) do contracts[#contracts + 1] = c end
        for k, v in pairs(nr.plans) do plans[k] = v end
        for k, v in pairs(nr.wanDown) do wanDown[k] = v end
        for id, untilT in pairs(nr.restarting) do if untilT > now then restarting[id] = true else nr.restarting[id] = nil end end
        for id in pairs(nr.shed) do restarting[id] = true end
        if nr.miner and not minerNr then minerNr = nr end
    end
    for _, c in ipairs(NRACK.CableList) do
        for _, pair in ipairs({ { c.a, c.b }, { c.b, c.a } }) do
            local here, other = pair[1], pair[2]
            if ents_[here] and IsValid(other) and EXT[other:GetClass()] and not ents_[other] then
                local id, kind, nr = eid(other), EXT[other:GetClass()], entNr[here]
                ents_[other] = id
                ext[#ext + 1] = { id = id, ent = other:EntIndex(), def = kind }
                nr.plans[id] = nr.plans[id] or DEFAULT_PLAN[kind]   -- the rack it plugs into pays its bill
                plans[id] = nr.plans[id]
                if kind == "ant" then antSignal = math.max(antSignal or 0, (NRACK.AntennaSignal(other))) end  -- shared/signal.lua
            end
        end
    end
    local cables, real = {}, {}
    for _, c in ipairs(NRACK.CableList) do
        if ents_[c.a] and ents_[c.b] then
            cables[#cables + 1] = { a = { ents_[c.a], c.ap }, b = { ents_[c.b], c.bp }, type = c.t }
            real[#cables] = c
        end
    end
    local main = NRACK.RackData(racks[1])
    -- upgrades and the owner's VIP tier (shared/perks.lua): contract slots, pay, offers, bills
    for _, r in ipairs(racks) do local n = NRACK.RackData(r) n.perks = NRACK.RackPerks(n, NRACK.RackOwner(r)) end
    -- shortcut: in a group only the first rack with a miner counts (the sim models one miner); fine until several hacked racks get linked
    local state = { devs = devs, ext = ext, cables = cables, contracts = contracts, plans = plans, wanDown = wanDown,
        wanMode = main.wanMode, signal = antSignal or 1, scan = main.scan, feed = main.feed, breaker = not many and main.breaker,
        miner = minerNr and minerNr.miner, minerOn = minerNr and minerNr.minerOn, restarting = restarting, rep = main.rep, extraSlots = main.perks and main.perks.slots or 0 }
    return state, real
end

-- One rack's slice of a group result: its own devices, contracts, WAN lines, power, feed and breaker over the shared network.
function NRACK.RackView(r, state, R, real)
    local rid, nr = r:EntIndex(), NRACK.RackData(r)
    local own, ownSet = {}, {}
    for _, d in ipairs(state.devs) do if d.rack == rid then own[#own + 1] = d ownSet[d.id] = true end end
    local cables, rl, touch = {}, {}, {}
    for i, c in ipairs(state.cables) do
        if ownSet[c.a[1]] or ownSet[c.b[1]] then
            cables[#cables + 1] = c rl[#cables] = real[i]
            touch[c.a[1]] = true touch[c.b[1]] = true
        end
    end
    local ext = {}
    for _, e in ipairs(state.ext) do if touch[e.id] then ext[#ext + 1] = e end end
    local view = setmetatable({ devs = own, ext = ext, cables = cables, contracts = nr.contracts, feed = nr.feed, breaker = nr.breaker,
        miner = nr.miner, minerOn = nr.minerOn, rep = nr.rep }, { __index = state })
    local pw, total, wh, hasUps = {}, 0, 0, false
    for _, x in ipairs(R.pw) do if ownSet[x.d.id] then pw[#pw + 1] = x total = total + x.now end end
    for _, d in ipairs(own) do
        local def = NRACK.Defs[d.def]
        if def.kind == "ups" then hasUps = true end
        wh = wh + (def.wh or 0)
    end
    local Rv = setmetatable({ pw = pw, total = total, feedW = NRACK.Feeds[nr.feed][1], ups = hasUps and wh or 0 }, { __index = R })
    return view, Rv, rl
end

local function hasPdu(state)
    for _, d in ipairs(state.devs) do if NRACK.Defs[d.def].kind == "pdu" and H.running(state, d) then return true end end
end

-- Smart PDU: switch off low, then normal priority devices instead of letting the breaker trip; bring one back when there is room.
-- Returns true when it switched something, so the caller runs the simulation again.
local ORDER = { low = 1, normal = 2 }
local function powerPolicy(nr, state, R)
    if not hasPdu(state) then
        -- PDU removed: everything it switched off comes back
        if not next(nr.shed) then return false end
        for id in pairs(nr.shed) do if not nr.restarting[id] then state.restarting[id] = nil end end
        nr.shed = {}
        return true
    end
    local total, changed = R.total, false
    if total > R.feedW then
        local cands = {}
        for _, x in ipairs(R.pw) do if x.now > 0 and ORDER[x.d.prio] then cands[#cands + 1] = x end end
        table.sort(cands, function(a, b) if ORDER[a.d.prio] ~= ORDER[b.d.prio] then return ORDER[a.d.prio] < ORDER[b.d.prio] end return a.now > b.now end)
        for _, x in ipairs(cands) do
            if total <= R.feedW then break end
            nr.shed[x.d.id] = true state.restarting[x.d.id] = true
            total, changed = total - x.now, true
            Econ.Log(nr, "warn", "Smart PDU switched off " .. (x.d.name or NRACK.Defs[x.d.def].name) .. " to stay under the feed limit")
        end
    elseif next(nr.shed) and total < R.feedW * 0.9 then
        -- bring one back only if it fits even at full load
        local id = next(nr.shed)
        local d = H.dev(state, id)
        if not d or total + H.fullW(state, d) <= R.feedW * 0.95 then
            nr.shed[id] = nil
            if not nr.restarting[id] then state.restarting[id] = nil end
            changed = true
        end
    end
    return changed
end

local function hasGateway(r)
    for _, e in pairs(r:Devices()) do if e:DefT() and e:DefT().kind == "gateway" then return true end end
    return false
end

-- Snapshot + sim + device power for the rack and every rack cabled to it. Economy (doEconomy) runs only for `rack`:
-- each rack gets its own tick slot, so a group is simulated once per member tick but billed once per rack.
function NRACK.Evaluate(rack, doEconomy)
    local racks = NRACK.RackGroup(rack)
    if #racks > 1 then
        table.sort(racks, function(a, b)
            local ga, gb = hasGateway(a), hasGateway(b)
            if ga ~= gb then return ga end
            return a:EntIndex() < b:EntIndex()
        end)
    end
    local state, real = NRACK.Snapshot(racks[1], racks)
    local R = NRACK.Sim(state)
    local changed = false
    for _, r in ipairs(racks) do
        local v, Rv = NRACK.RackView(r, state, R, real)
        if powerPolicy(NRACK.RackData(r), v, Rv) then changed = true end
    end
    if changed then R = NRACK.Sim(state) end

    local nr, owner = NRACK.RackData(rack), NRACK.RackOwner(rack)
    if doEconomy and owner then
        local view, Rv = NRACK.RackView(rack, state, R, real)
        local was = nr.breaker
        Econ.PullRep(nr, owner)
        Econ.Tick(rack, nr, view, Rv, owner, CurTime())
        Econ.PushRep(nr, owner)
        if nr.breaker ~= was then
            if #racks == 1 then state.breaker = nr.breaker
            else for _, d in ipairs(view.devs) do if nr.breaker then state.restarting[d.id] = true elseif not nr.restarting[d.id] and not nr.shed[d.id] then state.restarting[d.id] = nil end end end
            R = NRACK.Sim(state)
            view, Rv = NRACK.RackView(rack, state, R, real)
        end
        local h, nasUsed = nr.hist, 0
        for _, L in pairs(R.links) do if R.nas and (L.a == R.nas.id or L.b == R.nas.id) then nasUsed = nasUsed + L.used end end
        for k, v in pairs({ up = R.links.net and R.links.net.used or 0, nas = nasUsed, pw = Rv.total }) do
            h[k][#h[k] + 1] = v
            if #h[k] > 31 then table.remove(h[k], 1) end
        end
    end
    for _, d in ipairs(state.devs) do
        local e = Entity(d.ent)
        if IsValid(e) then e:SetPowered(H.running(state, d)) end
    end
    local out, outR
    for _, r in ipairs(racks) do
        local v, Rv, rl = NRACK.RackView(r, state, R, real)
        r.nrState, r.nrR, r.nrReal, r.nrNet = v, Rv, rl, state
        if r == rack then out, outR = v, Rv end
        if r == rack then hook.Run("NRACK.Tick", r, NRACK.RackData(r), Rv) end
        NRACK.SendState(r)
        NRACK.SendLeds(r)
    end
    return out, outR
end

-- JSON turns numeric-looking keys into numbers, so maps keyed by entity id go out as arrays or with their ids as values.
local function payload(rack)
    local nr, state, R = rack.nr, rack.nrState, rack.nrR
    local devs = {}
    for i, d in ipairs(state.devs) do devs[i] = { id = d.id, ent = d.ent, def = d.def, u = d.u, name = d.name, hp = d.hp, parts = d.parts, wans = d.wans, psuMode = d.psuMode, prio = d.prio, running = H.running(state, d), problem = H.startProblem(state, d), load = H.cpuLoad(state, d),
        wear = nr.wear and nr.wear[d.id], failed = nr.failed and nr.failed[d.id],
        managed = NRACK.Defs[d.def].stp or false, stp = (NRACK.Defs[d.def].stp and d.stp ~= false) or false } end
    local contracts = {}
    for i, c in ipairs(nr.contracts) do
        local fl = {}
        for j, f in ipairs(c.flows or {}) do fl[j] = { need = f.need, got = f.got, to = f.to, neck = f.neck, neckText = f.neck and H.neckText(rack.nrNet or state, R, f.neck) or nil } end
        contracts[i] = { id = c.id, who = c.who, type = c.type, server = c.server, cores = c.cores, ram = c.ram, gu = c.gu, tb = c.tb, up = c.up, nas = c.nas,
            pay = c.pay, target = c.target, uptime = c.uptime, left = c.left, state = c.state, reason = c.reason, flows = fl,
            len0 = c.len0 or c.left, bonus = Econ.CompletionBonus(c), penalty = Econ.Penalty(c),
            spike = c.spike and { to = c.spike.to, minutes = c.spike.minutes, left = math.max(0, c.spike.ends - CurTime()), ok = c.spike.ok, bonus = Econ.SpikeBonus(c) } or nil }
    end
    local links = {}
    for k, L in pairs(R.links) do links[k] = { k = k, a = L.a, b = L.b, cap = L.cap, used = L.used, load = L.load, n = L.n, blocked = L.blocked, storm = L.storm } end
    -- id-keyed maps travel as lists (JSON would turn entity-index keys into numbers); client/net.lua rebuilds them
    local blockedList, stormList, stpList = {}, {}, {}
    for k in pairs(R.blocked or {}) do blockedList[#blockedList + 1] = k end
    for id in pairs(R.stormDevs or {}) do stormList[#stormList + 1] = id end
    for id, on in pairs(nr.stp) do stpList[#stpList + 1] = { id = id, on = on } end
    local wans = {}
    for i, w in ipairs(R.wans) do
        local active = false
        for _, a in ipairs(R.active) do if a == w then active = true end end
        wans[i] = { n = w.n, ext = w.e.id, def = w.e.def, plan = state.plans[w.e.id], up = w.up, down = w.down, ok = w.ok, used = w.used, gwPort = w.gwPort, c = w.c and w.c.type, active = active, reason = nr.wanDown[w.e.id] }
    end
    local activeList = {}
    for i, w in ipairs(R.active) do activeList[i] = { n = w.n } end
    local pw = {}
    for i, x in ipairs(R.pw) do pw[i] = { id = x.d.id, now = x.now, full = x.full } end
    local plans, prio, firmware, wanDown = {}, {}, {}, {}
    for id, p in pairs(nr.plans) do plans[#plans + 1] = { id = id, plan = p } end
    for id, p in pairs(nr.prio) do prio[#prio + 1] = { id = id, level = p } end
    for id, f in pairs(nr.firmware) do firmware[#firmware + 1] = { id = id, ver = f.ver, latest = f.latest, age = f.ver ~= f.latest and math.floor((CurTime() - f.since) / 600) or 0 } end
    for id, v in pairs(nr.wanDown) do wanDown[#wanDown + 1] = { id = id, reason = v } end
    local unpaid, restList = {}, {}
    for id, v in pairs(state.restarting or {}) do if v then restList[#restList + 1] = tostring(id) end end
    for k, v in pairs(nr.unpaid) do unpaid[#unpaid + 1] = { key = k, amount = v } end
    local b = H.bills(state, R, NRACK.GetConfig("KWhPrice"))
    local perks = nr.perks or { slots = 0, pay = 1, offers = 0, bills = 0 }
    b.internet, b.power = b.internet * (1 - perks.bills), b.power * (1 - perks.bills)
    local tier = Econ.TierInfo(nr.rep, nr.repXP)
    tier.base, tier.slots = tier.slots, tier.slots + perks.slots
    if tier.next then tier.next.slots = tier.next.slots + perks.slots end
    -- the upgrade shop for this rack: level, max, next price (with the owner's VIP discount)
    local owner, shop = NRACK.RackOwner(rack), {}
    local order = { slots = 1, pay = 2, offers = 3, bills = 4 }
    local keys = table.GetKeys(NRACK.UpgradeDefs())
    table.sort(keys, function(a, b) return (order[a] or 9) .. a < (order[b] or 9) .. b end)
    for _, key in ipairs(keys) do
        local u, lv = NRACK.UpgradeDefs()[key], NRACK.UpgradeLevel(nr, key)
        shop[#shop + 1] = { key = key, name = u.name, desc = u.desc, per = u.per, max = u.max or #u.prices, level = lv, price = NRACK.UpgradePrice(key, lv, owner) }
    end
    local vip = NRACK.VipOf(owner)
    return {
        S = { devs = devs, ext = state.ext, cables = state.cables, contracts = contracts, signal = state.signal, rackName = rack:GetRackName(), size = rack:GetSize(), rackHp = rack:GetNW2Int("nrHP", -1) },
        R = { links = links, wans = wans, active = activeList, netCap = R.netCap, route = R.route, gw = R.gw and R.gw.id, nas = R.nas and R.nas.id, pw = pw, total = R.total, feedW = R.feedW, ups = R.ups,
            income = H.income(state) * (NRACK.GetConfig("PayMultiplier") or 1) * perks.pay, bills = b,
            loops = R.loops or {}, blocked = blockedList, storm = R.storm or false, stormDevs = stormList },
        nr = { uncollected = math.floor(nr.uncollected), rep = nr.rep, offers = nr.offers, log = nr.log, hist = nr.hist, wanMode = nr.wanMode, scan = nr.scan, feed = nr.feed,
            breaker = nr.breaker, over = nr.over, plans = plans, prio = prio, firmware = firmware, wanDown = wanDown, spare = nr.spare, unpaid = unpaid,
            billIn = nr.billIn, miners = nr.miners, restarting = restList, minerFound = nr.minerFound, stp = stpList,
            hadContract = nr.hadContract or false, grace = not nr.hadContract and NRACK.GetConfig("BillGrace") ~= false,
            tier = tier, advice = Econ.Advise(state, R, nr), perks = perks, shop = shop, vip = vip and { name = vip.name, contractSlots = vip.contractSlots,
                payMultiplier = vip.payMultiplier, billDiscount = vip.billDiscount, upgradeDiscount = vip.upgradeDiscount, extraRacks = vip.extraRacks, extraDevices = vip.extraDevices } or false },
    }
end

function NRACK.SendState(rack, to)
    local nr = rack.nr
    if not nr or not rack.nrState then return end
    local list = {}
    if to then list[1] = to
    else
        for ply in pairs(nr.subs) do
            if IsValid(ply) and ply:GetPos():DistToSqr(rack:GetPos()) < 400 * 400 then list[#list + 1] = ply else nr.subs[ply] = nil end
        end
    end
    if #list == 0 then return end
    local data = util.Compress(util.TableToJSON(payload(rack)))
    net.Start("nrack_state")
    net.WriteEntity(rack)
    net.WriteUInt(#data, 32)
    net.WriteData(data, #data)
    net.Send(list)
end

-- Port and device lights for players close enough to see them.
function NRACK.SendLeds(rack)
    local state, R, real = rack.nrState, rack.nrR, rack.nrReal
    local maxD = (NRACK.GetConfig("LightDistance") or 600) + 200
    local rf = RecipientFilter()
    for _, p in ipairs(player.GetHumans()) do if p:GetPos():DistToSqr(rack:GetPos()) < maxD * maxD then rf:AddPlayer(p) end end
    if rf:GetCount() == 0 then return end
    net.Start("nrack_leds")
    net.WriteEntity(rack)
    net.WriteUInt(#state.cables, 10)
    for i, c in ipairs(state.cables) do
        local L, rc = R.links[c.k], real[i]
        local f = (L and L.cap > 0) and L.used / L.cap or 0
        net.WriteEntity(rc.a) net.WriteUInt(rc.ap, 7)
        net.WriteEntity(rc.b) net.WriteUInt(rc.bp, 7)
        net.WriteUInt(not L and 0 or L.storm and 5 or L.blocked and 4 or L.used <= 0 and 0 or f >= 0.98 and 3 or f >= 0.8 and 2 or 1, 3)
    end
    net.WriteUInt(#state.devs, 8)
    for _, d in ipairs(state.devs) do
        net.WriteEntity(Entity(d.ent))
        net.WriteBool(H.running(state, d))
        net.WriteUInt(math.Round(H.cpuLoad(state, d) * 100), 7)
    end
    net.WriteString(util.TableToJSON(NRACK.RackInfo(rack)))
    net.Send(rf)
end

-- What world screens and the name plate show to players without the app open.
function NRACK.RackInfo(rack)
    local nr, state, R = rack.nr, rack.nrState, rack.nrR
    local paying, perServer, disks, wans = 0, {}, {}, {}
    local count = {}
    for _, c in ipairs(nr.contracts) do
        if c.state == "ok" then paying = paying + 1 end
        count[c.server] = (count[c.server] or 0) + 1
    end
    for _, d in ipairs(state.devs) do
        if count[d.id] then perServer[#perServer + 1] = { id = d.id, n = count[d.id] } end
        if d.parts and d.parts.disk then disks[#disks + 1] = { id = d.id, n = #d.parts.disk } end
    end
    for i, w in ipairs(R.wans) do
        local active = false
        for _, a in ipairs(R.active) do if a == w then active = true end end
        wans[i] = { label = w.e.def == "ant" and "5G" or ("WAN " .. w.n), state = not w.c and "NO CABLE" or not w.ok and "DOWN" or active and "UP" or "STBY" }
    end
    local income = H.income(state) * (NRACK.GetConfig("PayMultiplier") or 1) * (nr.perks and nr.perks.pay or 1)
    return { income = income, paying = paying, contracts = #nr.contracts, upUsed = R.links.net and R.links.net.used or 0, upCap = R.links.net and R.links.net.cap or 0,
        upsMin = R.ups > 0 and R.total > 0 and R.ups / R.total * 60 or nil, total = R.total, feedW = R.feedW, histUp = nr.hist and nr.hist.up, breaker = nr.breaker, storm = R.storm or false, wans = wans, perServer = perServer, disks = disks,
        plateLine = paying .. " of " .. #nr.contracts .. " paying · " .. NRACK.Fmt.money(income * 60) .. "/h" }
end

-- A rack or device spawned inside a player (a drop next to a wall, a restore where someone now stands) would be shoved
-- out by physics and can fling the player off the map. While it overlaps a player it does not collide with players and
-- holds still; once they have stepped off, it collides and moves again.
local function overlapsPlayer(e)
    local a0, a1 = e:WorldSpaceAABB()
    for _, p in ipairs(player.GetAll()) do
        if p:Alive() then
            local b0, b1 = p:GetPos() + p:OBBMins(), p:GetPos() + p:OBBMaxs()
            if a0.x < b1.x and a1.x > b0.x and a0.y < b1.y and a1.y > b0.y and a0.z < b1.z and a1.z > b0.z then return true end
        end
    end
end
function NRACK.Unstick(e)
    timer.Simple(0, function()
        -- mounted in a rack in the same tick (a dropped rack's devices): the mount handles their collisions
        if not IsValid(e) or e.nrUnsticking or e:GetParent():IsValid() or not overlapsPlayer(e) then return end
        e.nrUnsticking = true
        local group, phys = e:GetCollisionGroup(), e:GetPhysicsObject()
        local wasMoving = IsValid(phys) and phys:IsMotionEnabled()
        e:SetCollisionGroup(COLLISION_GROUP_PASSABLE_DOOR) -- players walk through it
        if IsValid(phys) then phys:EnableMotion(false) end
        local id = "nrack_unstick_" .. e:EntIndex()
        timer.Create(id, 0.5, 0, function()
            if not IsValid(e) then timer.Remove(id) return end
            if overlapsPlayer(e) or e:GetParent():IsValid() then
                if e:GetParent():IsValid() then timer.Remove(id) e.nrUnsticking = nil end -- mounted in a rack meanwhile: the mount sets its own collisions
                return
            end
            timer.Remove(id)
            e.nrUnsticking = nil
            e:SetCollisionGroup(group)
            local p2 = e:GetPhysicsObject()
            if IsValid(p2) and wasMoving then p2:EnableMotion(true) p2:Wake() end
        end)
    end)
end

function NRACK.Toast(ply, kind, title, body)
    net.Start("nrack_toast")
    net.WriteString(kind or "info") net.WriteString(title or "") net.WriteString(body or "")
    net.Send(ply)
end

-- One timer for every rack: each second, the racks whose index falls in this second's slot run, so each rack ticks every 5 s.
local slot = 0
timer.Create("nrack_runtime", 1, 0, function()
    slot = (slot + 1) % NRACK.TICK
    for _, rack in ipairs(ents.FindByClass("nrack_rack")) do
        -- one broken rack must not stop every other rack's tick (a Lua error would remove this timer)
        if rack:EntIndex() % NRACK.TICK == slot then ProtectedCall(NRACK.Evaluate, rack, true) end
    end
end)

-- Mounting, unplugging and part changes show up straight away, without economy.
hook.Add("NRACK.RackChanged", "nrack_runtime", function(rack)
    timer.Create("nrack_eval_" .. rack:EntIndex(), 0.2, 1, function() if IsValid(rack) then ProtectedCall(NRACK.Evaluate, rack, false) end end)
end)
hook.Add("NRACK.CableChanged", "nrack_runtime", function(c)
    for _, e in ipairs({ c.a, c.b }) do
        local r = IsValid(e) and e.GetRack and e:GetRack()
        if IsValid(r) then hook.Run("NRACK.RackChanged", r) end
    end
end)

hook.Add("NRACK.OpenRack", "nrack_runtime", function(ply, rack)
    local nr = NRACK.RackData(rack)
    nr.subs[ply] = true
    if not rack.nrState then NRACK.Evaluate(rack, false) else NRACK.SendState(rack, ply) end
    net.Start("nrack_open") net.WriteEntity(rack) net.Send(ply)
end)
