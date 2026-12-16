-- Self-test for shared/simulation.lua. Expected numbers come from running design/app.js sim() in Node on the same sample rack.
-- Run after config.lua, shared/catalogue.lua and shared/simulation.lua are loaded; returns { pass = bool, fails = {...} }.
local function sample()
    local function srv(id, def, u, name, mode, parts) return { id = id, def = def, u = u, name = name, psuMode = mode, parts = parts } end
    local function rep(v, n) local t = {}; for i = 1, n do t[i] = v end; return t end
    return {
        devs = {
            { id = "patch", def = "patch", u = 42 }, { id = "gw", def = "gw_pro", u = 41 }, { id = "sw", def = "sw24", u = 40 }, { id = "cm", def = "cableman", u = 39 },
            srv("web", "ch_std", 37, "web-01", "combined", { cpu = { "c16" }, ram = { "r64", "r64" }, gpu = {}, disk = { "ssd2", "ssd2" }, nic = {}, psu = { "p500" } }),
            srv("game", "ch_std", 35, "game-01", "redundant", { cpu = { "c32" }, ram = rep("r64", 4), gpu = {}, disk = { "nvme8" }, nic = {}, psu = { "p1000", "p1000" } }),
            srv("edge", "ch_compact", 34, "edge-01", "combined", { cpu = { "c4" }, ram = { "r16", "r16" }, gpu = {}, disk = { "hdd8" }, nic = {}, psu = { "p500" } }),
            srv("gpu", "ch_gpu", 29, "gpu-01", "combined", { cpu = { "c32", "c32" }, ram = rep("r128", 4), gpu = { "g2", "g2" }, disk = { "nvme8", "nvme8" }, nic = { "n10" }, psu = { "p2000", "p2000" } }),
            srv("store", "ch_store", 24, "store-01", "redundant", { cpu = { "c16" }, ram = { "r64" }, gpu = {}, disk = rep("hdd8", 16), nic = {}, psu = { "p500", "p500" } }),
            { id = "nas", def = "nas", u = 21, name = "nas-01", parts = { disk = rep("hdd8", 6) } },
            { id = "disp", def = "display", u = 5 }, { id = "pdu", def = "pdu", u = 3 }, { id = "ups", def = "ups", u = 1 },
        },
        ext = { { id = "wall", def = "wall" }, { id = "ant", def = "ant" } },
        cables = {
            { a = { "wall", 1 }, b = { "gw", 1 }, type = "fibre" }, { a = { "ant", 1 }, b = { "gw", 2 }, type = "cat6a" }, { a = { "sw", 24 }, b = { "gw", 3 }, type = "cat5e" },
            { a = { "web", 1 }, b = { "sw", 1 }, type = "cat6a" }, { a = { "game", 1 }, b = { "sw", 2 }, type = "cat6a" }, { a = { "edge", 1 }, b = { "sw", 3 }, type = "cat5e" },
            { a = { "gpu", 1 }, b = { "sw", 4 }, type = "cat6a" }, { a = { "store", 1 }, b = { "sw", 5 }, type = "cat6a" }, { a = { "nas", 1 }, b = { "sw", 7 }, type = "cat6a" },
        },
        contracts = {
            { id = "c1", who = "Pixel Forum", server = "web", cores = 6, ram = 32, gu = 0, tb = 1, up = 350, nas = 0, pay = 38 },
            { id = "c2", who = "Mapleshire SMP", server = "game", cores = 16, ram = 64, gu = 0, tb = 2, up = 300, nas = 0, pay = 64 },
            { id = "c3", who = "Driftwood Studios", server = "gpu", cores = 48, ram = 256, gu = 8, tb = 6, up = 40, nas = 950, pay = 210 },
            { id = "c4", who = "Northgate Backup", server = "store", cores = 4, ram = 16, gu = 0, tb = 100, up = 120, nas = 150, pay = 72 },
            { id = "c5", who = "Tiny Paste", server = "edge", cores = 2, ram = 8, gu = 0, tb = 1, up = 60, nas = 0, pay = 9 },
        },
        plans = { wall = "fibre", ant = "g5" }, wanDown = {}, wanMode = "failover", signal = 0.72, scan = true,
        feed = 10, breaker = false, miner = true, minerOn = "edge", restarting = {},
    }
end

