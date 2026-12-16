-- Topology page: the network as a tree from the internet down, fitted to the panel. Rounded cards for devices,
-- thick links coloured by use with traffic dots flowing up towards the internet, bandwidth chips on each drop,
-- STP blocking and broadcast storms (R.blocked / R.loops from shared/simulation.lua), loop-closing cables as
-- curved links, and the port view of the hovered device.
if not (NRACK.App and NRACK.App.RegisterPage) then return end

local PASSIVE = { patch = true, blank = true, pdu = true, ups = true, battery = true, display = true }
local NW, NH, NETW, NETH, HGAP, VGAP = 184, 64, 240, 50, 28, 70 -- design px: card, internet pill, gaps
local DOT = Color(255, 255, 255, 215)

local function setc(c, a) surface.SetDrawColor(c.r, c.g, c.b, a or c.a or 255) end -- colours may be plain tables

local function wanOf(R, id)
    for _, w in ipairs(R.wans or {}) do if tostring(w.ext or (w.e and w.e.id)) == tostring(id) then return w end end
end

local function nodeStatus(P, S, R, nr, d)
    if P.isExt(d) then
        local w = wanOf(R, d.id)
        if not w or not (w.c or w.gwPort) then return "", "Not plugged in" end
        if (nr.wanDown or {})[d.id] or w.ok == false then return "bad", "Down" end
        return P.wanActive(R, w) and "good" or "", P.wanActive(R, w) and "Active" or "Standby"
    end
    if (nr.restarting or {})[d.id] then return "warn", "Restarting" end
    if nr.breaker then return "bad", "No power" end
    if d.running == false or NRACK.App.Problem(S, d) ~= "" then return "bad", "Offline" end
    return "good", "Running"
end

