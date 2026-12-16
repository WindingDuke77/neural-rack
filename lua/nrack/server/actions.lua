-- Client requests from the rack app (RUNTIME_API.md 2). Every action re-checks what it is given: clients can send anything.
NRACK = NRACK or {}
NRACK.Actions = NRACK.Actions or {}
NRACK.ActionFlags = NRACK.ActionFlags or {}   -- name -> { public = true } skips the owner check
local H, A, F = NRACK.SimHelpers, NRACK.Actions, NRACK.ActionFlags   -- NRACK.Econ is read at call time: economy.lua loads after this file

util.AddNetworkString("nrack_action")

local MAX_DIST, RATE = 400, 10

net.Receive("nrack_action", function(len, ply)
    if len > 16384 * 8 then return end
    local now = CurTime()
    local r = ply.nrackRate or { t = now, n = 0 }
    if now - r.t >= 1 then r.t, r.n = now, 0 end
    r.n = r.n + 1
    ply.nrackRate = r
    if r.n > RATE then return end

    local okRead, rack, name, args = pcall(function() return net.ReadEntity(), net.ReadString(), net.ReadTable() end)
    if not okRead or not IsValid(rack) or rack:GetClass() ~= "nrack_rack" or type(args) ~= "table" then return end
    local fn = A[name]
    if not fn then return end
    if not (F[name] and F[name].public) and not NRACK.CanTouch(ply, rack) then return NRACK.Toast(ply, "error", "Not your rack", "Only the owner and their friends can change it.") end
    if ply:GetPos():DistToSqr(rack:GetPos()) > MAX_DIST * MAX_DIST then return NRACK.Toast(ply, "error", "Too far away", "Walk back to the rack.") end
    if not rack.nrState then NRACK.Evaluate(rack, false) end

    local okRun, ok, msg = pcall(fn, ply, rack, NRACK.RackData(rack), args)
    if not okRun then ErrorNoHalt("[Neural Rack] action " .. name .. ": " .. tostring(ok) .. "\n") return end
    if msg then NRACK.Toast(ply, ok and "success" or "error", msg) end
    if ok and name ~= "close" then NRACK.Evaluate(rack, false) end
end)

---------------------------------------------------------------- arg helpers
local function str(v, max) return type(v) == "string" and #v > 0 and #v <= (max or 64) and v or nil end
local function num(v, lo, hi) v = tonumber(v) return v and v >= lo and v <= hi and v or nil end

-- A device mounted in this rack, by entity index (number or string).
local function devOf(rack, id)
    local e = Entity(tonumber(id) or -1)
    if IsValid(e) and e:GetClass() == "nrack_device" and e:GetRack() == rack then return e end
end
-- Snapshot entry of a device or WAN source of this rack.
local function snapDev(rack, id)
    return H.dev(rack.nrState, tostring(tonumber(id) or ""))
end
local function isExt(rack, id)
    local d = snapDev(rack, id)
    return d and NRACK.Defs[d.def].ext and d or nil
end
local function findById(list, id) for i, x in ipairs(list) do if x.id == id then return x, i end end end

local function charge(ply, amount, what)
    if not NRACK.Econ.CanAfford(ply, amount) then return false, "You cannot afford " .. what .. " (" .. NRACK.Fmt.money(amount) .. ")." end
    NRACK.Econ.Charge(ply, amount)
    return true
end

---------------------------------------------------------------- actions
F.close = { public = true }
function A.close(ply, rack, nr) nr.subs[ply] = nil return true end
-- the app asks for live state when it opens without having been sent any (e.g. opened from a command)
function A.open(ply, rack, nr) nr.subs[ply] = true NRACK.SendState(rack, ply) return true end

function A.collect(ply, rack, nr)
    local n = math.floor(nr.uncollected)
    if n <= 0 then return false, "Nothing to collect yet." end
    nr.uncollected = nr.uncollected - n
    NRACK.Econ.Give(ply, n)
    rack:EmitSound("ambient/levels/labs/coinslot1.wav", 65, 100)
    return true, "Collected " .. NRACK.Fmt.money(n) .. "."
end

