-- Hacking: attack another player's rack from a server with spare CPU/GPU in your own rack.
-- The owner is alerted and can block; on success the attacker steals, causes an outage or installs a miner.
-- Also the malware scan that finds miners, and the data the Security and Pentest pages show (net "nrack_trouble").
NRACK = NRACK or {}
NRACK.Attacks = NRACK.Attacks or {}         -- [victim rack] = { attacker, from, src, target, ends, def, phase, choiceUntil }
NRACK.HackCooldowns = NRACK.HackCooldowns or {} -- [victim rack] = { [attacker SteamID64] = CurTime until }
NRACK.LastAttack = NRACK.LastAttack or {}   -- [attacker SteamID64] = { phase, rack, owner, at } shown on the Pentest page for a minute

util.AddNetworkString("nrack_alert")
util.AddNetworkString("nrack_block")
util.AddNetworkString("nrack_trouble")
util.AddNetworkString("nrack_trouble_get")

local function cfg(k, d)
    local v = NRACK.GetConfig and NRACK.GetConfig(k)
    if v == nil then return d end
    return v
end
local function data(rack) return NRACK.RackData(rack) end
local function owner(rack) return NRACK.RackOwner(rack) end
local function log(nr, kind, text)
    nr.log[#nr.log + 1] = { t = os.date("%H:%M"), kind = kind, text = text }
    while #nr.log > 60 do table.remove(nr.log, 1) end
end
local function toast(ply, kind, title, body) if IsValid(ply) then NRACK.Toast(ply, kind, title, body) end end
local function devName(d) return d:GetLabel() ~= "" and d:GetLabel() or d:DefT().name end
NRACK.HackLog = log

-- Spare cores and GPU power of a mounted server, after its contracts (and a miner) take their share.
function NRACK.SpareCompute(nr, dev)
    local cpu, gpu = 0, 0
    for _, k in ipairs(dev.parts and dev.parts.cpu or {}) do cpu = cpu + NRACK.Part("cpu", k).v end
    for _, k in ipairs(dev.parts and dev.parts.gpu or {}) do gpu = gpu + NRACK.Part("gpu", k).v end
    local id = tostring(dev:EntIndex())
    for _, c in ipairs(nr.contracts or {}) do
        if c.server == id then cpu, gpu = cpu - (c.cores or 0), gpu - (c.gu or 0) end
    end
    if nr.miner and nr.minerOn == id then cpu = cpu - math.ceil(cpu * 0.38) end
    return math.max(0, cpu), math.max(0, gpu)
end

-- Servers in this rack that can run an attack: running, with spare CPU.
function NRACK.AttackSources(rack)
    local nr, out = data(rack), {}
    for _, d in SortedPairs(rack:Devices(), true) do
        if d:DefT().kind == "server" and d:GetPowered() then
            local cpu, gpu = NRACK.SpareCompute(nr, d)
            if cpu > 0 then out[#out + 1] = { id = tostring(d:EntIndex()), name = devName(d), cores = cpu, gpu = gpu, power = cpu + 4 * gpu } end
        end
    end
    return out
end

-- Defence 0-10: threat scanning 3, firewall appliance 3, firmware up to date 2, malware scan in the last 30 min 2.
function NRACK.Defence(rack, nr)
    nr = nr or data(rack)
    local hasFw = false
    for _, d in pairs(rack:Devices()) do if d:DefT().kind == "firewall" and d:GetPowered() then hasFw = true end end
    local total, fresh, oldest = 0, 0, 0
    for _, f in pairs(nr.firmware or {}) do
        total = total + 1
        if f.ver == f.latest then fresh = fresh + 1 else oldest = math.max(oldest, math.floor((CurTime() - (f.since or 0)) / 600)) end
    end
    local scanned = nr.lastScan and os.time() - nr.lastScan < 1800
    local parts = { nr.scan ~= false and 3 or 0, hasFw and 3 or 0, total > 0 and math.Round(2 * fresh / total) or 2, scanned and 2 or 0 }
    local text = (hasFw and "Firewall appliance" or "No firewall") .. (nr.scan ~= false and ", scanning on" or ", scanning off")
        .. (oldest > 0 and (", firmware " .. oldest .. " days old") or "")
    return { score = parts[1] + parts[2] + parts[3] + parts[4], parts = parts, fresh = fresh, total = total, hasFw = hasFw, text = text,
        lastScan = nr.lastScan and os.date("%H:%M", nr.lastScan) or nil }
end

function NRACK.AttackTime(def, power) return cfg("HackBaseTime", 30) + def * cfg("HackDefenceTime", 600) / math.max(1, power) end
function NRACK.MinerPay(def) return cfg("MinerPayBase", 6) + def * cfg("MinerPayPerDefence", 2) end

local function attackBy(ply)
    for _, a in pairs(NRACK.Attacks) do if a.attacker == ply then return a end end
end

-- Why ply cannot attack target, or nil.
function NRACK.AttackBlock(ply, rack, target)
    local o = owner(target)
    if target == rack or o == ply then return "That is your rack." end
    if not IsValid(o) then return "Its owner is offline." end
    if NRACK.Attacks[target] then return NRACK.Attacks[target].attacker == ply and "You are attacking it now." or "Someone is already attacking it." end
    local prot = target:GetCreationTime() + cfg("NewRackProtection", 1200) - CurTime()
    if prot > 0 then return "New rack protection: " .. math.ceil(prot / 60) .. " min left" end
    local cd = (NRACK.HackCooldowns[target] or {})[ply:SteamID64()]
    if cd and cd > CurTime() then return "You attacked this rack recently. Try again in " .. math.ceil((cd - CurTime()) / 60) .. " min" end
    local jobs = cfg("HackJobs", false)
    if istable(jobs) and #jobs > 0 then
        local t = RPExtraTeams and RPExtraTeams[ply:Team()]
        if not t or not table.HasValue(jobs, t.command) then return "Your job cannot hack." end
    end
end

-- The victim's alert: phase run | blocked | won | stopped.
local function alert(a, phase)
    local o = owner(a.target)
    if not IsValid(o) then return end
    net.Start("nrack_alert")
    net.WriteEntity(a.target)
    net.WriteString(phase)
    net.WriteString(IsValid(a.attacker) and a.attacker:Nick() or "Someone")
    net.WriteFloat(a.ends)
    net.WriteUInt(math.floor((data(a.target).uncollected or 0) * cfg("StealFraction", 0.3)), 32)
    net.Send(o)
end

-- Everything the Security and Pentest pages need for this player and rack.
function NRACK.TroublePayload(ply, rack)
    local nr, sid = data(rack), ply:SteamID64()
    local out = { defence = NRACK.Defence(rack, nr), sources = NRACK.AttackSources(rack), targets = {}, miners = {},
        scan = { ends = nr.scanEnds, total = cfg("ScanSeconds", 10), last = nr.lastScan and os.date("%H:%M", nr.lastScan),
            found = nr.miner and nr.minerFound or false } }
    if out.scan.found then
        local m = Entity(tonumber(nr.minerOn) or -1)
        out.scan.minerName = IsValid(m) and devName(m) or "a server"
        out.scan.since = nr.minerSince
    end
    local inc = NRACK.Attacks[rack]
    if inc then out.incoming = { attacker = IsValid(inc.attacker) and inc.attacker:Nick() or "Someone", ends = inc.ends, phase = inc.phase } end
    local a = attackBy(ply)
    if a and IsValid(a.target) then
        local tnr = data(a.target)
        out.attack = { phase = a.phase, rack = a.target:GetRackName(), owner = IsValid(owner(a.target)) and owner(a.target):Nick() or "?",
            started = a.started, ends = a.ends, choiceUntil = a.choiceUntil, steal = math.floor((tnr.uncollected or 0) * cfg("StealFraction", 0.3)),
            minerPay = NRACK.MinerPay(a.def), hasMiner = tnr.miner and true or false, outageMin = math.Round(cfg("OutageSeconds", 180) / 60) }
    elseif NRACK.LastAttack[sid] and CurTime() - NRACK.LastAttack[sid].at < 60 then
        out.attack = NRACK.LastAttack[sid]
    end
    for _, t in ipairs(ents.FindByClass("nrack_rack")) do
        if t ~= rack and owner(t) ~= ply then
            local tnr, o = data(t), owner(t)
            local D = NRACK.Defence(t, tnr)
            out.targets[#out.targets + 1] = { id = t:EntIndex(), rack = t:GetRackName(), owner = IsValid(o) and o:Nick() or "Offline",
                dist = math.Round(t:GetPos():Distance(rack:GetPos()) * 0.0254), def = D.score, defText = D.text,
                unc = math.floor(tnr.uncollected or 0), block = NRACK.AttackBlock(ply, rack, t) }
        end
        local tnr = data(t)
        if tnr.miner and tnr.minerBy == sid then
            local m = Entity(tonumber(tnr.minerOn) or -1)
            out.miners[#out.miners + 1] = { rack = t:GetRackName(), owner = IsValid(owner(t)) and owner(t):Nick() or "Offline",
                server = IsValid(m) and devName(m) or "?", pay = tnr.minerPay, since = tnr.minerSince }
        end
    end
    return out
end

function NRACK.SendTrouble(ply, rack)
    if not IsValid(ply) or not IsValid(rack) then return end
    local raw = util.Compress(util.TableToJSON(NRACK.TroublePayload(ply, rack)))
    net.Start("nrack_trouble")
    net.WriteEntity(rack)
    net.WriteUInt(#raw, 32)
    net.WriteData(raw, #raw)
    net.Send(ply)
end

local function finish(a, phase)
    NRACK.Attacks[a.target] = nil
    if IsValid(a.attacker) then
        local sid = a.attacker:SteamID64()
        NRACK.HackCooldowns[a.target] = NRACK.HackCooldowns[a.target] or {}
        NRACK.HackCooldowns[a.target][sid] = CurTime() + cfg("HackCooldown", 900)
        NRACK.LastAttack[sid] = { phase = phase, rack = IsValid(a.target) and a.target:GetRackName() or "?",
            owner = IsValid(owner(a.target)) and owner(a.target):Nick() or "?", at = CurTime() }
        NRACK.SendTrouble(a.attacker, a.from)
    end
end

function NRACK.BlockAttack(ply, target)
    local a = NRACK.Attacks[target]
    if not a or a.phase ~= "run" then return false, "There is no attack to block." end
    if owner(target) ~= ply and not NRACK.IsAdmin(ply) then return false, "That is not your rack." end
    log(data(target), "good", "Blocked an attack from " .. (IsValid(a.attacker) and a.attacker:Nick() or "someone"))
    if IsValid(a.from) then log(data(a.from), "bad", ply:Nick() .. " blocked your attack on " .. target:GetRackName()) end
    toast(a.attacker, "bad", "Attack blocked", ply:Nick() .. " blocked your attack on " .. target:GetRackName() .. ".")
    alert(a, "blocked")
    finish(a, "blocked")
    NRACK.SendTrouble(ply, target)
    return true, "Attack blocked"
end

local function startAttack(ply, rack, nr, args)
    local target = Entity(tonumber(args.target) or -1)
    if not IsValid(target) or target:GetClass() ~= "nrack_rack" then return false, "Pick a target rack." end
    if attackBy(ply) then return false, "You are already attacking a rack." end
    local why = NRACK.AttackBlock(ply, rack, target)
    if why then return false, why end
    local src
    for _, s in ipairs(NRACK.AttackSources(rack)) do if s.id == tostring(args.from) or not src then src = s end end
    if not src then return false, "No running server in this rack has spare CPU." end
    local tnr = data(target)
    local def = NRACK.Defence(target, tnr).score
    local a = { attacker = ply, from = rack, src = src.id, target = target, started = CurTime(), ends = CurTime() + NRACK.AttackTime(def, src.power), def = def, phase = "run" }
    NRACK.Attacks[target] = a
    log(nr, "warn", "Started an attack on " .. target:GetRackName() .. " from " .. src.name)
    log(tnr, "bad", "Attack started by " .. ply:Nick())
    alert(a, "run")
    NRACK.SendTrouble(ply, rack)
    return true, "Attack started on " .. target:GetRackName()
end

local function outcome(ply, rack, nr, args)
    local a = attackBy(ply)
    if not a or a.phase ~= "won" then return false, "You have no finished attack to use." end
    local target, tnr = a.target, data(a.target)
    local choice = args.choice
    if choice == "steal" then
        local amt = math.floor((tnr.uncollected or 0) * cfg("StealFraction", 0.3))
        tnr.uncollected = (tnr.uncollected or 0) - amt
        NRACK.Econ.Give(ply, amt)
        log(nr, "good", "Stole " .. NRACK.Fmt.money(amt) .. " from " .. target:GetRackName())
        log(tnr, "bad", "Hacker stole " .. NRACK.Fmt.money(amt) .. " of uncollected income")
    elseif choice == "outage" then
        local secs, gw = cfg("OutageSeconds", 180), nil
        for _, d in pairs(target:Devices()) do if d:DefT().kind == "gateway" then gw = d end end
        if not gw then return false, "They have no gateway to knock out." end
        tnr.restarting[tostring(gw:EntIndex())] = CurTime() + secs
        log(nr, "good", "Knocked " .. target:GetRackName() .. " offline for " .. math.Round(secs / 60) .. " min")
        log(tnr, "bad", "Hacker crashed the gateway: offline for " .. math.Round(secs / 60) .. " min")
        hook.Run("NRACK.RackChanged", target)
    elseif choice == "miner" then
        if tnr.miner then return false, "That rack already has a miner." end
        local best, bestCpu
        for _, d in pairs(target:Devices()) do
            if d:DefT().kind == "server" and d:GetPowered() then
                local cpu = NRACK.SpareCompute(tnr, d)
                if not best or cpu > bestCpu then best, bestCpu = d, cpu end
            end
        end
        if not best then return false, "They have no running server to hide a miner on." end
        tnr.miner, tnr.minerOn, tnr.minerFound = true, tostring(best:EntIndex()), false
        tnr.minerBy, tnr.minerByName, tnr.minerPay, tnr.minerSince, tnr.minerOwed = ply:SteamID64(), ply:Nick(), NRACK.MinerPay(a.def), os.date("%H:%M"), 0
        log(nr, "good", "Installed a miner on " .. target:GetRackName())
        log(tnr, "warn", "Attack from " .. ply:Nick() .. " finished before it was blocked")
    else
        return false, "Choose steal, outage or miner."
    end
    finish(a, "done")
    return true, "Done"
end

local function scan(ply, rack, nr)
    if nr.scanEnds and nr.scanEnds > CurTime() then return false, "A scan is already running." end
    local secs = cfg("ScanSeconds", 10)
    nr.scanEnds = CurTime() + secs
    timer.Simple(secs, function()
        if not IsValid(rack) then return end
        local n = data(rack)
        n.scanEnds, n.lastScan = nil, os.time()
        n.minerFound = n.miner and true or false
        local m = n.miner and Entity(tonumber(n.minerOn) or -1)
        log(n, n.miner and "bad" or "good", n.miner and ("Scan found a miner on " .. (IsValid(m) and devName(m) or "a server")) or "Scan found no problems")
        local o = owner(rack)
        toast(o, n.miner and "bad" or "good", n.miner and "Miner found" or "No problems found", n.miner and "Remove it on the Security page." or "Every device is clean.")
        NRACK.SendTrouble(o, rack)
    end)
    NRACK.SendTrouble(ply, rack)
    return true, "Scan started"
end

local function removeMiner(ply, rack, nr)
    if not (nr.miner and nr.minerFound) then return false, "No miner found. Run a scan first." end
    local by = nr.minerBy and player.GetBySteamID64(nr.minerBy)
    toast(by, "bad", "Miner removed", "Your miner on " .. rack:GetRackName() .. " was found and removed.")
    log(nr, "good", "Removed the miner")
    nr.miner, nr.minerOn, nr.minerFound, nr.minerBy, nr.minerByName, nr.minerPay, nr.minerSince, nr.minerOwed = nil, nil, nil, nil, nil, nil, nil, nil
    hook.Run("NRACK.RackChanged", rack)
    NRACK.SendTrouble(ply, rack)
    return true, "Miner removed"
end

-- Registered once every server file has loaded: the action framework may reset NRACK.Actions when it loads.
local function register()
    NRACK.Actions = NRACK.Actions or {}
    NRACK.Actions.attack = startAttack
    NRACK.Actions.attackOutcome = outcome
    NRACK.Actions.scan = scan
    NRACK.Actions.removeMiner = removeMiner
    NRACK.Actions.block = function(ply, rack) return NRACK.BlockAttack(ply, rack) end
    NRACK.Actions.stopAttack = function(ply)
        local a = attackBy(ply)
        if not a then return false, "You are not attacking." end
        alert(a, "stopped")
        finish(a, "stopped")
        return true, "Attack stopped"
    end
    if NRACK.Commands then
        NRACK.Commands.block = { admin = false, args = "", help = "Block the attack on your rack", run = function(ply)
            for target, a in pairs(NRACK.Attacks) do
                if owner(target) == ply then local _, msg = NRACK.BlockAttack(ply, target) ply:ChatPrint("[Neural Rack] " .. msg) return end
            end
            ply:ChatPrint("[Neural Rack] Nobody is attacking your racks.")
        end }
    end
end
register()
timer.Simple(0, register)

-- Block from the HUD alert (F6), from anywhere on the map.
net.Receive("nrack_block", function(_, ply)
    local target = net.ReadEntity()
    if IsValid(target) and target:GetClass() == "nrack_rack" then NRACK.BlockAttack(ply, target) end
end)

local lastGet = {}
net.Receive("nrack_trouble_get", function(_, ply)
    local rack = net.ReadEntity()
    if (lastGet[ply] or 0) > CurTime() then return end
    lastGet[ply] = CurTime() + 0.5
    if IsValid(rack) and rack:GetClass() == "nrack_rack" and NRACK.CanTouch(ply, rack) then NRACK.SendTrouble(ply, rack) end
end)

-- Attack clock: success, give-up and broken attacks (attacker left, source server off).
timer.Create("nrack_attacks", 0.5, 0, function()
    for target, a in pairs(NRACK.Attacks) do
        local src = Entity(tonumber(a.src) or -1)
        if not IsValid(target) or not IsValid(a.attacker) or not IsValid(a.from) or not IsValid(src) or not src:GetPowered() then
            if IsValid(a.attacker) then toast(a.attacker, "bad", "Attack stopped", "Your attack server went offline or the target is gone.") end
            alert(a, "stopped")
            finish(a, "stopped")
        elseif a.phase == "run" and CurTime() >= a.ends then
            a.phase, a.choiceUntil = "won", CurTime() + 60
            alert(a, "won")
            toast(a.attacker, "good", "You are in " .. target:GetRackName(), "Choose steal, outage or miner on the Pentest page within a minute.")
            NRACK.SendTrouble(a.attacker, a.from)
        elseif a.phase == "won" and CurTime() > a.choiceUntil then
            finish(a, "expired")
        end
    end
end)

-- Miners pay their installer every tick; they vanish with the server they run on.
hook.Add("NRACK.Tick", "nrack_miners", function(rack, nr)
    if not nr.miner then return end
    local m = Entity(tonumber(nr.minerOn) or -1)
    if not IsValid(m) or m:GetRack() ~= rack then nr.miner, nr.minerOn, nr.minerFound, nr.minerBy = nil, nil, nil, nil return end
    local now = CurTime()
    local dt = math.min(now - (nr.minerPaidAt or now), 30)
    nr.minerPaidAt = now
    if not m:GetPowered() then return end
    local by = player.GetBySteamID64(nr.minerBy or "")
    if not IsValid(by) or not by.addMoney then return end
    nr.minerOwed = (nr.minerOwed or 0) + (nr.minerPay or 0) * dt / 60
    local whole = math.floor(nr.minerOwed)
    if whole >= 1 then by:addMoney(whole) nr.minerOwed = nr.minerOwed - whole end
end)

hook.Add("PlayerDisconnected", "nrack_attacks", function(ply)
    for _, a in pairs(NRACK.Attacks) do if a.attacker == ply then alert(a, "stopped") finish(a, "stopped") end end
end)
