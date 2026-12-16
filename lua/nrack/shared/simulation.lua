-- Simulation: port of app.js sim(). Pure Lua (math/table/string only) so it can be tested anywhere.
-- state = { devs, ext, cables, contracts, plans, wanDown, wanMode, signal, scan, feed, breaker, miner, minerOn, restarting }
NRACK = NRACK or {}

local Fmt = {}
NRACK.Fmt = Fmt
local function round(n) return math.floor(n + 0.5) end
local function commas(n) local s = tostring(round(math.abs(n))); return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
function Fmt.money(n) return (n < 0 and "-$" or "$") .. commas(n) end
function Fmt.mbps(n)
    if n >= 1000 then local g = n / 1000; return (n % 1000 ~= 0 and string.format("%.1f", g):gsub("%.0$", "") or tostring(round(g))) .. " Gbps" end
    return round(n) .. " Mbps"
end
function Fmt.w(n) return n >= 1000 and string.format("%.2f kW", n / 1000) or round(n) .. " W" end
function Fmt.pct(f) return round(f * 100) .. "%" end

local H = {}
NRACK.SimHelpers = H
local function def(d) return NRACK.Defs[d.def] end
local function name(d) return d.name or def(d).name end
local function sum(t, f) local s = 0; for _, x in ipairs(t) do s = s + (f and f(x) or x) end return s end

function H.dev(state, id)
    for _, d in ipairs(state.devs) do if d.id == id then return d end end
    for _, d in ipairs(state.ext) do if d.id == id then return d end end
end
function H.capacity(state, d)
    local c = { cpu = 0, ram = 0, gpu = 0, disk = 0 }
    for t in pairs(c) do for _, k in ipairs(d.parts and d.parts[t] or {}) do c[t] = c[t] + NRACK.Part(t, k).v end end
    return c
end
function H.usedBy(state, d)
    local u = { cpu = 0, ram = 0, gpu = 0, disk = 0 }
    for _, c in ipairs(state.contracts) do
        if c.server == d.id then u.cpu = u.cpu + c.cores; u.ram = u.ram + c.ram; u.gpu = u.gpu + c.gu; u.disk = u.disk + c.tb end
    end
    return u
end
function H.fullW(state, d, parts)
    parts = parts or d.parts
    local w = def(d).w or 0
    for t, list in pairs(parts or {}) do if t ~= "psu" then for _, k in ipairs(list) do w = w + NRACK.Part(t, k).w end end end
    return w
end
function H.psuW(state, d, parts, mode)
    parts = parts or d.parts; mode = mode or d.psuMode
    local total, best = 0, 0
    for _, k in ipairs(parts and parts.psu or {}) do local v = NRACK.Part("psu", k).v; total = total + v; best = math.max(best, v) end
    return mode == "combined" and total or best
end
function H.cpuLoad(state, d)
    local cap = H.capacity(state, d).cpu
    if cap == 0 then return 0 end
    return math.min(1, H.usedBy(state, d).cpu / cap + ((state.miner and d.id == state.minerOn) and 0.38 or 0))