function A.acceptOffer(ply, rack, nr, args)
    local o, i = findById(nr.offers, str(args.offer, 16))
    if not o then return false, "That offer has gone." end
    if o.lockRep and o.lockRep > nr.rep then return false, "Needs reputation " .. o.lockRep .. "." end
    local srv = snapDev(rack, args.server)
    local why = NRACK.Econ.FitProblem(rack.nrState, srv, o)
    if why then return false, why end
    table.remove(nr.offers, i)
    local c = table.Copy(o)
    c.id, c.server, c.uptime, c.left, c.expires, c.lockRep = "c" .. o.id:sub(2), srv.id, 100, o.len, nil, nil
    nr.contracts[#nr.contracts + 1] = c
    NRACK.Econ.Log(nr, "good", "Contract accepted: " .. c.who)
    rack:EmitSound("buttons/button17.wav", 60, 110)
    return true, "Accepted " .. c.who .. "."
end

function A.cancelContract(ply, rack, nr, args)
    local c, i = findById(nr.contracts, str(args.id, 16))
    if not c then return false, "No such contract." end
    table.remove(nr.contracts, i)
    local owner = NRACK.RackOwner(rack)
    NRACK.Econ.PullRep(nr, owner)
    nr.rep, nr.repXP = math.max(0, nr.rep - 1), 0
    NRACK.Econ.PushRep(nr, owner)
    NRACK.Econ.Log(nr, "warn", "Contract cancelled: " .. c.who)
    hook.Run("NRACK.ContractEnded", rack, c, "cancelled")
    return true, "Cancelled " .. c.who .. ". Reputation went down."
end

function A.moveContract(ply, rack, nr, args)
    local c = findById(nr.contracts, str(args.id, 16))
    if not c then return false, "No such contract." end
    local srv = snapDev(rack, args.server)
    local why = NRACK.Econ.FitProblem(rack.nrState, srv, c, c.id)
    if why then return false, why end
    c.server = srv.id
    return true, c.who .. " moved to " .. (srv.name or NRACK.Defs[srv.def].name) .. "."
end

function A.setPlan(ply, rack, nr, args)
    local e = isExt(rack, args.ext)
    local plan = NRACK.Plans[str(args.plan, 16) or ""]
    if not e or not plan then return false, "Pick a line and a plan." end
    if (e.def == "ant") ~= (plan.wireless == true) then return false, e.def == "ant" and "The 5G antenna only takes 5G plans." or "Wired lines cannot use a 5G plan." end
    nr.plans[e.id] = str(args.plan, 16)
    if nr.wanDown[e.id] == "unpaid" then return true, "Plan changed. Pay the unpaid bill to bring the line back." end
    return true, plan.name .. " plan set."
end

function A.setWanMode(ply, rack, nr, args)
    if args.mode ~= "failover" and args.mode ~= "balance" then return false, "Unknown mode." end
    nr.wanMode = args.mode
    return true
end

function A.setScan(ply, rack, nr, args)
    nr.scan = args.on == true
    return true
end

function A.setFeed(ply, rack, nr, args)
    local amps = num(args.amps, 10, 32)
    if not amps or not NRACK.Feeds[amps] then return false, "Unknown feed." end
    local cost = NRACK.Feeds[amps][2] - NRACK.Feeds[nr.feed][2]
    if cost > 0 then local ok, why = charge(ply, cost, "the " .. amps .. " A feed") if not ok then return false, why end end
    nr.feed = amps
    return true, amps .. " A feed connected."
end

function A.resetBreaker(ply, rack, nr)
    if not nr.breaker then return false, "The breaker is already on." end
    if nr.unpaid.power then return false, "Pay the power bill first." end
    nr.breaker, nr.over = false, 0
    NRACK.Econ.Log(nr, "good", "Breaker reset")
    rack:EmitSound("buttons/lever6.wav", 70, 100)
    return true, "Breaker reset."
end

function A.payBills(ply, rack, nr)
    local total = 0
    for _, v in pairs(nr.unpaid) do total = total + v end
    if total <= 0 then return false, "No unpaid bills." end
    local ok, why = charge(ply, total, "the unpaid bills")
    if not ok then return false, why end
    for k in pairs(nr.unpaid) do if nr.wanDown[k] == "unpaid" then nr.wanDown[k] = nil end end
    nr.unpaid = {}
    return true, "Paid " .. NRACK.Fmt.money(total) .. ". Reset the breaker if it tripped."
end

-- Repair a damaged device, or the rack frame (no dev): the missing health times RepairCostPerHP (server/health.lua).
function A.repair(ply, rack, nr, args)
    local e = args.dev and devOf(rack, args.dev) or (not args.dev and rack) or nil
    if not IsValid(e) then return false, "That device is not in this rack." end
    local missing = NRACK.MaxHealth(e) - NRACK.Health(e)
    if missing <= 0 then return false, "It is not damaged." end
    local price = math.ceil(missing * (NRACK.GetConfig("RepairCostPerHP") or 8))
    local ok, why = charge(ply, price, "the repair")
    if not ok then return false, why end
    NRACK.SetHealth(e, NRACK.MaxHealth(e))
    e:EmitSound("buttons/button9.wav", 65, 110)
    e:EmitSound("physics/metal/metal_box_impact_soft" .. math.random(1, 3) .. ".wav", 65, 120)
    NRACK.Econ.Log(nr, "good", "Repaired " .. (e == rack and "the rack" or e:DisplayName()) .. " for " .. NRACK.Fmt.money(price))
    return true, "Repaired for " .. NRACK.Fmt.money(price) .. "."
end

-- Rack upgrades (shared/perks.lua): the owner (or an admin) buys the next level of one.
function A.buyUpgrade(ply, rack, nr, args)
    local key = str(args.key, 16)
    local u = key and NRACK.UpgradeDefs()[key]
    if not u then return false, "Upgrades are switched off or that one does not exist." end
    local owner = NRACK.RackOwner(rack)
    if owner ~= ply and not NRACK.IsAdmin(ply) then return false, "Only the rack's owner can buy its upgrades." end
    local lv = NRACK.UpgradeLevel(nr, key)
    local price = NRACK.UpgradePrice(key, lv, IsValid(owner) and owner or ply)
    if not price then return false, u.name .. " is already at the top level." end
    local ok, why = charge(ply, price, u.name .. " level " .. (lv + 1))
    if not ok then return false, why end
    nr.upgrades = nr.upgrades or {}
    nr.upgrades[key] = lv + 1
    NRACK.Econ.Log(nr, "good", u.name .. " upgraded to level " .. (lv + 1))
    rack:EmitSound("buttons/button3.wav", 65, 120)
    rack:EmitSound("ambient/levels/labs/coinslot1.wav", 60, 90)
    return true, u.name .. " is now level " .. (lv + 1) .. " of " .. (u.max or #u.prices) .. "."
end

function A.setPrio(ply, rack, nr, args)
    local d = devOf(rack, args.dev)
    if not d or (args.level ~= "high" and args.level ~= "normal" and args.level ~= "low") then return false, "Pick a device and a priority." end
    nr.prio[tostring(d:EntIndex())] = args.level
    return true
end

-- Spanning Tree on a managed device: blocks one link of any loop through it instead of a broadcast storm.
function A.setStp(ply, rack, nr, args)
    local d = devOf(rack, args.dev)
    if not d then return false, "That device is not in this rack." end
    if not d:DefT().stp then return false, d:DefT().name .. " is unmanaged: it has no Spanning Tree. Use a managed switch or the gateway." end
    if type(args.on) ~= "boolean" then return false, "Say on or off." end
    nr.stp[tostring(d:EntIndex())] = args.on and nil or false -- nil = default (on)
    return true, "Spanning Tree " .. (args.on and "on" or "off") .. " on " .. d:DisplayName() .. "."
end

function A.rename(ply, rack, nr, args)
    local n = str(args.name, 32)
    if not n then return false, "Names are 1 to 32 characters." end
    rack:SetRackName(n)
    return true, "Renamed to " .. n .. "."
end

-- Gateways with wanPorts: turn a built-in port into a WAN or LAN port (args: ent, port, wan = true/false).
function A.setPortRole(ply, rack, nr, args)
    local e = devOf(rack, args.ent)
    if not e then return false, "No such device." end
    local def = e:DefT()
    if not def.wanPorts then return false, def.name .. " has fixed WAN ports." end
    local i = num(args.port, 1, e:BuiltInPorts())
    if not i then return false, "Only the built-in ports can be WAN ports." end
    if NRACK.CableAt(e, i) then return false, "Unplug the cable from that port first." end
    local set, n = {}, 0
    for _, p in ipairs(NRACK.EntPorts(e)) do if p.i <= e:BuiltInPorts() and p.kind == "wan" then set[p.i] = true end end
    set[i] = args.wan == true or nil
    local list = {}
    for k in SortedPairs(set) do list[#list + 1] = k n = n + 1 end
    if n == 0 then return false, "A gateway needs at least one WAN port." end
    if n > def.wanPorts then return false, def.name .. " takes up to " .. def.wanPorts .. " WAN ports." end
    e:SetWans(table.concat(list, ","))
    rack:DevicesChanged()
    return true, "Port " .. i .. " is now a " .. (args.wan and "WAN" or "LAN") .. " port."
end

-- Puts the whole rack into the player's ItemStore inventory (the Pick up button; crouch+E is off by default).
function A.stow(ply, rack, nr)
    if not ply.PickupItem then return false, "ItemStore is not installed on this server." end
    local ok, why = NRACK.CanStow(ply, rack)
    if not ok then return false, why end
    rack.nrStowing = true
    local done = ply:PickupItem(rack)
    rack.nrStowing = nil
    if not done then return false, "It does not fit in your inventory." end
    return true, "Rack picked up. Drop it from your inventory to place it again."
end

function A.renameDevice(ply, rack, nr, args)
    local e, n = devOf(rack, args.dev), str(args.name, 32)
    if not e then return false, "That device is not in this rack." end
    if not n then return false, "Names are 1 to 32 characters." end
    e:SetLabel(n)
    return true, "Renamed to " .. n .. "."
end

-- Take out from the app: the device slides out onto the floor in front of the rack.
function A.unmount(ply, rack, nr, args)
    local e = devOf(rack, args.dev)
    if not e then return false, "That device is not in this rack." end
    e:Unmount()
    return true, e:DisplayName() .. " is on the floor in front of the rack."
end

-- Replace a worn or failed disk / power supply: costs the part's price, resets its wear, restarts a failed server.
function A.replacePart(ply, rack, nr, args)
    local d = snapDev(rack, args.dev)
    local t, i = str(args.type, 8), num(args.index, 1, 32)
    if not d or not d.parts or not (t == "disk" or t == "psu") or not i or not d.parts[t] or not d.parts[t][i] then return false, "No such part." end
    local key = d.parts[t][i]
    local ok, msg = charge(ply, NRACK.Price(key) or NRACK.Part(t, key).price, "a new " .. NRACK.Part(t, key).name)
    if not ok then return false, msg end
    nr.wear = nr.wear or {}
    local w = nr.wear[d.id] or {}
    nr.wear[d.id] = w
    w[t] = w[t] or {}
    w[t][i] = 0
    if nr.failed and nr.failed[d.id] and nr.failed[d.id].type == t and nr.failed[d.id].index == i then
        nr.failed[d.id] = nil
        if nr.restarting then nr.restarting[d.id] = nil end
    end
    NRACK.Econ.Log(nr, "good", "Replaced " .. NRACK.Part(t, key).name .. " in " .. (d.name or NRACK.Defs[d.def].name))
    return true, "Replaced " .. NRACK.Part(t, key).name .. "."
end

function A.applyBuild(ply, rack, nr, args)
    local e = devOf(rack, args.dev)
    if not e or not e:DefT().slots then return false, "Pick a server." end
    local parts, why = NRACK.Econ.CleanBuild(e:GetDef(), args.parts, args.psuMode)
    if not parts then return false, why end
    local id = tostring(e:EntIndex())
    -- the new build has to start and hold its contracts
    local test = { id = id, def = e:GetDef(), parts = parts, psuMode = args.psuMode, name = e:GetLabel() ~= "" and e:GetLabel() or nil }
    local probe = { contracts = {}, devs = { test } }
    if NRACK.Defs[test.def].kind == "server" then
        local prob = H.startProblem(probe, test)
        if prob ~= "" then return false, prob .. "." end
    end
    local cap = H.capacity(probe, test)
    for _, c in ipairs(nr.contracts) do
        if c.server == id then
            for _, k in ipairs({ { "cores", "cpu", "cores" }, { "ram", "ram", "GB RAM" }, { "gu", "gpu", "GPU power" }, { "tb", "disk", "TB" } }) do
                if c[k[1]] > cap[k[2]] then return false, string.format("%s needs %d %s, this build has %d.", c.who, c[k[1]], k[3], cap[k[2]]) end
            end
        end
    end
    local cost, spare = NRACK.Econ.BuildCost(e.parts or {}, parts, nr.spare)
    local ok, why2 = charge(ply, cost, "these parts")
    if not ok then return false, why2 end
    nr.spare = spare
    e.parts, e.psuMode = parts, args.psuMode
    e:PartsChanged()
    local ports = #NRACK.EntPorts(e)
    for i = #NRACK.CableList, 1, -1 do
        local c = NRACK.CableList[i]
        if (c.a == e and c.ap > ports) or (c.b == e and c.bp > ports) then NRACK.Unplug(c) end
    end
    return true, cost > 0 and ("Build applied for " .. NRACK.Fmt.money(cost) .. ".") or "Build applied."
end

function A.buyPart(ply, rack, nr, args)
    local t, k = str(args.type, 8), str(args.key, 16)
    if not t or not k or not NRACK.Parts[t] or not NRACK.Parts[t].items[k] then return false, "Unknown part." end
    local ok, why = charge(ply, NRACK.Price(k) or NRACK.Part(t, k).price, NRACK.Part(t, k).name)
    if not ok then return false, why end
    nr.spare[t] = nr.spare[t] or {}
    nr.spare[t][k] = (nr.spare[t][k] or 0) + 1
    return true, NRACK.Part(t, k).name .. " added to storage."
end

-- Ends of a patch: devices in this rack, or a wall port / antenna the player may touch.
local function endOf(ply, rack, id)
    local e = Entity(tonumber(id) or -1)
    if not IsValid(e) then return end
    if e:GetClass() == "nrack_device" then return e:GetRack() == rack and e or nil end
    if (e:GetClass() == "nrack_wallport" or e:GetClass() == "nrack_antenna" or e:GetClass() == "nrack_fiberpoint") and NRACK.CanTouch(ply, e) then return e end
end

function A.patch(ply, rack, nr, args)
    local a, b = endOf(ply, rack, args.a), endOf(ply, rack, args.b)
    local ap, bp, t = num(args.ap, 1, 127), num(args.bp, 1, 127), str(args.type, 8)
    if not a or not b or not ap or not bp or not t or not NRACK.Cables[t] then return false, "Pick two ports and a cable." end
    local why = NRACK.CableProblem(a, ap, b, bp, t)
    if why then return false, why end
    local price = NRACK.Price(t) or NRACK.Cables[t].price
    local ok, why2 = charge(ply, price, "a " .. NRACK.Cables[t].name .. " cable")
    if not ok then return false, why2 end
    NRACK.Connect(a, ap, b, bp, t)
    return true, "Plugged in."
end

function A.unplug(ply, rack, nr, args)
    local e, p = endOf(ply, rack, args.ent), num(args.port, 1, 127)
    local c = e and p and NRACK.CableAt(e, p)
    if not c then return false, "No cable in that port." end
    NRACK.Unplug(c)
    return true, "Unplugged."
end

function A.simulateOutage(ply, rack, nr, args)
    local e = isExt(rack, args.ext)
    if not e then return false, "Pick a line." end
    if args.down == true then nr.wanDown[e.id] = true
    elseif nr.wanDown[e.id] == true then nr.wanDown[e.id] = nil end
    return true
end

function A.firmwareUpdate(ply, rack, nr, args)
    local d = devOf(rack, args.dev)
    if not d then return false, "Pick a device." end
    local id = tostring(d:EntIndex())
    local f = nr.firmware[id]
    if not f or f.ver == f.latest then return false, "Already up to date." end
    f.ver = f.latest
    nr.restarting[id] = CurTime() + 30
    NRACK.Econ.Log(nr, "good", "Firmware updated on " .. d:DisplayName())
    return true, d:DisplayName() .. " is restarting with the new firmware (30 s)."
end

-- New firmware comes out now and then, so updating stays a job.
timer.Create("nrack_firmware", 1800, 0, function()
    for _, rack in ipairs(ents.FindByClass("nrack_rack")) do
        local nr = rack.nr
        if nr then
            local ids = table.GetKeys(nr.firmware)
            local f = #ids > 0 and nr.firmware[ids[math.random(#ids)]]
            if f then
                local a, b, c = f.latest:match("(%d+)%.(%d+)%.(%d+)")
                if f.ver == f.latest then f.since = CurTime() end
                f.latest = a .. "." .. b .. "." .. (tonumber(c) + 1)
            end
        end
    end
end)
