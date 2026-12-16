-- Self-test for server/hacking.lua, server/outages.lua and server/itemstore.lua with fake racks, devices and players.
-- Runs in the client realm (gmod-mcp lua_exec_file) on a client that has the addon in garrysmod/addons/neural-rack,
-- after the catalogue is loaded (joined a server running Neural Rack, or singleplayer). Returns { pass, fails }.
local fails = {}
local function check(name, ok, got) if not ok then fails[#fails + 1] = name .. (got ~= nil and (" (got " .. tostring(got) .. ")") or "") end end

-- server-only functions the files touch at load or in the tested paths
util.AddNetworkString = util.AddNetworkString or function() end
local toasts = {}
NRACK.Toast = function(_, kind, title) toasts[#toasts + 1] = kind .. ":" .. title end
NRACK.RackOwner = function(r) return r.owner end
NRACK.RackData = function(r) return r.nr end
NRACK.IsAdmin = NRACK.IsAdmin or function() return false end
local unplugged = {}
NRACK.Unplug = function(c) unplugged[#unplugged + 1] = c for i, x in ipairs(NRACK.CableList) do if x == c then table.remove(NRACK.CableList, i) break end end end

for _, f in ipairs({ "hacking", "outages", "itemstore" }) do
    local src = file.Read("addons/neural-rack/lua/nrack/server/" .. f .. ".lua", "GAME")
    check("read " .. f, src ~= nil)
    if src then local fn = CompileString(src, "nrack/server/" .. f .. ".lua", false) check("compile " .. f, isfunction(fn), fn) if isfunction(fn) then fn() end end
end

-- fakes
local function nr() return { contracts = {}, log = {}, firmware = {}, prio = {}, restarting = {}, wanDown = {}, scan = true, uncollected = 0, rep = 2, spare = {} } end
local function dev(idx, def, parts, label)
    local d = { idx = idx, def = def, parts = parts, label = label or "", powered = true, changed = 0, removed = false }
    function d:EntIndex() return self.idx end
    function d:GetDef() return self.def end
    function d:DefT() return NRACK.Defs[self.def] end
    function d:GetLabel() return self.label end
    function d:GetPowered() return self.powered end
    function d:PartsChanged() self.changed = self.changed + 1 end
    function d:SetParent() self.parent = nil end
    function d:Remove() self.removed = true end
    return d
end
local function rack(devs)
    local r = { devs = devs, nr = nr() }
    function r:Devices() return self.devs end
    function r:GetSize() return 42 end
    function r:GetRackName() return "Test rack" end
    return r
end

-- timings
check("attack time", math.abs(NRACK.AttackTime(5, 50) - (30 + 5 * 600 / 50)) < 1e-6, NRACK.AttackTime(5, 50))
check("miner pay", NRACK.MinerPay(5) == 16, NRACK.MinerPay(5))

-- spare compute and defence
local srv = dev(101, "ch_gpu", { cpu = { "c32" }, ram = {}, gpu = { "g2" }, disk = {}, nic = {}, psu = { "p1000" } })
local fw = dev(102, "fw", nil)
local r = rack({ [30] = srv, [20] = fw })
r.nr.contracts = { { server = "101", cores = 8, gu = 4 } }
local cpu, gpu = NRACK.SpareCompute(r.nr, srv)
check("spare cpu", cpu == 24, cpu)
check("spare gpu", gpu == 0, gpu)
r.nr.firmware = { ["101"] = { ver = "1", latest = "1" }, ["102"] = { ver = "1", latest = "1" } }
r.nr.lastScan = os.time()
local D = NRACK.Defence(r, r.nr)
check("defence full", D.score == 10, D.score)
r.nr.scan, r.nr.lastScan, fw.powered = false, nil, false
r.nr.firmware["102"].ver = "0"
check("defence weak", NRACK.Defence(r, r.nr).score == 1, NRACK.Defence(r, r.nr).score)

-- outages: roll 0 means every chance fires
local R = { wans = { { n = 1, e = { id = "55" }, plan = { name = "Cable", fault = "High" } } }, ups = 600, total = 1200 }
local single = dev(103, "ch_std", { cpu = { "c4" }, psu = { "p500" } })
local o = rack({ [10] = single })
NRACK.OutageTick(o, o.nr, R, 5, function() return 0 end)
check("line fault", o.nr.wanDown["55"] == "fault", o.nr.wanDown["55"])
check("power cut on ups", o.nr.powerCut and not o.nr.powerCut.dark, o.nr.powerCut and o.nr.powerCut.dark)
check("psu failed", #single.parts.psu == 0 and single.changed == 1, #single.parts.psu)
o.nr.ispFault["55"] = CurTime() - 1
o.nr.powerCut.ends = CurTime() + 1000
NRACK.OutageTick(o, o.nr, R, 3600, function() return 1 end)
check("line restored", o.nr.wanDown["55"] == nil, o.nr.wanDown["55"])
check("ups ran out", o.nr.powerCut.dark and o.nr.breaker == true, o.nr.breaker)
o.nr.powerCut.ends = CurTime() - 1
NRACK.OutageTick(o, o.nr, R, 5, function() return 1 end)
check("power back", o.nr.powerCut == nil and o.nr.breaker == false, o.nr.breaker)

-- item round trip: inside cables kept, outside cable dropped, settings and miner kept, money paid on stow
local sw = dev(201, "sw24", nil, "core-sw")
local s2 = dev(202, "ch_std", { cpu = { "c16" }, ram = { "r64", "r64" }, gpu = {}, disk = { "ssd2" }, nic = { "n10" }, psu = { "p500" } }, "web-01")
local p = rack({ [40] = sw, [30] = s2 })
p.nr.prio["202"], p.nr.miner, p.nr.minerOn, p.nr.uncollected = "low", true, "202", 1234.7
p.nr.contracts = { { id = "c1", server = "202" } }
local outside = dev(300, "sw8", nil)
local keepCL = NRACK.CableList
NRACK.CableList = { { a = sw, ap = 1, b = s2, bp = 1, t = "cat6a" }, { a = sw, ap = 2, b = outside, bp = 1, t = "cat5e" } }
local pack = util.JSONToTable(util.TableToJSON(NRACK.PackRack(p)))
check("pack devices", #pack.devs == 2, #pack.devs)
check("pack inside cable only", #pack.cables == 1 and pack.cables[1].t == "cat6a", #pack.cables)
local web
for _, d in ipairs(pack.devs) do if d.def == "ch_std" then web = d end end
check("pack parts", web and web.parts.nic[1] == "n10" and #web.parts.ram == 2)
check("pack label and U", web and web.label == "web-01" and web.u == 30)
check("pack prio and miner", web and web.prio == "low" and web.miner == true)
check("pack keeps rep, not money", pack.nr.rep == 2 and pack.nr.uncollected == nil)
local paid = 0
NRACK.StowRack({ addMoney = function(_, n) paid = paid + n end }, p)
check("stow pays uncollected", paid == 1234, paid)
check("stow ends contracts", #p.nr.contracts == 0)
check("stow unplugs both cables", #unplugged == 2, #unplugged)
check("stow removes devices", sw.removed and s2.removed)
NRACK.CableList = keepCL

return { pass = #fails == 0, fails = fails, toasts = #toasts }
