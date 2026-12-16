-- Self-test for server/economy.lua, server/actions.lua and server/runtime.lua: offers, fit checks, builds, bills, settling,
-- contract ticks, action validation, and two racks sharing one network.
-- Runs in any realm in a sandbox (its own NRACK), reading the addon from the GAME path, so a live game's NRACK is untouched.
-- Returns { pass = bool, fails = {...}, checks = n }.
local ROOT = "addons/neural-rack/lua/nrack/"
local env = setmetatable({ NRACK = {} }, { __index = _G })
env.util = setmetatable({ AddNetworkString = function() end }, { __index = util })
env.net = setmetatable({ Receive = function() end }, { __index = net })
env.timer = setmetatable({ Create = function() end }, { __index = timer })
env.hook = setmetatable({ Run = function() end, Add = function() end }, { __index = hook })

for _, f in ipairs({ "nrack_config.lua", "shared/catalogue.lua", "shared/simulation.lua", "server/economy.lua", "server/actions.lua", "server/runtime.lua" }) do
    local src = file.Read(ROOT .. f, "GAME")
    if not src then return { pass = false, fails = { "cannot read " .. f } } end
    local fn = CompileString(src, f, false)
    if isstring(fn) then return { pass = false, fails = { fn } } end
    setfenv(fn, env)
    if f == "shared/catalogue.lua" then env.NRACK.GetConfig = function(k) return env.NRACK.Config[k] end end
    fn()
end

