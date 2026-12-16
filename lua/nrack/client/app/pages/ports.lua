-- Ports page: the patch screen, backup to the cable tool. Also defines NRACK.NP, helpers the network pages share
-- (ports, topology, internet, power, contracts); they are only used inside build(), so load order does not matter.
NRACK = NRACK or {}
local P = {}
NRACK.NP = P

local function tidy(x) return (string.format("%.1f", x):gsub("%.0$", "")) end

function P.state(ctx) return istable(ctx.S) and ctx.S or {} end
-- Every helper takes a possibly missing device: a stale or cross-rack id must not stop a page from drawing.
function P.def(d) return d and NRACK.Defs[d.def] or {} end
function P.name(d) return d and (d.name or P.def(d).name) or "Unknown device" end
function P.isExt(d) return P.def(d).ext == true end
function P.ports(d) return d and NRACK.Defs[d.def] and NRACK.Ports(d.def, d.parts and d.parts.nic or {}, d.wans) or {} end
function P.plug(conn) return conn == "sfp" and "SFP" or conn == "any" and "RJ45/SFP" or "RJ45" end
-- whether two ports take the same plug ("any" takes either)
function P.connFits(a, b) return a == b or a == "any" or b == "any" end
function P.speedTag(s) return s >= 1000 and (tidy(s / 1000) .. "G") or (s .. "M") end
function P.level(f) return f >= .98 and "bad" or f >= .8 and "warn" or "" end
function P.money(n) return NRACK.Fmt.money(n) end
function P.mbps(n) return NRACK.Fmt.mbps(n) end
function P.pct(f) return NRACK.Fmt.pct(f) end
function P.watts(n) return NRACK.Fmt.w(n) end
function P.mins(m)
    m = math.Round(m or 0)
    return m >= 60 and (math.floor(m / 60) .. " h " .. (m % 60) .. " min") or (m .. " min")
end
function P.rate(used, cap)
    if cap >= 10000 then return tidy(used / 1000) .. " / " .. tidy(cap / 1000) .. " Gbps" end
    return math.Round(used) .. " / " .. math.Round(cap) .. " Mbps"
end
function P.wallet()
    local p = LocalPlayer()
    return IsValid(p) and p.getDarkRPVar and p:getDarkRPVar("money") or math.huge
end
-- Ids are strings in the snapshot, but JSON can hand some back as numbers: compare as strings.
function P.dev(S, id)
    if id == nil then return end
    id = tostring(id)
    for _, d in ipairs(S.devs or {}) do if tostring(d.id) == id then return d end end
    for _, d in ipairs(S.ext or {}) do if tostring(d.id) == id then return d end end
end

-- The payload's WAN entries carry ids and keys (ext, def, plan key, cable type). Pages want the device, the plan table
-- and the cable with its speed, so resolve them once here.
function P.wans(S, R)
    local gw, out = P.gateway(S), {}
    for i, w in ipairs(R.wans or {}) do
        local id = tostring(w.ext or (w.e and w.e.id) or w.id or "")
        local e = P.dev(S, id) or { id = id, def = w.def or (w.e and w.e.def) or "wall" }
        local planKey = istable(w.plan) and nil or w.plan or (S.plans and S.plans[id])
        local plan = istable(w.plan) and w.plan or NRACK.Plans[planKey or ""] or NRACK.Plans[P.def(e).kind == "antenna" and "g5" or "cable"]
        local c
        if w.c then
            local ctype = istable(w.c) and w.c.type or w.c
            local gp = gw and P.ports(gw)[w.gwPort or 0]
            local ep = P.ports(e)[1]
            local cab = NRACK.Cables[ctype]
            c = { type = ctype, cap = istable(w.c) and w.c.cap or math.min(gp and gp.speed or math.huge, ep and ep.speed or math.huge, cab and cab.max or math.huge) }
        end
        out[i] = { n = w.n or i, e = e, plan = plan, planKey = planKey, c = c, gwPort = w.gwPort, up = w.up, down = w.down, ok = w.ok, used = w.used, active = w.active, reason = w.reason }
    end
    return out
