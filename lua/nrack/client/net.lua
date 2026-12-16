-- Client side of the runtime messages (RUNTIME_API.md 2). nrack_open is handled by the app shell.
NRACK = NRACK or {}
NRACK.ClientState = NRACK.ClientState or {}   -- [rackEntIndex] = { S, R, nr }
NRACK.Leds = NRACK.Leds or {}                 -- [entIndex][port] = 0 idle, 1 ok, 2 warn (>= 80 %), 3 full (>= 98 %), 4 STP blocking, 5 storm
NRACK.DevLoad = NRACK.DevLoad or {}           -- [entIndex] = CPU load 0..1 (power state is the device's GetPowered)
NRACK.RackInfo = NRACK.RackInfo or {}         -- [rackEntIndex] = income, paying, contracts, upUsed, upCap, upsMin, total, breaker, wans, perServer[id], disks[id], plateLine
local lastRaw = {}                            -- [rackEntIndex] = last state JSON, to skip identical updates
local byRack = {}                             -- [rackEntIndex] = entity indexes this rack last lit, to clear unplugged ports

function NRACK.SendAction(rack, name, args)
    net.Start("nrack_action")
    net.WriteEntity(rack)
    net.WriteString(name)
    net.WriteTable(args or {})
    net.SendToServer()
end

net.Receive("nrack_state", function()
    local rack = net.ReadEntity()
    local n = net.ReadUInt(32)
    local raw = util.Decompress(net.ReadData(n)) or ""
    if not IsValid(rack) then return end
    -- the same state again (an idle rack): nothing to redraw
    if lastRaw[rack:EntIndex()] == raw and NRACK.ClientState[rack:EntIndex()] then return end
    lastRaw[rack:EntIndex()] = raw
    local p = util.JSONToTable(raw)
    if not p then return end
    -- JSON turned id keys into numbers, so the server sent these as lists; rebuild the maps RUNTIME_API.md describes
    local function map(list, key, val)
        local m = {}
        for _, x in ipairs(list or {}) do m[tostring(x[key])] = val and x[val] or x end
        return m
    end
    p.R.pw = map(p.R.pw, "id")
    local function set(list) local m = {} for _, k in ipairs(list or {}) do m[tostring(k)] = true end return m end
    p.R.blocked, p.R.stormDevs, p.R.loops = set(p.R.blocked), set(p.R.stormDevs), p.R.loops or {}
    for _, l in ipairs(p.R.loops) do for i, id in ipairs(l.devs or {}) do l.devs[i] = tostring(id) end end
    p.nr.stp = map(p.nr.stp, "id", "on")
    p.nr.plans, p.nr.prio, p.nr.wanDown = map(p.nr.plans, "id", "plan"), map(p.nr.prio, "id", "level"), map(p.nr.wanDown, "id", "reason")
    p.nr.firmware, p.nr.unpaid = map(p.nr.firmware, "id"), map(p.nr.unpaid, "key", "amount")
    p.nr.restarting = set(p.nr.restarting)
    -- the pages read these rack settings from S, as the simulation does; the server sends them in nr
    for _, k in ipairs({ "wanMode", "scan", "feed", "breaker", "plans", "prio", "wanDown", "restarting", "stp" }) do
        if p.S[k] == nil then p.S[k] = p.nr[k] end
    end
    NRACK.ClientState[rack:EntIndex()] = p
    hook.Run("NRACK.StateUpdated", rack, p)
end)

net.Receive("nrack_leds", function()
    local rack = net.ReadEntity()
    local ri = IsValid(rack) and rack:EntIndex() or 0
    -- clear only the ports this rack lit: a shared fiber point also carries other racks' lines
    for _, k in ipairs(byRack[ri] or {}) do
        local l = NRACK.Leds[k[1]]
        if l then l[k[2]] = nil if next(l) == nil then NRACK.Leds[k[1]] = nil end end
    end
    local lit = {}
    local function set(e, port, lv)
        if not IsValid(e) then return end
        local idx = e:EntIndex()
        NRACK.Leds[idx] = NRACK.Leds[idx] or {}
        NRACK.Leds[idx][port] = lv
        lit[#lit + 1] = { idx, port }
    end
    for _ = 1, net.ReadUInt(10) do
        local a, ap, b, bp = net.ReadEntity(), net.ReadUInt(7), net.ReadEntity(), net.ReadUInt(7)
        local lv = net.ReadUInt(3) -- 0 idle, 1 ok, 2 >= 80 %, 3 full, 4 STP blocking, 5 broadcast storm
        set(a, ap, lv) set(b, bp, lv)
    end
    for _ = 1, net.ReadUInt(8) do
        local e, on, load = net.ReadEntity(), net.ReadBool(), net.ReadUInt(7)
        if IsValid(e) then NRACK.DevLoad[e:EntIndex()] = load / 100 end
    end
    byRack[ri] = lit
    local info = util.JSONToTable(net.ReadString() or "")
    if info then
        local per, disks = {}, {}
        for _, x in ipairs(info.perServer or {}) do per[tostring(x.id)] = x.n end
        for _, x in ipairs(info.disks or {}) do disks[tostring(x.id)] = x.n end
        info.perServer, info.disks = per, disks
        NRACK.RackInfo[ri] = info
    end
end)

local KIND = { success = "success", good = "success", error = "error", bad = "error", warn = "warn", info = "info" }
net.Receive("nrack_toast", function()
    local kind, title, body = net.ReadString(), net.ReadString(), net.ReadString()
    local text = body ~= "" and (title ~= "" and title .. ". " .. body or body) or title
    if NRUI and NRUI.Toast then
        if body ~= "" and title ~= "" then NRUI.Toast(body, KIND[kind] or "info", 6, title) else NRUI.Toast(text, KIND[kind] or "info", 5) end
    else notification.AddLegacy(text, KIND[kind] == "error" and NOTIFY_ERROR or NOTIFY_GENERIC, 5) end
end)