local N = env.NRACK
local Econ, A = N.Econ, N.Actions
local fails, checks = {}, 0
local function ok(cond, msg) checks = checks + 1 if not cond then fails[#fails + 1] = msg end end

-- offers
math.randomseed(7)
local locked, maxRep = 0, 0
for _ = 1, 300 do
    local o = Econ.MakeOffer(0, 100)
    ok(o.pay >= 3 and o.cores > 0 and o.expires == 100 + Econ.OFFER_LIFE, "offer fields " .. o.who)
    for _, t in ipairs(Econ.TYPES) do if t.type == o.type then maxRep = math.max(maxRep, t.rep) end end
    if o.lockRep then locked = locked + 1 ok(o.lockRep == 1, "rep 0 only sees types up to rep 1") end
end
ok(maxRep <= 1 and locked > 0, "rep 0 gets locked teaser offers but nothing above rep 1")
local nr = { offers = { { id = "o1", expires = 50 } }, rep = 2 }
Econ.RefreshOffers(nr, 100)
ok(#nr.offers == 5, "rep 2 keeps 5 offers, got " .. #nr.offers)
for _, o in ipairs(nr.offers) do ok(o.id ~= "o1", "expired offer removed") end

-- fit checks
local web = { id = "10", def = "ch_std", name = "web-01", parts = { cpu = { "c16" }, ram = { "r64", "r64" }, gpu = {}, disk = { "ssd2" }, nic = {}, psu = { "p500" } }, psuMode = "combined" }
local state = { devs = { web }, ext = {}, cables = {}, contracts = { { id = "c1", server = "10", cores = 6, ram = 32, gu = 0, tb = 1 } } }
ok(Econ.FitProblem(state, web, { cores = 10, ram = 64, gu = 0, tb = 1 }) == nil, "10 cores fit next to 6")
ok(Econ.FitProblem(state, web, { cores = 12, ram = 8, gu = 0, tb = 0 }) == "Needs 12 cores, web-01 has 10 free", "too many cores: " .. tostring(Econ.FitProblem(state, web, { cores = 12, ram = 8, gu = 0, tb = 0 })))
ok(Econ.FitProblem(state, web, { cores = 16, ram = 32, gu = 0, tb = 1 }, "c1") == nil, "moving c1 frees its own cores")
ok(Econ.FitProblem(state, { id = "11", def = "nas" }, { cores = 1, ram = 1, gu = 0, tb = 0 }) == "Pick a server.", "NAS is not a server")

-- builds
ok(Econ.CleanBuild("ch_compact", { cpu = { "c4", "c4" } }, "combined") == nil, "two CPUs in a 1-CPU chassis refused")
ok(Econ.CleanBuild("ch_compact", { cpu = { "nope" } }, "combined") == nil, "unknown part refused")
ok(Econ.CleanBuild("ch_compact", { gpu = { "g1" } }, "combined") == nil, "GPU in a chassis with no GPU slot refused")
ok(Econ.CleanBuild("ch_compact", { foo = {} }, "combined") == nil, "unknown slot type refused")
ok(Econ.CleanBuild("ch_compact", {}, "turbo") == nil, "bad PSU mode refused")
ok(Econ.CleanBuild("sw24", {}, "combined") == nil, "switch is not buildable")
local clean = Econ.CleanBuild("ch_std", { cpu = { "c32" }, psu = { "p1000" } }, "redundant")
ok(clean and clean.cpu[1] == "c32" and #clean.ram == 0, "valid build cleaned with empty slots filled")
local cost, spare = Econ.BuildCost({ cpu = { "c16" } }, { cpu = { "c32" } }, {})
ok(cost == 7500 and spare.cpu.c16 == 1, "swap buys the new CPU and stores the old one: " .. cost)
cost, spare = Econ.BuildCost({ cpu = { "c16" } }, { cpu = { "c32" } }, { cpu = { c32 = 1 } })
ok(cost == 0 and spare.cpu.c32 == 0 and spare.cpu.c16 == 1, "spare part used first")

-- bills and settling
local bstate = { ext = { { id = "w", def = "wall" }, { id = "a", def = "ant" } }, plans = { w = "cable", a = "g5" } }
local b = Econ.Bills({ kwh = 0.5 }, bstate, 300, 1000)
ok(b.power == 500 and b.wans.w == 150 and b.wans.a == 200 and b.total == 850, "bills 500 + 150 + 200")
local owner = { money = 600 }
function owner:canAfford(n) return self.money >= n end
function owner:addMoney(n) self.money = self.money + n end
local snr = { wanDown = {}, log = {}, unpaid = {}, kwh = 0.5 }
local paid = Econ.Settle(owner, snr, b)
ok(owner.money >= 0, "never below zero")
ok(paid + owner.money == 600, "paid what was affordable")
ok(snr.unpaid.power == nil and paid >= 500, "power paid first")
local cut = (snr.wanDown.w == "unpaid" and 1 or 0) + (snr.wanDown.a == "unpaid" and 1 or 0)
ok(cut >= 1 and snr.kwh == 0, "an unaffordable line is cut and the meter resets")

-- contract ticks
local tnr = { contracts = {
    { id = "c1", who = "Good", state = "ok", pay = 60, uptime = 99, target = 95, left = 0.01, cores = 1, ram = 1, gu = 0, tb = 0, server = "10" },
    { id = "c2", who = "Bad", state = "slow", pay = 60, uptime = 95.05, target = 95, left = 50, cores = 1, ram = 1, gu = 0, tb = 0, server = "10" },
}, offers = {}, rep = 1, repXP = 2, uncollected = 0, log = {}, over = 0, feed = 10, breaker = false, wanDown = {}, unpaid = {}, kwh = 0, billIn = 999 }
local tstate = { contracts = tnr.contracts, ext = {}, plans = {} }
local never = function() return 0.99 end -- no random spikes in these ticks
Econ.Tick({}, tnr, tstate, { total = 2400, feedW = 2300, links = {} }, owner, 0, never)
-- 5 paid this tick; c2 fails first (list runs backwards) and its 300 penalty can only take those 5; c1 then finishes with a
-- 541 bonus: 10 min x 60 x (0.5 + 0.5 x 4.02 / 5) for 99.02% uptime against a 95% target
ok(math.abs(tnr.uncollected - 541) < 1e-6, "penalty capped at uncollected, then completion bonus: " .. tnr.uncollected)
ok(#tnr.contracts == 0, "finished one, lost one")
ok(tnr.hadContract == true, "a rack whose contracts all ended this tick still counts as having had one")
-- c2 fails first (list runs backwards): rep 1 -> 0, XP reset; then c1 finishes: XP 1
ok(tnr.rep == 0 and tnr.repXP == 1, "failure drops reputation and resets XP, the finish adds 1 XP: rep " .. tnr.rep .. " xp " .. tostring(tnr.repXP))
ok(tnr.over == 5 and not tnr.breaker, "5 s over the feed counts but does not trip")
Econ.Tick({}, tnr, tstate, { total = 2400, feedW = 2300, links = {} }, owner, 0, never)
ok(tnr.breaker, "10 s over the feed trips the breaker")

-- completion bonus and penalty maths
ok(Econ.CompletionBonus({ uptime = 100, target = 95, pay = 60 }) == 600, "perfect uptime: full 10 minutes of pay")
ok(Econ.CompletionBonus({ uptime = 95, target = 95, pay = 60 }) == 300, "just on target: half")
ok(Econ.CompletionBonus({ uptime = 99, target = 99, pay = 60 }) == 300, "99% target met exactly: half")
ok(Econ.Penalty({ pay = 60 }) == 300, "penalty is 5 minutes of pay")

-- demand spikes
local sc = { state = "ok", pay = 10, spike = { to = "net", mul = 2, payMul = 3, minutes = 4, ends = 0, ok = true }, flows = { { to = "net", need = 200, path = { "net" } } } }
ok(Econ.SpikeCarried(sc, { links = { net = { cap = 1000, used = 300 } } }) == true, "700 Mbps free carries 200 extra")
ok(Econ.SpikeCarried(sc, { links = { net = { cap = 1000, used = 900 } } }) == false, "100 Mbps free cannot carry 200 extra")
ok(Econ.SpikeBonus(sc) == 80, "spike bonus (3 - 1) x 10/min x 4 min")
local spn = { contracts = { { id = "s1", who = "Spiky", state = "ok", pay = 10, uptime = 100, target = 95, left = 50, cores = 1, ram = 1, gu = 0, tb = 0, up = 200, nas = 0, server = "10",
    spike = { to = "net", mul = 2, payMul = 3, minutes = 4, ends = 5, ok = true }, flows = { { to = "net", need = 200, path = { "net" } } } } },
    offers = {}, rep = 0, uncollected = 0, log = {}, over = 0, feed = 10, breaker = false, wanDown = {}, unpaid = {}, kwh = 0, billIn = 999 }
Econ.Tick({}, spn, { contracts = spn.contracts, ext = {}, plans = {} }, { total = 0, feedW = 2300, links = { net = { cap = 1000, used = 300 } } }, owner, 10, never)
ok(math.abs(spn.uncollected - (80 + 10 * 5 / 60)) < 1e-6 and spn.contracts[1].spike == nil, "carried spike pays its bonus when it ends: " .. spn.uncollected)
spn.contracts[1].spike = { to = "net", mul = 2, payMul = 3, minutes = 4, ends = 20, ok = true }
local before = spn.uncollected
Econ.Tick({}, spn, { contracts = spn.contracts, ext = {}, plans = {} }, { total = 0, feedW = 2300, links = { net = { cap = 1000, used = 900 } } }, owner, 30, never)
ok(math.abs(spn.uncollected - before - 10 * 5 / 60) < 1e-6, "missed spike pays nothing extra")
spn.contracts[1].spike = nil
Econ.Tick({}, spn, { contracts = spn.contracts, ext = {}, plans = {} }, { total = 0, feedW = 2300, links = {} }, owner, 40, function() return 0 end)
ok(spn.contracts[1].spike ~= nil and spn.contracts[1].spike.to == "net" and spn.contracts[1].spike.minutes == 3, "a roll under SpikeChance starts a spike")

-- wear: a part at 100% fails and takes the server down; replacing it brings it back
local wweb = { id = "10", def = "ch_std", name = "web-01", parts = { cpu = { "c16" }, ram = { "r64" }, gpu = {}, disk = { "ssd2" }, nic = {}, psu = { "p500" } }, psuMode = "combined" }
local wnr = { contracts = {}, offers = {}, rep = 0, uncollected = 0, log = {}, restarting = {}, wear = { ["10"] = { disk = { 0.99999 }, psu = { 0.5 } } } }
Econ.Wear(wnr, { devs = { wweb }, restarting = {}, contracts = {} }, 5)
ok(wnr.failed["10"] and wnr.failed["10"].type == "disk" and wnr.restarting["10"] == math.huge, "worn-out disk fails and stops the server")
ok(wnr.wear["10"].psu[1] > 0.5, "the power supply wore a little too")
local wfake = { nrState = { devs = { wweb }, ext = {}, cables = {}, contracts = {} } }
local wply = { money = 1000 }
function wply:canAfford(n) return self.money >= n end
function wply:addMoney(n) self.money = self.money + n end
ok(select(1, A.replacePart(wply, wfake, wnr, { dev = "10", type = "disk", index = 1 })) == true and wply.money == 400, "replacing the SSD costs its price")
ok(wnr.failed["10"] == nil and wnr.restarting["10"] == nil and wnr.wear["10"].disk[1] == 0, "replaced part resets wear and the server restarts")
ok(select(1, A.replacePart(wply, wfake, wnr, { dev = "10", type = "cpu", index = 1 })) == false, "only disks and power supplies can be replaced")
ok(select(1, A.replacePart(wply, wfake, wnr, { dev = "10", type = "disk", index = 9 })) == false, "missing slot refused")

-- grace: no bills before the first contract
local gowner = { money = 5000 }
function gowner:canAfford(n) return self.money >= n end
function gowner:addMoney(n) self.money = self.money + n end
local gnr = { contracts = {}, offers = {}, rep = 0, uncollected = 0, log = {}, over = 0, feed = 10, breaker = false, wanDown = {}, unpaid = {}, kwh = 5, billIn = 1 }
Econ.Tick({}, gnr, { contracts = {}, ext = {}, plans = {} }, { total = 500, feedW = 2300, links = {} }, gowner, 0, never)
ok(gowner.money == 5000 and gnr.kwh == 0, "no bills and no meter while the rack never had a contract")
gnr.hadContract, gnr.billIn, gnr.kwh = true, 1, 1
Econ.Tick({}, gnr, { contracts = {}, ext = {}, plans = {} }, { total = 500, feedW = 2300, links = {} }, gowner, 0, never)
ok(gowner.money < 5000, "bills run once the rack has had a contract")

-- tiers
local tier = Econ.TierInfo(1, 2)
ok(tier.name == "Host" and tier.slots == 5 and tier.next.name == "Provider" and tier.next.slots == 7, "tier 1 is Host with 5 slots, next Provider")

-- actions (fake rack and player, no entities needed)
local fake = { nrState = { devs = { web, { id = "20", def = "ant" }, { id = "21", def = "wall" } }, ext = {}, cables = {}, contracts = state.contracts }, name = "Rack" }
fake.nrState.ext = { fake.nrState.devs[2], fake.nrState.devs[3] }
function fake:SetRackName(n) self.name = n end
local ply = { money = 10000 }
function ply:canAfford(n) return self.money >= n end
function ply:addMoney(n) self.money = self.money + n end
local anr = { offers = { { id = "o5", who = "Big", cores = 64, ram = 8, gu = 0, tb = 0, len = 30 }, { id = "o6", who = "Locked", cores = 1, ram = 1, gu = 0, tb = 0, lockRep = 3, len = 30 },
    { id = "o7", who = "Small", cores = 2, ram = 8, gu = 0, tb = 0, len = 30 } }, contracts = state.contracts, rep = 0, log = {}, plans = {}, wanDown = {}, feed = 10, unpaid = {}, uncollected = 1234.7, subs = {} }
local r1, m1 = A.acceptOffer(ply, fake, anr, { offer = "nope", server = "10" })
ok(r1 == false, "unknown offer refused")
local r2, m2 = A.acceptOffer(ply, fake, anr, { offer = "o6", server = "10" })
ok(r2 == false and m2 == "Needs reputation 3.", "locked offer refused: " .. tostring(m2))
local r3, m3 = A.acceptOffer(ply, fake, anr, { offer = "o5", server = "10" })
ok(r3 == false and m3:find("cores"), "too big for the server: " .. tostring(m3))
local r4 = A.acceptOffer(ply, fake, anr, { offer = "o7", server = { evil = true } })
ok(r4 == false, "table as server id refused")
local r5 = A.acceptOffer(ply, fake, anr, { offer = "o7", server = 10 })
ok(r5 == true and state.contracts[#state.contracts].who == "Small" and state.contracts[#state.contracts].server == "10", "valid offer accepted")
ok(select(1, A.setPlan(ply, fake, anr, { ext = "20", plan = "fibre" })) == false, "antenna refuses a wired plan")
ok(select(1, A.setPlan(ply, fake, anr, { ext = "21", plan = "fibre" })) == true and anr.plans["21"] == "fibre", "wall port takes fibre")
ok(select(1, A.setPlan(ply, fake, anr, { ext = "10", plan = "fibre" })) == false, "a server is not a WAN line")
ok(select(1, A.setWanMode(ply, fake, anr, { mode = "chaos" })) == false, "bad WAN mode refused")
ok(select(1, A.setFeed(ply, fake, anr, { amps = 32 })) == false and ply.money == 10000, "32 A feed unaffordable, nothing charged")
ok(select(1, A.setFeed(ply, fake, anr, { amps = 16 })) == true and ply.money == 2000 and anr.feed == 16, "16 A feed bought for 8000")
ok(select(1, A.setFeed(ply, fake, anr, { amps = 10 })) == true and ply.money == 2000, "downgrade is free")
ok(select(1, A.setFeed(ply, fake, anr, { amps = 12 })) == false, "unknown feed refused")
ok(select(1, A.rename(ply, fake, anr, { name = string.rep("x", 40) })) == false, "long name refused")
ok(select(1, A.rename(ply, fake, anr, { name = "Core" })) == true and fake.name == "Core", "rename")
ok(select(1, A.collect(ply, fake, anr, {})) == true and ply.money == 3234 and anr.uncollected < 1, "collect pays whole dollars")
ok(select(1, A.cancelContract(ply, fake, anr, { id = "c1" })) == true and anr.rep == 0, "cancel keeps reputation at 0 minimum")
ok(select(1, A.buyPart(ply, fake, { spare = {} }, { type = "cpu", key = "c99" })) == false, "unknown part refused")

-- two racks: the gateway is in rack A, the server in rack B, joined by a switch-to-switch cable
local function fakeEnt(idx, class, t)
    t = t or {}
    t.IsValid = function() return true end
    t.EntIndex = function() return idx end
    t.GetClass = function() return class end
    return t
end
local function dev(idx, key, rack, parts)
    return fakeEnt(idx, "nrack_device", { GetDef = function() return key end, GetLabel = function() return "" end, DefT = function() return N.Defs[key] end,
        GetRack = function() return rack end, parts = parts, psuMode = "combined" })
end
local rackA = fakeEnt(100, "nrack_rack")
local rackB = fakeEnt(200, "nrack_rack")
local gw, swA = dev(1, "gw_lite", rackA), dev(2, "sw8", rackA)
local swB = dev(3, "sw8", rackB)
local srv = dev(4, "ch_compact", rackB, { cpu = { "c4" }, ram = { "r16" }, gpu = {}, disk = { "hdd8" }, nic = {}, psu = { "p500" } })
local wall = fakeEnt(5, "nrack_wallport")
rackA.Devices = function() return { [12] = gw, [11] = swA } end
rackB.Devices = function() return { [12] = swB, [10] = srv } end
local cross = { a = swA, ap = 8, b = swB, bp = 8, t = "cat5e" }
N.CableList = { { a = wall, ap = 1, b = gw, bp = 1, t = "fibre" }, { a = gw, ap = 3, b = swA, bp = 1, t = "cat6a" }, cross, { a = srv, ap = 1, b = swB, bp = 1, t = "cat5e" } }
N.RackData(rackA).plans["5"] = "fibre"
local nrB = N.RackData(rackB)
nrB.contracts = { { id = "x1", who = "Linked", server = "4", cores = 2, ram = 8, gu = 0, tb = 1, up = 300, nas = 0, pay = 20, target = 95, uptime = 100, left = 60 } }

local group = N.RackGroup(rackB)
ok(#group == 2 and group[1] == rackB and group[2] == rackA, "rack B finds rack A through the cross cable")
local solo = N.Snapshot(rackB)
N.Sim(solo)
ok(nrB.contracts[1].state == "offline", "alone, rack B has no gateway: contract offline, got " .. tostring(nrB.contracts[1].state))
local gs, greal = N.Snapshot(rackA, { rackA, rackB })
ok(#gs.devs == 4 and #gs.ext == 1 and #gs.cables == 4, "group snapshot has every device, the wall port and all 4 cables")
local GR = N.Sim(gs)
ok(nrB.contracts[1].state == "ok", "linked, rack B's server reaches rack A's gateway: got " .. tostring(nrB.contracts[1].state))
local vA, RA = N.RackView(rackA, gs, GR, greal)
local vB, RB = N.RackView(rackB, gs, GR, greal)
ok(#vA.devs == 2 and #vB.devs == 2, "each rack keeps its own devices")
ok(#vA.ext == 1 and #vB.ext == 0, "the wall port belongs to the rack it plugs into (A pays its bill)")
ok(#vA.contracts == 0 and #vB.contracts == 1 and N.SimHelpers.income(vB) == 20, "contracts and income stay with rack B")
ok(math.abs(RA.total + RB.total - GR.total) < 1e-6 and RB.total > RA.total, "power splits by rack")
ok(#vA.cables == 3 and #vB.cables == 2, "the cross cable shows on both racks")
nrB.breaker = true
local gs2 = N.Snapshot(rackA, { rackA, rackB })
N.Sim(gs2)
ok(nrB.contracts[1].state == "offline" and not gs2.breaker, "rack B's breaker turns off only rack B")
nrB.breaker = false
table.remove(N.CableList, 3)
ok(#N.RackGroup(rackB) == 1, "unplugging the cross cable splits the group")

return { pass = #fails == 0, fails = fails, checks = checks }