end
function P.plabel(d, p)
    if not p then return "?" end
    if P.isExt(d) then return "Line" end
    if p.kind == "wan" then return "WAN " .. p.i end
    return NRACK.PortLabel(d.def, P.ports(d), p)
end
function P.cableAt(S, id, i)
    for _, c in ipairs(S.cables or {}) do
        if (c.a[1] == id and c.a[2] == i) or (c.b[1] == id and c.b[2] == i) then return c end
    end
end
function P.otherEnd(c, id, i) if c.a[1] == id and c.a[2] == i then return c.b end return c.a end
function P.endText(S, e)
    local d = P.dev(S, e[1]); if not d then return "Unknown" end
    local p = P.ports(d)[e[2]]; if not p then return "Unknown" end
    if P.isExt(d) then return P.name(d) end
    return P.name(d) .. (p.kind == "wan" and " " or " port ") .. P.plabel(d, p)
end
function P.link(R, c) return R.links and R.links[c.k or NRACK.LinkKey(c.a[1], c.b[1])] end
function P.use(R, c)
    local L = P.link(R, c)
    return { used = L and L.used or 0, cap = L and L.cap or c.cap or 0, n = L and L.n or 1 }
end
-- After JSON the active list holds copies, so match WANs by number, not by table identity.
function P.wanActive(R, w)
    if w.active ~= nil then return w.active == true end
    for _, a in ipairs(R.active or {}) do if a.n == w.n then return true end end
    return false
end
function P.gateway(S) for _, d in ipairs(S.devs or {}) do if P.def(d).kind == "gateway" then return d end end end
function P.neckText(S, R, k)
    local L = R.links and R.links[k]
    if not L then return "" end
    if k == "net" then
        local gw = P.gateway(S)
        if gw and (R.route or 0) < (R.netCap or 0) then return P.name(gw) .. " routing limit (" .. P.mbps(L.cap) .. (S.scan and " with threat scanning on)" or ")") end
        return "Internet upload (" .. P.mbps(L.cap) .. ")"
    end
    local a, b = P.dev(S, L.a), P.dev(S, L.b)
    return (a and P.name(a) or "?") .. " ↔ " .. (b and P.name(b) or "?") .. " (" .. L.n .. " cable" .. (L.n > 1 and "s" or "") .. ", " .. P.mbps(L.cap) .. ")"
end
-- Switch the app to another page; sel arrives as that page's ctx.page.sel.
function P.nav(ctx, id, sel) if ctx.go then ctx.go(id, sel) end end
-- Text docked TOP and wrapping unless another dock is given. Sizes in opts are design px (the components scale them).
function P.label(parent, text, o)
    o = o or {}
    o.text = text
    if o.dock == nil then o.dock = TOP o.wrap = o.wrap ~= false end
    return NRUI.Text(parent, o)
end
function P.gap(parent, px)
    local g = NRUI.Blank(parent)
    g:Dock(TOP)
    g:SetTall(NRUI.S(px or 12))
    return g
end
-- The kit's Combo takes raw pixels, unlike the scaled components.
function P.combo(parent, o)
    o.tall = NRUI.S(o.tall or 34)
    if o.margin then for i, v in ipairs(o.margin) do o.margin[i] = NRUI.S(v) end end
    if o.wide then o.wide = NRUI.S(o.wide) end
    return NRUI.Combo(parent, o)
end
function P.sc(n) return NRUI.S(n) end

---------------------------------------------------------------------------- patching rules (same as the draft)
-- WAN ports take only the ISP line or 5G antenna, and those plug only into WAN ports.
local function wanOK(d, p, t, q)
    if P.isExt(d) then return q.kind == "wan" and not P.isExt(t) end
    if P.isExt(t) then return p.kind == "wan" end
    return p.kind ~= "wan" and q.kind ~= "wan"