local fails = {}
local function check(ok, msg) if not ok then fails[#fails + 1] = msg end end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.01) end
local function states(S) local t = {}; for _, c in ipairs(S.contracts) do t[#t + 1] = c.state end; return table.concat(t, ",") end
local H = NRACK.SimHelpers

-- 1. sample rack: only Driftwood is slow, held back by the NAS link
local S = sample()
local R = NRACK.Sim(S)
check(states(S) == "ok,ok,slow,ok,ok", "sample states " .. states(S))
local c3 = S.contracts[3]
check(c3.flows[2].to == "nas" and c3.flows[2].neck == "nas|sw", "c3 neck " .. tostring(c3.flows[2].neck))
check(near(c3.flows[2].got, 850), "c3 nas got " .. c3.flows[2].got)
check(near(S.contracts[4].flows[2].got, 150), "c4 keeps its full 150 (max-min fair)")
check(near(R.total, 1746.074, 0.01), "total draw " .. R.total)
check(R.netCap == 1000 and near(R.links.net.used, 870), "net cap/used " .. R.netCap .. "/" .. R.links.net.used)
check(H.income(S) == 183, "income " .. H.income(S))
check(H.neckText(S, R, "nas|sw") == "nas-01 <-> Switch 24 (1 cable, 1 Gbps)", "neckText " .. H.neckText(S, R, "nas|sw"))

-- 2. a second cable to the NAS doubles the link and fixes Driftwood
S = sample()
table.insert(S.cables, { a = { "nas", 2 }, b = { "sw", 8 }, type = "cat5e" })
R = NRACK.Sim(S)
check(S.contracts[3].state == "ok" and R.links["nas|sw"].cap == 2000, "second NAS cable " .. S.contracts[3].state)

-- 3. WAN 1 down: fail over to 5G at 50 * 0.72 = 36 Mbps upload
S = sample(); S.wanDown.wall = true
R = NRACK.Sim(S)
check(near(R.netCap, 36) and #R.active == 1 and R.active[1].e.id == "ant", "failover netCap " .. R.netCap)
check(states(S) == "slow,slow,slow,slow,slow", "failover states " .. states(S))

-- 4. load balance adds both WANs
S = sample(); S.wanMode = "balance"
R = NRACK.Sim(S)
check(near(R.netCap, 1036), "balance netCap " .. R.netCap)

-- 5. supplies too small: server cannot start, its contract goes offline
S = sample(); S.devs[8].parts.psu = { "p500" }   -- gpu-01 needs ~1.07 kW
R = NRACK.Sim(S)
check(H.startProblem(S, S.devs[8]) == "Needs 1.07 kW at full load, supplies give 500 W", "startProblem " .. H.startProblem(S, S.devs[8]))
check(S.contracts[3].state == "offline", "over-PSU contract " .. S.contracts[3].state)

-- 6. breaker: nothing runs
S = sample(); S.breaker = true
R = NRACK.Sim(S)
check(states(S) == "offline,offline,offline,offline,offline" and R.total == 0, "breaker " .. states(S) .. " " .. R.total)

-- 7. routing limit is the neck when threat scanning caps the gateway below the line
S = sample(); S.plans.wall = "leased"; table.insert(S.cables, { a = { "sw", 25 }, b = { "gw", 11 }, type = "dac" })
for i, c in ipairs(S.cables) do if c.a[1] == "sw" and c.a[2] == 24 then table.remove(S.cables, i); break end end
for _, c in ipairs(S.contracts) do c.up = c.up * 10 end
R = NRACK.Sim(S)
check(R.links.net.cap == 5000 and H.neckText(S, R, "net"):find("routing limit") ~= nil, "route neck " .. R.links.net.cap)

-- 8. two cables between the same two devices are one aggregated link, not a loop
S = sample(); table.insert(S.cables, { a = { "sw", 25 }, b = { "gw", 11 }, type = "dac" })
R = NRACK.Sim(S)
check(#R.loops == 0 and not R.storm and R.links[NRACK.LinkKey("gw", "sw")].n == 2, "aggregation " .. #R.loops .. " " .. tostring(R.storm))

-- 9-11. a triangle of switches: unmanaged only = broadcast storm; a managed switch with STP = one link blocked
local base = states(sample())
local function triangle(def3, stp3)
    local s = sample()
    table.insert(s.devs, { id = "sw2", def = "sw8", u = 10 })
    table.insert(s.devs, { id = "sw3", def = def3, u = 11, stp = stp3 })
    table.insert(s.cables, { a = { "sw", 6 }, b = { "sw2", 1 }, type = "cat6a" })
    table.insert(s.cables, { a = { "sw2", 2 }, b = { "sw3", 1 }, type = "cat6a" })
    table.insert(s.cables, { a = { "sw3", 2 }, b = { "sw", 8 }, type = "cat6a" })
    return s, NRACK.Sim(s)
end
S, R = triangle("sw8")
check(R.storm and #R.loops == 1 and R.loops[1].storm and #R.loops[1].devs == 3 and states(S) == "offline,offline,offline,offline,offline"
    and S.contracts[1].reason == "Broadcast storm" and R.links.net.used == R.links.net.cap, "storm " .. tostring(R.storm) .. " " .. states(S))
S, R = triangle("sw48")
local bk = R.loops[1] and R.loops[1].blocked
check(not R.storm and #R.loops == 1 and bk and R.blocked[bk] and R.links[bk].used == 0 and states(S) == base, "stp blocks " .. tostring(bk) .. " " .. states(S))
S, R = triangle("sw48", false)
check(R.storm, "stp turned off storms")

return { pass = #fails == 0, fails = fails }