-- Tree: gateway at the top, each device under the first neighbour found one hop closer. Cables that close a
-- loop are kept apart (extra) so they can be drawn as curved links.
local function tree(P, S)
    local ids, adj, nodes = {}, {}, {}
    for _, d in ipairs(S.devs or {}) do if not PASSIVE[P.def(d).kind] and #P.ports(d) > 0 then ids[d.id] = d nodes[#nodes + 1] = d end end
    for _, d in ipairs(S.ext or {}) do ids[d.id] = d end
    for _, c in ipairs(S.cables or {}) do
        local a, b = c.a[1], c.b[1]
        if ids[a] and ids[b] and a ~= b then
            adj[a] = adj[a] or {} adj[a][b] = true
            adj[b] = adj[b] or {} adj[b][a] = true
        end
    end
    local gw = P.gateway(S)
    local kids, depth, wans, parent = {}, {}, {}, {}
    if gw and ids[gw.id] then
        depth[gw.id] = 0
        local q, head = { gw.id }, 1
        while q[head] do
            local x = q[head]
            head = head + 1
            for y in SortedPairs(adj[x] or {}) do
                if depth[y] == nil then
                    if P.isExt(ids[y]) then
                        if x == gw.id and not parent[y] then wans[#wans + 1] = ids[y] parent[y] = x end
                    else
                        depth[y], parent[y] = depth[x] + 1, x
                        kids[x] = kids[x] or {}
                        table.insert(kids[x], ids[y])
                        q[#q + 1] = y
                    end
                end
            end
        end
    end
    local extra = {}
    for a, nb in SortedPairs(adj) do
        for b in SortedPairs(nb) do
            if a < b and depth[a] and depth[b] and parent[a] ~= b and parent[b] ~= a then extra[#extra + 1] = { a, b } end
        end
    end
    local loose = {}
    for _, d in ipairs(nodes) do if depth[d.id] == nil then loose[#loose + 1] = d end end
    return { gw = gw, kids = kids, wans = wans, loose = loose, byId = ids, parent = parent, extra = extra }
end

local function linkOf(R, a, b) return R.links and R.links[NRACK.LinkKey(a, b)] end

---------------------------------------------------------------- geometry (flat point lists {x1, y1, x2, y2, ...})
local function push(p, x, y)
    local n = #p
    if n >= 2 and math.abs(p[n - 1] - x) < 0.5 and math.abs(p[n] - y) < 0.5 then return end
    p[n + 1], p[n + 2] = x, y
end

-- Orthogonal path with its corners rounded (radius r).
local function rounded(pts, r)
    local out, n = {}, #pts / 2
    push(out, pts[1], pts[2])
    for i = 2, n - 1 do
        local ax, ay, bx, by, cx, cy = pts[i * 2 - 3], pts[i * 2 - 2], pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
        local l1 = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
        local l2 = math.sqrt((cx - bx) ^ 2 + (cy - by) ^ 2)
        local rr = math.min(r, l1 / 2, l2 / 2)
        if rr < 1 then
            push(out, bx, by)
        else
            local sx, sy = bx - (bx - ax) / l1 * rr, by - (by - ay) / l1 * rr
            local ex, ey = bx + (cx - bx) / l2 * rr, by + (cy - by) / l2 * rr
            for s = 0, 6 do
                local t = s / 6
                local u = 1 - t
                push(out, u * u * sx + 2 * u * t * bx + t * t * ex, u * u * sy + 2 * u * t * by + t * t * ey)
            end
        end
    end
    push(out, pts[#pts - 1], pts[#pts])
    return out
end

local function bezier(x0, y0, x1, y1, x2, y2, x3, y3)
    local out = {}
    for s = 0, 20 do
        local t = s / 20
        local u = 1 - t
        push(out, u ^ 3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t ^ 3 * x3, u ^ 3 * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t ^ 3 * y3)
    end
    return out
end

-- Thick segment as a clockwise quad, stretched half a width at both ends so joints leave no gaps.
local function quad(out, x1, y1, x2, y2, w)
    local dx, dy = x2 - x1, y2 - y1
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 0.01 then return end
    local h = w / 2
    local ux, uy = dx / l * h, dy / l * h
    local nx, ny = -uy, ux
    out[#out + 1] = { { x = x1 - ux - nx, y = y1 - uy - ny }, { x = x2 + ux - nx, y = y2 + uy - ny },
        { x = x2 + ux + nx, y = y2 + uy + ny }, { x = x1 - ux + nx, y = y1 - uy + ny } }
end

local function strip(p, w)
    local out = {}
    for i = 1, #p - 3, 2 do quad(out, p[i], p[i + 1], p[i + 2], p[i + 3], w) end
    return out
end

local function dashes(p, w, on, off)
    local out, drawing, left = {}, true, on
    for i = 1, #p - 3, 2 do
        local x1, y1, x2, y2 = p[i], p[i + 1], p[i + 2], p[i + 3]
        local l = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        local at = 0
        while at < l do
            local step = math.min(left, l - at)
            if drawing then quad(out, x1 + (x2 - x1) * at / l, y1 + (y2 - y1) * at / l, x1 + (x2 - x1) * (at + step) / l, y1 + (y2 - y1) * (at + step) / l, w * .8) end
            at, left = at + step, left - step
            if left <= 0 then drawing = not drawing left = drawing and on or off end
        end
    end
    return out
end

local function lengths(p)
    local cl, total = { 0 }, 0
    for i = 1, #p - 3, 2 do
        total = total + math.sqrt((p[i + 2] - p[i]) ^ 2 + (p[i + 3] - p[i + 1]) ^ 2)
        cl[#cl + 1] = total
    end
    return cl, total
end

-- Point at distance s along p (cl from lengths).
local function at(p, cl, s)
    for i = 2, #cl do
        if s <= cl[i] or i == #cl then
            local seg = cl[i] - cl[i - 1]
            local f = seg > 0 and math.Clamp((s - cl[i - 1]) / seg, 0, 1) or 0
            local j = (i - 1) * 2 - 1
            return p[j] + (p[j + 2] - p[j]) * f, p[j + 1] + (p[j + 3] - p[j + 1]) * f
        end
    end
    return p[1], p[2]
end

local function drawPolys(polys)
    for i = 1, #polys do surface.DrawPoly(polys[i]) end
end

---------------------------------------------------------------- layout: everything in panel pixels, cached per size
local function build(P, S, R, nr, T, W, H)
    local C, sc = NRUI.Theme.Color, NRUI.Scale()
    local slot = NW + HGAP
    local function leaves(id)
        local k = T.kids[id]
        if not k then return 1 end
        local n = 0
        for _, c in ipairs(k) do n = n + leaves(c.id) end
        return n
    end
    local hasNet = #T.wans > 0
    local wanY = NETH + VGAP
    local gwY = hasNet and (wanY + NH + VGAP) or 0
    local pos = {}
    local function place(id, left, dpt)
        local k, y = T.kids[id], gwY + dpt * (NH + VGAP)
        if not k then pos[id] = { x = left + slot / 2, y = y } return slot end
        local w, first, last = 0
        for _, c in ipairs(k) do
            w = w + place(c.id, left + w, dpt + 1)
            first = first or pos[c.id].x
            last = pos[c.id].x
        end
        pos[id] = { x = (first + last) / 2, y = y }
        return w
    end
    place(T.gw.id, 0, 0)
    local gx = pos[T.gw.id].x
    if hasNet then
        pos.net = { x = gx, y = 0 }
        for i, d in ipairs(T.wans) do pos[d.id] = { x = gx + (i - (#T.wans + 1) / 2) * slot, y = wanY } end
    end
    local minX, maxX, maxY = math.huge, -math.huge, 0
    for id, p in pairs(pos) do
        local hw = (id == "net" and NETW or NW) / 2
        minX, maxX = math.min(minX, p.x - hw), math.max(maxX, p.x + hw)
        maxY = math.max(maxY, p.y + (id == "net" and NETH or NH))
    end

    -- fit to the panel: as large as it allows, capped a little above the UI scale so small networks stay tidy
    local m = NRUI.S(28)
    local k = math.min(sc * 1.15, (W - 2 * m) / math.max(1, maxX - minX), (H - 2 * m) / math.max(1, maxY))
    k = math.max(k, sc * .35)
    local ox = (W - (maxX - minX) * k) / 2 - minX * k
    local oy = math.max(m, (H - maxY * k) / 2)
    local function X(x) return ox + x * k end
    local function Y(y) return oy + y * k end
    local f = k / sc -- font sizes are design px; NRUI.F multiplies by the UI scale again
    local lw = math.max(2, math.Round(3 * k))
    local c = {
        k = k, lw = lw, nodes = {}, links = {}, byChild = {}, wanLinks = {}, junctions = {},
        fName = NRUI.F(15 * f, 600), fSub = NRUI.F(12 * f), fChip = NRUI.F(11.5 * f, 500), dotR = math.max(2, 3 * k),
    }

    -- stormy loops: link a|b storms when both ends are in the same storming loop
    local storms = {}
    for _, lp in ipairs(R.loops or {}) do
        if lp.storm then
            local set = {}
            for _, id in ipairs(lp.devs or {}) do set[id] = true end
            storms[#storms + 1] = set
        end
    end
    local function stormy(a, b)
        for _, set in ipairs(storms) do if set[a] and set[b] then return true end end
        return false
    end

    local function chip(text, x, y, col)
        surface.SetFont(c.fChip)
        local tw, th = surface.GetTextSize(text)
        local w, h = tw + math.Round(14 * k), th + math.Round(6 * k)
        return { text = text, x = math.Round(x - w / 2), y = math.Round(y - h / 2), w = w, h = h, col = col }
    end

    -- one link: path p (upper node first), state from the sim
    local function link(p, o)
        local L = { p = p, col = o.col, storm = o.storm, frac = o.frac or 0, chip = o.chip }
        L.polys = o.dashed and dashes(p, lw, math.Round(9 * k), math.Round(6 * k)) or strip(p, o.double and lw * 2.4 or lw)
        if o.double and not o.dashed then L.inner = strip(p, math.max(1, lw * .7)) end
        L.hl = strip(p, lw + math.max(2, math.Round(2 * k)))
        L.cl, L.len = lengths(p)
        if o.flow and (o.frac or 0) > 0 then
            L.dots = 2 + math.floor(math.Clamp(o.frac, 0, 1) * 4)
            L.speed = (40 + 140 * math.Clamp(o.frac, 0, 1)) * k
        end
        c.links[#c.links + 1] = L
        return L
    end

    local function linkState(a, b)
        local Lk = linkOf(R, a, b)
        local key = NRACK.LinkKey(a, b)
        local used, cap = Lk and Lk.used or 0, Lk and Lk.cap or 0
        local fr = cap > 0 and used / cap or 0
        local blocked = R.blocked and R.blocked[key]
        local storm = stormy(a, b)
        local col = storm and C.error or blocked and C.warn or used > 0 and NRUI.LevelColor(fr) or C.textMuted
        local text = blocked and "STP blocking" or storm and "Broadcast storm"
            or (Lk and (P.rate(used, cap) .. ((Lk.n or 1) > 1 and ("  ×" .. Lk.n) or "")) or nil)
        return { col = col, frac = fr, dashed = blocked, storm = storm, double = Lk and (Lk.n or 1) > 1, flow = not blocked and not storm, text = text }
    end

    -- tree links: stub down from the parent, along a bus, down to the child; chip on the drop
    local function walk(pid)
        local kids = T.kids[pid]
        if not kids then return end
        local pp = pos[pid]
        local px, pb = X(pp.x), Y(pp.y + NH)
        local by = math.Round((pb + Y(pos[kids[1].id].y)) / 2)
        if #kids > 1 then c.junctions[#c.junctions + 1] = { px, by } end
        for _, kd in ipairs(kids) do
            local cp = pos[kd.id]
            local cx, ct = X(cp.x), Y(cp.y)
            local pts = {}
            push(pts, px, pb) push(pts, px, by) push(pts, cx, by) push(pts, cx, ct)
            local st = linkState(pid, kd.id)
            st.chip = st.text and chip(st.text, cx, (by + ct) / 2, st.col)
            c.byChild[kd.id] = link(rounded(pts, 12 * k), st)
            walk(kd.id)
        end
    end
    walk(T.gw.id)

    -- internet → WAN sources → gateway
    if hasNet then
        local nx, nb = X(pos.net.x), Y(NETH)
        local gt = Y(gwY)
        local by1 = math.Round((nb + Y(wanY)) / 2)
        local by2 = math.Round((Y(wanY + NH) + gt) / 2)
        if #T.wans > 1 then c.junctions[#c.junctions + 1] = { nx, by1 } c.junctions[#c.junctions + 1] = { X(gx), by2 } end
        for _, d in ipairs(T.wans) do
            local w = wanOf(R, d.id)
            local active = w and P.wanActive(R, w)
            local down = (nr.wanDown or {})[d.id] or (w and w.ok == false)
            local fr = active and w.up and w.up > 0 and (w.used or 0) / w.up or 0
            local col = down and C.error or active and ((w.used or 0) > 0 and NRUI.LevelColor(fr) or C.series1) or C.textMuted
            local wx = X(pos[d.id].x)
            local text = down and "Down" or not w and "Not plugged in" or active and ("Active · " .. P.rate(w.used or 0, w.up or 0)) or "Standby"
            local p1 = {}
            push(p1, nx, nb) push(p1, nx, by1) push(p1, wx, by1) push(p1, wx, Y(wanY))
            local p2 = {}
            push(p2, wx, Y(wanY + NH)) push(p2, wx, by2) push(p2, X(gx), by2) push(p2, X(gx), gt)
            local o = { col = col, frac = fr, dashed = not active, flow = active }
            o.chip = chip(text, wx, (by1 + Y(wanY)) / 2, col)
            local a = link(rounded(p1, 12 * k), o)
            o.chip = nil
            local b = link(rounded(p2, 12 * k), o)
            c.wanLinks[#c.wanLinks + 1] = { id = d.id, active = active, a = a, b = b }
        end
    end

    -- cables that close a loop: a curve between the two cards, bulging above them
    for _, e in ipairs(T.extra) do
        local A, B = pos[e[1]], pos[e[2]]
        if A and B then
            if B.x < A.x then A, B = B, A end
            local ax, ay, bx, byy = X(A.x + NW / 2), Y(A.y + NH / 2), X(B.x - NW / 2), Y(B.y + NH / 2)
            if math.abs(A.x - B.x) < 1 then ax, bx = X(A.x + NW / 2), X(B.x + NW / 2) end -- stacked: both on the right
            local lift = (34 + math.abs(A.y - B.y) * .25) * k
            local bend = math.abs(A.x - B.x) < 1 and 60 * k or 0
            local pts = bezier(ax, ay, ax + bend + (bx - ax) * .3, ay - lift, bx + bend - (bx - ax) * .3, byy - lift, bx, byy)
            local st = linkState(e[1], e[2])
            local cl, tot = lengths(pts)
            local mx, my = at(pts, cl, tot / 2)
            st.chip = st.text and chip(st.text, mx, my, st.col)
            link(pts, st)
        end
    end

    -- cards
    for id, p in pairs(pos) do
        local n = { id = id, x = X(p.x - (id == "net" and NETW or NW) / 2), y = Y(p.y), w = (id == "net" and NETW or NW) * k, h = (id == "net" and NETH or NH) * k }
        if id == "net" then
            local down = 0
            for _, a in ipairs(R.active or {}) do down = down + (a.down or 0) end
            n.icon, n.name, n.sub, n.kind = "internet", "Internet", P.mbps(R.netCap or 0) .. " up · " .. P.mbps(down) .. " down", (R.netCap or 0) > 0 and "good" or "bad"
        else
            local d = T.byId[id]
            local kind, word = nodeStatus(P, S, R, nr, d)
            n.d, n.kind, n.sub = d, kind, word
            n.icon = NRUI.KindIcon[P.def(d).kind] or "server"
            n.name = P.name(d)
        end
        local ac = n.kind == "" and C.textMuted or NRUI.KindColor(n.kind)
        n.accent, n.tint = ac, Color(ac.r, ac.g, ac.b, 36)
        local box = (n.h - 16 * k)
        n.box = box
        local textW = n.w - box - 34 * k
        n.nameFit = NRUI.FitText(n.name, c.fName, textW)
        n.subFit = NRUI.FitText(n.sub, c.fSub, textW - 12 * k)
        c.nodes[#c.nodes + 1] = n
    end
    return c
end

-- Hovered card → the links up to the internet, highlighted.
local function hoverChain(T, c, id, fn)
    local guard = 0
    while id and guard < 64 do
        guard = guard + 1
        local L = c.byChild[id]
        if L then fn(L) end
        for _, wl in ipairs(c.wanLinks) do
            if wl.id == id or (id == T.gw.id and wl.active) then fn(wl.a) fn(wl.b) end
        end
        if id == T.gw.id then return end
        id = T.parent[id]
    end
end

NRACK.App.RegisterPage("topology", { title = "Topology", icon = "topology", order = 50, scroll = false, build = function(parent, ctx)
    local P = NRACK.NP
    local S, R, nr = P.state(ctx), ctx.R or {}, ctx.nr or {}
    local T = tree(P, S)
    local C = NRUI.Theme.Color
    if not T.gw then
        return NRUI.Empty(parent, { title = "No gateway in this rack", body = "Buy a gateway in F4 and cable your switches to it.", dock = FILL })
    end
    local anyBlocked = R.blocked and next(R.blocked) ~= nil
    local box = NRUI.SectionPanel(parent, { title = "Topology", dock = FILL, right = function(h)
        local items = { { name = "Under 80% full", color = NRUI.LevelColor(0) }, { name = "80% or more", color = NRUI.LevelColor(.85) },
            { name = "Full", color = NRUI.LevelColor(1) }, { name = "Idle or standby", color = C.textMuted } }
        if anyBlocked then items[#items + 1] = { name = "STP blocking", color = C.warn } end
        NRUI.Legend(h, { dock = RIGHT, items = items }):SetWide(P.sc(anyBlocked and 560 or 460))
    end })

    -- broadcast storm banner, named by the devices around each loop
    local stormText = {}
    for _, lp in ipairs(R.loops or {}) do
        if lp.storm then
            local names = {}
            for _, id in ipairs(lp.devs or {}) do local d = T.byId[id] names[#names + 1] = d and P.name(d) or id end
            stormText[#stormText + 1] = table.concat(names, " ↔ ")
        end
    end
    if #stormText > 0 then
        local b = vgui.Create("DPanel", box)
        b:Dock(TOP) b:SetTall(P.sc(42)) b:DockMargin(0, 0, 0, P.sc(8))
        local text = "Broadcast storm: " .. table.concat(stormText, "  ·  ") .. ". Unplug one of these cables or turn on STP on a managed switch."
        local font = NRUI.Font("body", 600)
        b.Paint = function(self, w, h)
            local a = 150 + 70 * math.abs(math.sin(RealTime() * 3))
            draw.RoundedBox(P.sc(6), 0, 0, w, h, Color(C.error.r, C.error.g, C.error.b, 40))
            setc(C.error, a) surface.DrawRect(0, 0, P.sc(4), h)
            NRUI.DrawIcon("warning", P.sc(14), h / 2 - P.sc(9), P.sc(18), C.error)
            draw.SimpleText(NRUI.FitText(text, font, w - P.sc(60)), font, P.sc(42), h / 2, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end

    -- devices with no path to the gateway, as greyed cards
    if #T.loose > 0 then
        local strip_ = vgui.Create("DPanel", box)
        strip_:Dock(BOTTOM) strip_:SetTall(P.sc(78)) strip_:DockMargin(0, P.sc(8), 0, 0)
        local fT, fN = NRUI.Font("small", 600), NRUI.Font("small")
        strip_.Paint = function(self, w, h)
            draw.SimpleText("Not connected to the gateway", fT, 0, 0, C.warn)
            local x, cw, ch = 0, P.sc(170), P.sc(44)
            for _, d in ipairs(T.loose) do
                if x + cw > w then break end
                draw.RoundedBox(P.sc(6), x, P.sc(24), cw, ch, C.panelAlt)
                NRUI.DrawIcon(NRUI.KindIcon[P.def(d).kind] or "server", x + P.sc(10), P.sc(24) + ch / 2 - P.sc(11), P.sc(22), C.textMuted)
                draw.SimpleText(NRUI.FitText(P.name(d), fN, cw - P.sc(50)), fN, x + P.sc(40), P.sc(24) + ch / 2, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                x = x + cw + P.sc(10)
            end
        end
    end

    local map = vgui.Create("DPanel", box)
    map:Dock(FILL)
    local cache, popups = nil, {}
    local function cardAt(x, y)
        for _, n in ipairs(cache.nodes) do
            if x >= n.x and x <= n.x + n.w and y >= n.y and y <= n.y + n.h then return n end
        end
    end
    local function drawHL(L) drawPolys(L.hl) end

    map.Paint = function(self, w, h)
        if not cache or cache.w ~= w or cache.h ~= h then cache = build(P, S, R, nr, T, w, h) cache.w, cache.h = w, h end
        local k, now = cache.k, RealTime()
        draw.NoTexture()
        -- dot grid
        local g, ds = P.sc(26), math.max(1, P.sc(2))
        setc(C.divider)
        for gy = g / 2, h, g do for gx = g / 2, w, g do surface.DrawRect(gx, gy, ds, ds) end end

        local hx, hy = self:CursorPos()
        local hover = self:IsHovered() and cardAt(hx, hy) or nil

        -- links, then the hovered path on top
        for _, L in ipairs(cache.links) do
            if L.storm then setc(L.col, 120 + 135 * math.abs(math.sin(now * 5))) else setc(L.col) end
            drawPolys(L.polys)
            if L.inner then setc(C.panel) drawPolys(L.inner) end
        end
        if hover and hover.id ~= "net" then
            setc(C.primaryText or C.series1)
            hoverChain(T, cache, hover.id, drawHL)
        end
        -- traffic dots, flowing up towards the internet
        for _, L in ipairs(cache.links) do
            if L.dots and L.len > 0 then
                for i = 0, L.dots - 1 do
                    local s = L.len - ((now * L.speed + i * L.len / L.dots) % L.len)
                    local x, y = at(L.p, L.cl, s)
                    draw.RoundedBox(cache.dotR, x - cache.dotR, y - cache.dotR, cache.dotR * 2, cache.dotR * 2, DOT)
                end
            end
        end
        for _, j in ipairs(cache.junctions) do
            local r = math.max(3, math.Round(5 * k))
            draw.RoundedBox(r, j[1] - r, j[2] - r, r * 2, r * 2, C.series1)
        end
        -- bandwidth chips on the drops
        for _, L in ipairs(cache.links) do
            local ch = L.chip
            if ch then
                draw.RoundedBox(ch.h / 2, ch.x - 1, ch.y - 1, ch.w + 2, ch.h + 2, L.col)
                draw.RoundedBox(ch.h / 2, ch.x, ch.y, ch.w, ch.h, C.panel)
                draw.SimpleText(ch.text, cache.fChip, ch.x + ch.w / 2, ch.y + ch.h / 2, C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            end
        end
        -- cards
        for _, n in ipairs(cache.nodes) do
            local over = hover == n
            local r = math.Round((n.id == "net" and n.h / 2) or 9 * k)
            draw.RoundedBox(r, n.x, n.y, n.w, n.h, over and C.panelHi or C.panelAlt)
            if n.id ~= "net" then
                setc(n.accent)
                surface.DrawRect(n.x, n.y + 10 * k, math.max(2, math.Round(3 * k)), n.h - 20 * k)
            end
            local bx, by = n.x + (n.id == "net" and 10 or 12) * k, n.y + (n.h - n.box) / 2
            draw.RoundedBox(math.Round(n.box / (n.id == "net" and 2 or 4)), bx, by, n.box, n.box, n.tint)
            local is = math.Round(n.box * .62)
            NRUI.DrawIcon(n.icon, bx + (n.box - is) / 2, by + (n.box - is) / 2, is, n.kind == "bad" and C.error or over and (C.primaryText or C.text) or C.text)
            local tx = bx + n.box + 12 * k
            draw.SimpleText(n.nameFit, cache.fName, tx, n.y + n.h / 2 - 2 * k, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
            local dr = math.max(2, math.Round(3.5 * k))
            draw.RoundedBox(dr, tx, n.y + n.h / 2 + 9 * k - dr, dr * 2, dr * 2, n.accent)
            draw.SimpleText(n.subFit, cache.fSub, tx + dr * 2 + 6 * k, n.y + n.h / 2 + 9 * k, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        self:SetCursor(hover and "hand" or "arrow")

        -- port view of the hovered device
        if hover and hover.d and not P.isExt(hover.d) then
            local L = popups[hover.id]
            if not L then L = NRUI.PortLayout({ S = S, R = R, dev = hover.d, maxTile = 22 }, P.sc(320)) popups[hover.id] = L end
            local bw, bh = L.w + P.sc(24), L.h + P.sc(46)
            local bx = hover.x + hover.w + P.sc(10)
            if bx + bw > w then bx = hover.x - bw - P.sc(10) end
            bx = math.Clamp(bx, 0, math.max(0, w - bw))
            local by = math.Clamp(hover.y - P.sc(6), 0, math.max(0, h - bh))
            draw.RoundedBox(P.sc(8), bx, by, bw, bh, C.panelHi)
            draw.SimpleText(hover.name .. " · " .. (P.def(hover.d).name or ""), NRUI.Font("small", 600), bx + P.sc(12), by + P.sc(12), C.text)
            NRUI.DrawPorts({ S = S, R = R, dev = hover.d }, L, bx + P.sc(12), by + P.sc(36))
        end
    end
    map.OnMousePressed = function(self, mc)
        if mc ~= MOUSE_LEFT or not cache then return end
        local n = cardAt(self:CursorPos())
        if not n then return end
        if n.id == "net" then return P.nav(ctx, "internet") end
        if n.d and P.isExt(n.d) then return P.nav(ctx, "internet") end
        P.nav(ctx, "ports", n.id)
    end
end })