end
local function cableTypes(d, t, conn)
    local out = {}
    for _, k in ipairs(NRACK.CableOrder or table.GetKeys(NRACK.Cables)) do
        local c = NRACK.Cables[k]
        if (conn == "any" or c.conn == conn) and not (c.short and (P.isExt(d) or P.isExt(t))) then out[#out + 1] = k end
    end
    return out
end
local function freeMatches(S, d, p, t)
    local out = {}
    for _, q in ipairs(P.ports(t)) do
        local conn = p.conn == "any" and q.conn or p.conn
        if not P.cableAt(S, t.id, q.i) and P.connFits(p.conn, q.conn) and #cableTypes(d, t, conn) > 0 and wanOK(d, p, t, q) then out[#out + 1] = q end
    end
    return out
end
local function bestCable(types, speed)
    local sorted = table.Copy(types)
    table.sort(sorted, function(a, b) return NRACK.Price(a) < NRACK.Price(b) end)
    for _, k in ipairs(sorted) do if NRACK.Cables[k].max >= speed then return k end end
    local best = types[1]
    for _, k in ipairs(types) do if NRACK.Cables[k].max > NRACK.Cables[best].max then best = k end end
    return best
end

local function patchState(S, pg, d, p)
    local key = d.id .. ":" .. p.i
    local st = pg.patch
    if not st or st.key ~= key then st = { key = key } pg.patch = st end
    -- devices already cabled to this one first: a parallel cable is the usual fix for a full link
    local linked = {}
    for _, c in ipairs(S.cables or {}) do
        if c.a[1] == d.id then linked[c.b[1]] = true elseif c.b[1] == d.id then linked[c.a[1]] = true end
    end
    local targets = {}
    for _, t in ipairs(P.allDevs(S)) do
        if t.id ~= d.id and #freeMatches(S, d, p, t) > 0 then targets[#targets + 1] = t end
    end
    table.sort(targets, function(a, b) return (linked[a.id] and 1 or 0) > (linked[b.id] and 1 or 0) end)
    local t
    for _, x in ipairs(targets) do if x.id == st.to then t = x end end
    t = t or targets[1]
    st.to = t and t.id
    local qs = t and freeMatches(S, d, p, t) or {}
    local q
    for _, x in ipairs(qs) do if x.i == st.toPort then q = x end end
    q = q or qs[1]
    st.toPort = q and q.i
    local types = t and cableTypes(d, t, p.conn == "any" and q and q.conn or p.conn) or {}
    if not table.HasValue(types, st.type) then st.type = q and bestCable(types, math.min(p.speed, q.speed)) or nil end
    return st, targets, t, qs, q, types
end

function P.allDevs(S)
    local out = {}
    for _, d in ipairs(S.devs or {}) do if #P.ports(d) > 0 then out[#out + 1] = d end end
    for _, d in ipairs(S.ext or {}) do if #P.ports(d) > 0 then out[#out + 1] = d end end
    return out
end

local function limitText(S, c)
    local da, db = P.dev(S, c.a[1]), P.dev(S, c.b[1])
    local pa, pb = da and P.ports(da)[c.a[2]], db and P.ports(db)[c.b[2]]
    local cab = NRACK.Cables[c.type]
    if not pa or not pb then return "Unknown" end
    if cab.max < math.min(pa.speed, pb.speed) then return cab.name .. " cable" end
    if pa.speed == pb.speed then return "Port speed at both ends" end
    return P.endText(S, pa.speed < pb.speed and c.a or c.b)
end

-- Gateways with assignable WAN ports: LAN / WAN switch for a built-in port (only while nothing is plugged in).
local function roleRow(form, ctx, d, p, cabled)
    local def = NRACK.Defs[d.def]
    if not def or not def.wanPorts or P.isExt(d) then return end
    local builtIn = 0
    for _, x in ipairs(def.ports or {}) do builtIn = builtIn + x[3] end
    if p.i > builtIn then return end
    local wans = 0
    for _, q in ipairs(P.ports(d)) do if q.kind == "wan" then wans = wans + 1 end end
    P.label(form, "Port role", { color = "textDim", size = "small", margin = { 0, 0, 0, 4 } })
    if cabled then
        P.label(form, (p.kind == "wan" and "WAN" or "LAN") .. " · unplug the cable to change it", { margin = { 0, 0, 0, 12 } })
        return
    end
    local holder = vgui.Create("DPanel", form)
    holder.Paint = nil
    holder:Dock(TOP) holder:DockMargin(0, 0, 0, 6) holder:SetTall(NRUI.S(36))
    NRUI.Segmented(holder, { dock = LEFT, value = p.kind, options = { { "lan", "LAN" }, { "wan", "WAN" } },
        onChange = function(v) ctx.send("setPortRole", { ent = tonumber(d.id), port = p.i, wan = v == "wan" }) end })
    P.label(form, wans .. " of " .. def.wanPorts .. " WAN ports in use. A WAN port takes an ISP line, fiber point or 5G antenna.", { color = "textDim", size = "small", wrap = true, margin = { 0, 0, 0, 12 } })
end

local function connectedForm(form, ctx, S, R, d, p, c)
    local other = P.otherEnd(c, d.id, p.i)
    local u = P.use(R, c)
    local f = u.cap > 0 and u.used / u.cap or 0
    local od = P.dev(S, other[1])
    local ext = P.isExt(d) or (od and P.isExt(od))
    P.label(form, P.endText(S, { d.id, p.i }), { size = "sub", weight = 500 })
    NRUI.Status(form, { kind = "good", text = "Connected", dock = TOP, margin = { 0, 6, 0, 10 } })
    roleRow(form, ctx, d, p, true)
    local rows = {
        { "Connected to", P.endText(S, other) },
        { "Cable", NRACK.Cables[c.type].name },
        { "Link speed", P.mbps(c.cap or u.cap) },
        { "Limited by", limitText(S, c) },
    }
    if u.n > 1 then rows[#rows + 1] = { "Cables on this link", u.n .. ", " .. P.mbps(u.cap) .. " together" } end
    if ext and c.cap and u.cap < c.cap then rows[#rows + 1] = { "Internet plan", P.mbps(u.cap) .. " upload" } end
    rows[#rows + 1] = { "Traffic", { P.rate(u.used, u.cap) .. " · " .. P.pct(f), P.level(f) } }
    NRUI.KV(form, { rows = rows, dock = TOP })
    if f >= .8 and not ext then
        P.gap(form)
        NRUI.Alert(form, { kind = P.level(f), title = "This link is " .. P.pct(f) .. " full", dock = TOP,
            body = "A second cable between the same two devices adds its speed to this one." })
    end
    P.gap(form)
    NRUI.Btn(form, { text = "Unplug", kind = "danger", dock = TOP, onClick = function()
        NRUI.Confirm({ title = "Unplug " .. P.endText(S, { d.id, p.i }) .. "?", confirmText = "Unplug", danger = true,
            message = "The " .. NRACK.Cables[c.type].name .. " cable to " .. P.endText(S, other) .. " is removed. Anything that only reaches the network through it goes offline.",
            onConfirm = function() ctx.send("unplug", { ent = tonumber(d.id), port = p.i }) end })
    end })
end

local function freeForm(form, ctx, S, pg, d, p)
    P.label(form, P.endText(S, { d.id, p.i }), { size = "sub", weight = 500 })
    NRUI.Status(form, { kind = "", text = "Free", dock = TOP, margin = { 0, 6, 0, 10 } })
    roleRow(form, ctx, d, p, false)
    local st, targets, t, qs, q, types = patchState(S, pg, d, p)
    if #targets == 0 then
        NRUI.Empty(form, { title = "Nothing to plug in", dock = TOP,
            body = p.kind == "wan" and "The ISP wall port and 5G antenna are already plugged in."
                or ("No free " .. P.plug(p.conn) .. " port is left on any other device.") })
        return
    end
    local function field(label) P.label(form, label, { color = "textDim", size = "small", margin = { 0, 6, 0, 2 } }) end

    field("Connect to")
    local devOpts = {}
    for _, x in ipairs(targets) do devOpts[#devOpts + 1] = { label = P.name(x), value = x.id } end
    P.combo(form, { options = devOpts, value = P.name(t), dock = TOP, onSelect = function(v) st.to, st.toPort, st.type = v, nil, nil ctx.refresh() end })
    field("Port")
    local portOpts = {}
    for _, x in ipairs(qs) do portOpts[#portOpts + 1] = { label = P.plabel(t, x) .. " · " .. P.speedTag(x.speed) .. " " .. P.plug(x.conn), value = x.i } end
    P.combo(form, { options = portOpts, value = P.plabel(t, q) .. " · " .. P.speedTag(q.speed) .. " " .. P.plug(q.conn), dock = TOP,
        onSelect = function(v) st.toPort, st.type = v, nil ctx.refresh() end })
    field("Cable")
    local cabOpts, cabLabel = {}, ""
    for _, k in ipairs(types) do
        local l = NRACK.Cables[k].name .. " · " .. P.mbps(NRACK.Cables[k].max) .. " · " .. P.money(NRACK.Price(k))
        cabOpts[#cabOpts + 1] = { label = l, value = k }
        if k == st.type then cabLabel = l end
    end
    P.combo(form, { options = cabOpts, value = cabLabel, dock = TOP, onSelect = function(v) st.type = v ctx.refresh() end })

    local cab = st.type and NRACK.Cables[st.type]
    local speed = cab and math.min(p.speed, q.speed, cab.max) or 0
    local why = not cab and "" or cab.max < math.min(p.speed, q.speed) and ("limited by " .. cab.name)
        or p.speed == q.speed and "full port speed" or ("limited by " .. (p.speed < q.speed and "this port" or "the other port"))
    P.gap(form, 10)
    P.label(form, "Link speed: " .. P.mbps(speed) .. " (" .. why .. ")")
    local price = cab and NRACK.Price(st.type) or 0
    local broke = cab and P.wallet() < price
    if broke then P.label(form, "Not enough money: the cable costs " .. P.money(price) .. ".", { color = "error" }) end
    P.gap(form)
    NRUI.Btn(form, { text = "Connect · " .. P.money(price), kind = "primary", dock = TOP, disabled = not cab or broke, onClick = function()
        ctx.send("patch", { a = tonumber(d.id), ap = p.i, b = tonumber(t.id), bp = q.i, type = st.type })
        pg.patch = nil
    end })
end

if not (NRACK.App and NRACK.App.RegisterPage) then return end

-- scroll = false: the port list scrolls on its own while the faceplate and patch form stay put
NRACK.App.RegisterPage("ports", { title = "Ports", icon = "ports", order = 40, scroll = false, build = function(parent, ctx)
    local S, R, pg = P.state(ctx), ctx.R or {}, ctx.page
    local wrap = NRUI.Blank(parent)
    wrap:Dock(FILL)
    wrap:DockPadding(P.sc(20), P.sc(20), P.sc(20), P.sc(20))
    local all = P.allDevs(S)
    if #all == 0 then return NRUI.Empty(wrap, { title = "No devices with ports", body = "Install a gateway, switch or server first.", dock = FILL }) end
    if pg.sel then pg.dev, pg.port, pg.patch, pg.sel = pg.sel, nil, nil, nil end
    local d
    for _, x in ipairs(all) do if x.id == pg.dev then d = x end end
    d = d or all[1]
    pg.dev = d.id
    local ps = P.ports(d)
    local p
    for _, x in ipairs(ps) do if x.i == pg.port then p = x end end
    p = p or ps[1]
    pg.port = p.i
    local inUse = 0
    for _, x in ipairs(ps) do if P.cableAt(S, d.id, x.i) then inUse = inUse + 1 end end

    local head = NRUI.Blank(wrap)
    head:Dock(TOP)
    head:SetTall(P.sc(36))
    head:DockMargin(0, 0, 0, P.sc(12))
    P.label(head, "Device", { dock = LEFT, color = "textDim", margin = { 0, 0, 12, 0 } }):SizeToContentsX()
    local opts, cur = {}, ""
    for _, x in ipairs(all) do
        local l = P.name(x) .. (P.isExt(x) and " (outside the rack)" or (" · U" .. x.u))
        opts[#opts + 1] = { label = l, value = x.id }
        if x.id == d.id then cur = l end
    end
    P.combo(head, { options = opts, value = cur, dock = LEFT, wide = 340, onSelect = function(v) pg.dev, pg.port, pg.patch = v, nil, nil ctx.refresh() end })
    P.label(head, #ps .. " ports · " .. inUse .. " in use · click a port to patch it", { dock = FILL, color = "textDim", margin = { 16, 0, 0, 0 } })

    -- loops: a storm banner for the whole network (Spanning Tree itself has no UI: managed devices run it)
    local names = {}
    for _, x in ipairs(all) do names[x.id] = P.name(x) end
    for _, l in ipairs(R.loops or {}) do
        local ring = {}
        for i, id in ipairs(l.devs or {}) do ring[i] = names[id] or "?" end
        if l.storm then
            NRUI.Alert(wrap, { kind = "bad", dock = TOP, margin = { 0, 0, 0, 12 }, title = "Broadcast storm: " .. table.concat(ring, " ↔ "),
                body = "These cables form a loop and none of these devices runs Spanning Tree, so broadcasts circle forever and every link is flooded. Unplug one of these cables, or use a managed switch with STP on." })
        end
    end

    -- detail drawer on the right, full height, like the console's device panel
    local drawer = NRUI.SectionPanel(wrap, { title = "Patch", dock = RIGHT, wide = 380, margin = { 16, 0, 0, 0 }, grow = false })
    local form = NRUI.Scroll2(drawer, { dock = FILL })

    if not P.isExt(d) then
        local diag = NRUI.SectionPanel(wrap, { title = P.def(d).name, dock = TOP, margin = { 0, 0, 0, 12 } })
        -- tile size from the height the window really has (UI size changes it), so the port table keeps most of the page
        local sc = NRUI.Scale()
        local avail = math.min(ScrH() * .93, sc * 980) / sc - 150
        NRUI.PortDiagram(diag, { S = S, R = R, dev = d, selPort = p.i, neighbours = true, legend = true, maxTile = math.Clamp(math.floor(avail * .045), 22, 44), dock = TOP,
            onPort = function(i) pg.port, pg.patch = i, nil ctx.refresh() end })
    end

    local list = NRUI.SectionPanel(wrap, { title = "Ports on " .. P.name(d), dock = FILL })
    local scroll = NRUI.Scroll2(list, { dock = FILL })
    local rows = {}
    for _, q in ipairs(ps) do
        local c = P.cableAt(S, d.id, q.i)
        local u = c and P.use(R, c)
        rows[#rows + 1] = { q = q, c = c, u = u, f = u and u.cap > 0 and u.used / u.cap or 0 }
    end
    NRUI.Table(scroll, { dock = TOP, rows = rows, sub = true, selectedKey = p.i, key = function(r) return r.q.i end,
        onSelect = function(r) pg.port, pg.patch = r.q.i, nil ctx.refresh() end,
        columns = {
            { "Port", function(r) return { P.plabel(d, r.q), chip = r.c and (NRUI.SpeedInfo(r.c.cap or r.q.speed)) or NRUI.Theme.Color.panelHi } end, width = 96 },
            { "Speed", function(r) return P.speedTag(r.q.speed) .. " " .. P.plug(r.q.conn) end, width = 100 },
            { "Connected to", function(r) return r.c and P.endText(S, P.otherEnd(r.c, d.id, r.q.i)) or { "Free", NRUI.Theme.Color.textMuted } end },
            { "Cable", function(r) return r.c and NRACK.Cables[r.c.type].name or "" end, width = 80 },
            { "Use", function(r)
                if not r.c then return "" end
                local L = P.link(R, r.c)
                if L and L.storm then return { "Storm", "bad", sub = "broadcast loop" } end
                if L and L.blocked then return { "STP blocking", "warn", sub = "loop: spare link" } end
                return { P.pct(r.f) .. (P.level(r.f) == "bad" and " · full" or ""), P.level(r.f), sub = P.rate(r.u.used, r.u.cap), bar = r.f }
            end, width = 240, align = "r" },
        } })

    local c = P.cableAt(S, d.id, p.i)
    if c then connectedForm(form, ctx, S, R, d, p, c) else freeForm(form, ctx, S, pg, d, p) end
end })