end
function H.startProblem(state, d)
    if def(d).kind ~= "server" then return "" end
    if #d.parts.cpu == 0 then return "No CPU fitted" end
    if #d.parts.psu == 0 then return "No power supply fitted" end
    local need, have = H.fullW(state, d), H.psuW(state, d)
    if need > have then
        return "Needs " .. Fmt.w(need) .. " at full load, supplies give " .. Fmt.w(have) .. ((d.psuMode == "redundant" and #d.parts.psu > 1) and " (redundant)" or "")
    end
    return ""
end
function H.running(state, d)
    return not def(d).ext and not state.breaker and H.startProblem(state, d) == "" and not (state.restarting and state.restarting[d.id])
end
function H.drawW(state, d)
    if not H.running(state, d) then return 0 end
    local base = def(d).w or 0
    local parts = H.fullW(state, d) - base
    return base + parts * (def(d).kind == "server" and (0.4 + 0.6 * H.cpuLoad(state, d)) or 0.7) -- parts idle at 40%
end

local function lkey(a, b) return a < b and (a .. "|" .. b) or (b .. "|" .. a) end
NRACK.LinkKey = lkey

function NRACK.Sim(state)
    local links, adj = {}, {}
    for _, c in ipairs(state.cables) do
        local A, B = H.dev(state, c.a[1]), H.dev(state, c.b[1])
        if A and B then
            local pa = NRACK.Ports(A.def, A.parts and A.parts.nic, A.wans)[c.a[2]]
            local pb = NRACK.Ports(B.def, B.parts and B.parts.nic, B.wans)[c.b[2]]
            if pa and pb then
                c.cap = math.min(pa.speed, pb.speed, NRACK.Cables[c.type].max); c.k = lkey(A.id, B.id)
                local L = links[c.k]
                if not L then L = { k = c.k, a = A.id, b = B.id, cap = 0, load = 0, used = 0, n = 0 }; links[c.k] = L end
                L.cap = L.cap + c.cap; L.n = L.n + 1
                if H.running(state, A) and H.running(state, B) then
                    adj[A.id] = adj[A.id] or {}; adj[B.id] = adj[B.id] or {}
                    table.insert(adj[A.id], { B.id, c.k }); table.insert(adj[B.id], { A.id, c.k })
                end
            end
        end
    end

    -- Loops: parallel cables between the same two devices are one link (aggregation), so a loop is a cycle over 3+ devices.
    -- Spanning tree from the gateway: every link outside it closes one loop. STP on any device of that loop blocks the
    -- closing link (the deepest of its loop, so the one furthest from the gateway); with no STP the whole network storms.
    -- shortcut: each closing link is judged on its own fundamental cycle, not full 802.1D port roles; fine for rack-sized networks
    local loops, blocked, stormNode = {}, {}, {}
    do
        local depth, parent, comp, order = {}, {}, {}, {}
        local function grow(r)
            depth[r] = 0
            local q, head = { r }, 1
            while q[head] do
                local x = q[head]; head = head + 1
                comp[x] = r; order[#order + 1] = x
                for _, e in ipairs(adj[x]) do
                    if depth[e[1]] == nil then depth[e[1]] = depth[x] + 1; parent[e[1]] = { x, e[2] }; q[#q + 1] = e[1] end
                end
            end
        end
        for _, d in ipairs(state.devs) do if def(d).kind == "gateway" and adj[d.id] then grow(d.id); break end end
        for _, d in ipairs(state.devs) do if adj[d.id] and depth[d.id] == nil then grow(d.id) end end
        local seenK, stormComp = {}, {}
        for _, x in ipairs(order) do
            for _, e in ipairs(adj[x]) do
                local y, k = e[1], e[2]
                local tree = (parent[y] and parent[y][2] == k) or (parent[x] and parent[x][2] == k)
                if not tree and not seenK[k] then
                    seenK[k] = true
                    local a, b2, pa, pb = x, y, { x }, { y }
                    while a ~= b2 do
                        if depth[a] >= depth[b2] then a = parent[a][1]; pa[#pa + 1] = a else b2 = parent[b2][1]; pb[#pb + 1] = b2 end
                    end
                    local devs = pa
                    for i = #pb, 1, -1 do if pb[i] ~= a then devs[#devs + 1] = pb[i] end end
                    local stp = false
                    for _, id in ipairs(devs) do local d = H.dev(state, id); if def(d).stp and d.stp ~= false then stp = true end end
                    if stp then blocked[k] = true; links[k].blocked = true else stormComp[comp[x]] = true end
                    loops[#loops + 1] = { devs = devs, blocked = stp and k or nil, storm = not stp }
                end
            end
        end
        for id, r in pairs(comp) do if stormComp[r] then stormNode[id] = true end end
        if next(blocked) then
            for id, list in pairs(adj) do
                local keep = {}
                for _, e in ipairs(list) do if not blocked[e[2]] then keep[#keep + 1] = e end end
                adj[id] = keep
            end
        end
    end

    local gw
    for _, d in ipairs(state.devs) do if def(d).kind == "gateway" and H.running(state, d) then gw = d; break end end
    local wans = {}
    for i, e in ipairs(state.ext) do
        -- a plan the config no longer has (removed or renamed) falls back to cable / 5G instead of stopping the rack
        local plan = NRACK.Plans[state.plans[e.id]] or (e.def == "ant" and NRACK.Plans.g5) or NRACK.Plans.cable or select(2, next(NRACK.Plans))
        local c
        if gw then for _, x in ipairs(state.cables) do if x.k == lkey(e.id, gw.id) then c = x; break end end end
        local sig = plan.wireless and state.signal or 1
        local cap = c and c.cap or 0
        wans[i] = { e = e, n = i, plan = plan, c = c, gwPort = c and (c.a[1] == gw.id and c.a[2] or c.b[2]),
            up = math.min(plan.up * sig, cap), down = math.min(plan.down * sig, cap), ok = c ~= nil and not (state.wanDown and state.wanDown[e.id]), used = 0 }
    end
    local active = {}
    for _, w in ipairs(wans) do
        if w.ok and (state.wanMode ~= "failover" or #active == 0) then active[#active + 1] = w end
    end
    local netCap = sum(active, function(w) return w.up end)
    local route = gw and def(gw).route[state.scan and 2 or 1] or 0
    if gw then links.net = { k = "net", a = gw.id, b = "net", cap = math.min(netCap, route), load = 0, used = 0, n = 1 } end

    local function bfs(from, to)
        if from == to then return {} end
        local prev, seen, q, head = {}, { [from] = true }, { from }, 1
        while q[head] do
            local x = q[head]; head = head + 1
            for _, e in ipairs(adj[x] or {}) do
                local y, k = e[1], e[2]
                if not seen[y] then
                    seen[y] = true; prev[y] = { x, k }
                    if y == to then
                        local p, z = {}, to
                        while prev[z] do table.insert(p, 1, prev[z][2]); z = prev[z][1] end
                        return p
                    end
                    q[#q + 1] = y
                end
            end
        end
    end

    local nas
    for _, d in ipairs(state.devs) do if def(d).kind == "nas" and H.running(state, d) then nas = d; break end end
    local flows = {}
    for _, c in ipairs(state.contracts) do
        local srv = H.dev(state, c.server)
        local on = srv and H.running(state, srv)
        for _, pair in ipairs({ { c.up, "net" }, { c.nas, "nas" } }) do
            local need, to = pair[1], pair[2]
            if need and need > 0 then
                local path
                if stormNode[srv and srv.id or ""] then on = false end -- broadcast storm: nothing gets through
                if on and to == "net" and gw and links.net.cap > 0 then
                    local p = bfs(srv.id, gw.id)
                    if p then p[#p + 1] = "net"; path = p end
                end
                if on and to == "nas" and nas then path = bfs(srv.id, nas.id) end
                flows[#flows + 1] = { c = c, need = need, to = to, path = path, got = 0, neck = nil, storm = stormNode[srv and srv.id or ""] or nil }
            end
        end
    end

    -- progressive filling: everyone grows together until their need is met or a link on their path is full
    local left = {}
    for k, L in pairs(links) do left[k] = L.cap end
    local act = {}
    for _, f in ipairs(flows) do if f.path then act[#act + 1] = f; for _, k in ipairs(f.path) do links[k].load = links[k].load + f.need end end end
    while #act > 0 do
        local cnt = {}
        for _, f in ipairs(act) do for _, k in ipairs(f.path) do cnt[k] = (cnt[k] or 0) + 1 end end
        local inc = math.huge
        for k, n in pairs(cnt) do inc = math.min(inc, left[k] / n) end
        for _, f in ipairs(act) do inc = math.min(inc, f.need - f.got) end
        for _, f in ipairs(act) do f.got = f.got + inc end
        for k, n in pairs(cnt) do left[k] = left[k] - inc * n end
        local nxt = {}
        for _, f in ipairs(act) do
            if f.need - f.got >= 1e-6 then
                local full
                for _, k in ipairs(f.path) do if left[k] < 1e-6 then full = k; break end end
                if full then f.neck = full else nxt[#nxt + 1] = f end
            end
        end
        act = nxt
    end
    for _, f in ipairs(flows) do for _, k in ipairs(f.path or {}) do links[k].used = links[k].used + f.got end end
    for _, c in ipairs(state.contracts) do
        c.flows = {}
        local offline, ok = false, true
        for _, f in ipairs(flows) do
            if f.c == c then
                c.flows[#c.flows + 1] = f
                if not f.path then offline = true end
                if f.got < f.need * 0.95 then ok = false end
            end
        end
        c.state = offline and "offline" or (ok and "ok" or "slow")
        c.reason = stormNode[c.server] and "Broadcast storm" or nil
    end
    local netUsed = links.net and links.net.used or 0
    for _, w in ipairs(wans) do
        local isActive = false
        for _, a in ipairs(active) do if a == w then isActive = true end end
        w.used = (isActive and netCap > 0) and netUsed * w.up / netCap or 0
        if w.c then local L = links[w.c.k]; L.used = w.used; L.load = w.used; L.cap = (w.up > 0) and w.up or L.cap end
    end
    -- a storm floods every link of its network, the gateway's internet link included
    local storm = next(stormNode) ~= nil
    if storm then
        for _, L in pairs(links) do
            if stormNode[L.a] or stormNode[L.b] then L.storm = true; L.used = L.cap; L.load = L.cap end
        end
    end
    local pw, hasUps, wh = {}, false, 0
    for _, d in ipairs(state.devs) do
        pw[#pw + 1] = { d = d, now = H.drawW(state, d), full = H.fullW(state, d) }
        if def(d).kind == "ups" then hasUps = true end
        wh = wh + (def(d).wh or 0)
    end
    return { links = links, wans = wans, active = active, netCap = netCap, route = route, gw = gw, nas = nas, flows = flows,
        pw = pw, total = sum(pw, function(x) return x.now end), feedW = NRACK.Feeds[state.feed][1], ups = hasUps and wh or 0,
        loops = loops, blocked = blocked, storm = storm, stormDevs = stormNode }
end

function H.neckText(state, R, k)
    local L = R.links[k]
    if not L then return "" end
    if k == "net" then
        return R.route < R.netCap and (name(R.gw) .. " routing limit (" .. Fmt.mbps(L.cap) .. " with threat scanning on)") or ("Internet upload (" .. Fmt.mbps(L.cap) .. ")")
    end
    return name(H.dev(state, L.a)) .. " <-> " .. name(H.dev(state, L.b)) .. " (" .. L.n .. " cable" .. (L.n > 1 and "s" or "") .. ", " .. Fmt.mbps(L.cap) .. ")"
end
function H.income(state)
    local s = 0
    for _, c in ipairs(state.contracts) do if c.state == "ok" then s = s + c.pay end end
    return s
end
function H.bills(state, R, kwhPrice)
    local net = 0
    for _, e in ipairs(state.ext) do local p = NRACK.Plans[state.plans[e.id]] net = net + (p and p.bill or 0) end
    return { internet = net * 12, power = R.total / 1000 * (kwhPrice or NRACK.KWH) }
end
