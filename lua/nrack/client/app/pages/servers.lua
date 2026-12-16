-- Servers: list of every server and the parts builder (design/pages-build.js). Sends applyBuild{dev, parts, psuMode}.
local Fmt = NRACK.Fmt
local TYPES = { "cpu", "ram", "gpu", "disk", "nic", "psu" }
local MODE_TEXT = {
    combined = "Both supplies add up. If one fails, the server may stop.",
    redundant = "Only one supply's watts count, but the server keeps running if one fails.",
}
local EFF = { cpu = "core", gpu = "GPU power", disk = "TB" }

local function valText(t, v)
    if t == "cpu" then return v .. " cores" elseif t == "ram" then return v .. " GB" elseif t == "gpu" then return v .. " GPU power"
    elseif t == "disk" then return v .. " TB" elseif t == "nic" then return "2× " .. Fmt.mbps(v) end
    return string.Comma(v) .. " W"
end
local function uRange(d) local u = NRACK.Defs[d.def].u return "U" .. d.u .. (u > 1 and ("–" .. (d.u + u - 1)) or "") end
local function spare(ctx, t, k) return ((ctx.nr.spare or {})[t] or {})[k] or 0 end
local function wallet() return LocalPlayer().getDarkRPVar and LocalPlayer():getDarkRPVar("money") or math.huge end

local function psuText(parts, mode)
    local n, order = {}, {}
    for _, k in ipairs(parts and parts.psu or {}) do if not n[k] then order[#order + 1] = k end n[k] = (n[k] or 0) + 1 end
    if #order == 0 then return "No supply" end
    local bits = {}
    for _, k in ipairs(order) do bits[#bits + 1] = n[k] .. "× " .. NRACK.Part("psu", k).v .. " W" end
    return table.concat(bits, " + ") .. (#(parts.psu) > 1 and (", " .. (mode or "combined")) or "")
end

-- Same checks as design/pages-build.js bCheck: capacity before/after, blocking errors, warnings, cost.
local function check(ctx, d, b)
    local H, S, R = NRACK.SimHelpers, ctx.S, ctx.R
    local pd = table.Copy(d) pd.parts, pd.psuMode = b.parts, b.psuMode
    local capA, capB, used = H.capacity(S, d), H.capacity(S, pd), H.usedBy(S, d)
    local errs, warns = {}, {}
    local need, have = H.fullW(S, d, b.parts), H.psuW(S, d, b.parts, b.psuMode)
    if #b.parts.cpu == 0 then errs[#errs + 1] = "No CPU fitted, so the server cannot start." end
    if #b.parts.psu == 0 then errs[#errs + 1] = "No power supply fitted, so the server cannot start."
    elseif need > have then
        errs[#errs + 1] = "Needs " .. Fmt.w(need) .. " at full load but the supplies give " .. Fmt.w(have)
            .. ((b.psuMode == "redundant" and #b.parts.psu > 1) and " in Redundant mode. Switch to Combined or fit a bigger supply." or ". Fit a bigger supply.")
    end
    local mine = {}
    for _, c in ipairs(S.contracts or {}) do if c.server == d.id then mine[#mine + 1] = c end end
    for _, r in ipairs({ { "cpu", "cores", "cores" }, { "ram", "ram", "GB of memory" }, { "gpu", "gu", "GPU power" }, { "disk", "tb", "TB of storage" } }) do
        if used[r[1]] > capB[r[1]] then
            local who = {}
            for _, c in ipairs(mine) do if (c[r[2]] or 0) > 0 then who[#who + 1] = c end end
            errs[#errs + 1] = #who == 1 and (who[1].who .. " needs " .. who[1][r[2]] .. " " .. r[3] .. ", this build has " .. capB[r[1]] .. ".")
                or ("Contracts on this server need " .. used[r[1]] .. " " .. r[3] .. ", this build has " .. capB[r[1]] .. ".")
        end
    end
    local nA, nB = #NRACK.Ports(d.def, d.parts.nic or {}), #NRACK.Ports(d.def, b.parts.nic or {})
    local lost = 0
    for _, c in ipairs(S.cables or {}) do
        if (c.a[1] == d.id and c.a[2] > nB) or (c.b[1] == d.id and c.b[2] > nB) then lost = lost + 1 end
    end
    if lost > 0 then warns[#warns + 1] = "Removing the network card unplugs " .. lost .. " cable" .. (lost == 1 and "." or "s.") end
    local feedW = R.feedW or 2300
    local after = (R.total or 0) - H.drawW(S, d) + (H.running(S, pd) and H.drawW(S, pd) or 0)
    local f = after / feedW
    if f > 1 then warns[#warns + 1] = "The rack would draw " .. Fmt.w(after) .. ", over the " .. Fmt.w(feedW) .. " feed. The breaker trips after 10 seconds over the limit."
    elseif f >= .9 then warns[#warns + 1] = "The rack would draw " .. Fmt.w(after) .. ", " .. Fmt.pct(f) .. " of the " .. Fmt.w(feedW) .. " feed." end

    local cost, changed = 0, (d.psuMode or "combined") ~= b.psuMode
    local function count(a) local m = {} for _, k in ipairs(a or {}) do m[k] = (m[k] or 0) + 1 end return m end
    for _, t in ipairs(TYPES) do
        local a, z = count(d.parts[t]), count(b.parts[t])
        if table.concat(d.parts[t] or {}, ",") ~= table.concat(b.parts[t] or {}, ",") then changed = true end
        local keys = {}
        for k in pairs(a) do keys[k] = true end for k in pairs(z) do keys[k] = true end
        for k in pairs(keys) do
            local diff = (z[k] or 0) - (a[k] or 0)
            if diff > 0 then cost = cost + (diff - math.min(diff, spare(ctx, t, k))) * NRACK.Price(k) end
        end
    end
    if cost > wallet() then errs[#errs + 1] = "These parts cost " .. Fmt.money(cost) .. ", you have " .. Fmt.money(wallet()) .. "." end
    return { capA = capA, capB = capB, need = need, have = have, after = after, feedW = feedW, errs = errs, warns = warns, cost = cost, changed = changed, nA = nA, nB = nB }
end

local function arrow(a, z) return a == z and tostring(a) or (a .. " → " .. z) end

local function meterRow(parent, label, value, max, text)
    local row = NRUI.Blank(parent)
    row:Dock(TOP) row:DockMargin(0, NRUI.S(10), 0, 0) row:SetTall(NRUI.S(30))
    local top = NRUI.Blank(row) top:Dock(TOP) top:SetTall(NRUI.S(20))
    NRUI.Text(top, { text = label, size = "small", color = "textDim", dock = LEFT }):SizeToContentsX()
    NRUI.Text(top, { text = text, size = "small", dock = RIGHT }):SizeToContentsX()
    NRUI.Meter(row, { value = value, max = max, label = label, dock = TOP, margin = { 0, 2, 0, 0 } })
end

local function allServers(parent, ctx, list)
    local H = NRACK.SimHelpers
    local p = NRUI.SectionPanel(parent, { title = "All servers", flush = true, dock = TOP, right = function(h)
        NRUI.Text(h, { text = "Select a server to change its parts", size = "small", color = "textDim", dock = RIGHT }):SizeToContentsX()
    end })
    if #list == 0 then
        NRUI.Empty(p, { title = "No servers yet", body = "Buy a server chassis in F4 and carry it into the rack.", dock = TOP })
        return
    end
    NRUI.Table(p, { dock = TOP, sub = true, rows = list, key = function(d) return d.id end, onSelect = function(d) ctx.page.tab = d.id ctx.refresh() end, columns = {
        { "Server", function(d) local model = NRACK.Defs[d.def].name return { ctx.names[d.id] or model, sub = (ctx.names[d.id] or model) ~= model and model or nil } end },
        { "Position", uRange, width = 90 },
        { "Cores", function(d) return H.usedBy(ctx.S, d).cpu .. " / " .. H.capacity(ctx.S, d).cpu end, align = "r", width = 90 },
        { "Memory", function(d) return H.usedBy(ctx.S, d).ram .. " / " .. H.capacity(ctx.S, d).ram .. " GB" end, align = "r", width = 120 },
        { "GPU power", function(d) return H.usedBy(ctx.S, d).gpu .. " / " .. H.capacity(ctx.S, d).gpu end, align = "r", width = 100 },
        { "Storage", function(d) return H.usedBy(ctx.S, d).disk .. " / " .. H.capacity(ctx.S, d).disk .. " TB" end, align = "r", width = 110 },
        { "Power now / full", function(d) local pw = ctx.R.pw and ctx.R.pw[d.id] return { Fmt.w(pw and pw.now or 0) .. " / " .. Fmt.w(H.fullW(ctx.S, d)), sub = psuText(d.parts, d.psuMode) } end, align = "r", width = 170 },
        { "Contracts", function(d) local n = 0 for _, c in ipairs(ctx.S.contracts or {}) do if c.server == d.id then n = n + 1 end end return tostring(n) end, align = "r", width = 90 },
        { "Status", function(d)
            local prob = NRACK.App.Problem(ctx.S, d)
            if prob ~= "" then return { "Won't start: " .. prob, dot = "bad" } end
            if (ctx.nr.restarting or {})[d.id] then return { "Restarting", dot = "warn" } end
            if ctx.nr.breaker then return { "Off: breaker tripped", dot = "bad" } end
            return { "Running", dot = "good" }
        end },
    } })
end

local function builder(parent, ctx, d)
    local pg, sl, s = ctx.page, NRACK.Defs[d.def].slots, ctx.scale
    if not pg.build or pg.build.id ~= d.id then
        pg.build = { id = d.id, parts = table.Copy(d.parts or {}), psuMode = d.psuMode or "combined" }
        pg.slot = nil
    end
    local b = pg.build
    for _, t in ipairs(TYPES) do if (sl[t] or 0) > 0 then b.parts[t] = b.parts[t] or {} end d.parts[t] = d.parts[t] or {} end
    if not pg.slot or (sl[pg.slot.t] or 0) == 0 then for _, t in ipairs(TYPES) do if (sl[t] or 0) > 0 then pg.slot = { t = t, i = 1 } break end end end
    local k = check(ctx, d, b)
    local t, i = pg.slot.t, pg.slot.i
    local cur = b.parts[t][i]

    -- header: name, position, revert / apply
    local head = NRUI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 16 } })
    local bar = NRUI.Blank(head) bar:Dock(TOP) bar:SetTall(s(36))
    NRUI.Input(bar, { dock = LEFT, wide = 220, value = ctx.names[d.id] or "", placeholder = "Server name", onEnter = function(v)
        local n = string.Trim(v)
        if n == "" then return NRUI.Toast("A server name cannot be empty.", "warn") end
        ctx.send("renameDevice", { dev = d.id, name = n:sub(1, 24) })
    end })
    NRUI.Text(bar, { text = NRACK.Defs[d.def].name .. " · " .. uRange(d), color = "textDim", dock = LEFT, margin = { 12, 0, 12, 0 } }):SizeToContentsX()
    NRUI.Btn(bar, { text = "Show in rack", small = true, dock = LEFT, margin = { 0, 4, 0, 3 }, onClick = function() ctx.go("rack", d.id) end })
    NRUI.Btn(bar, { text = k.cost > 0 and ("Apply · " .. Fmt.money(k.cost)) or "Apply", kind = "primary", dock = RIGHT, disabled = not k.changed or #k.errs > 0, onClick = function()
        ctx.send("applyBuild", { dev = d.id, parts = b.parts, psuMode = b.psuMode })
        pg.build = nil
    end })
    NRUI.Btn(bar, { text = "Revert", dock = RIGHT, margin = { 0, 0, 8, 0 }, disabled = not k.changed, onClick = function() pg.build = nil ctx.refresh() end })
    NRUI.StatStrip(head, { dock = TOP, margin = { 0, 14, 0, 0 }, items = {
        { value = arrow(k.capA.cpu, k.capB.cpu), label = "Cores" }, { value = arrow(k.capA.ram, k.capB.ram), label = "Memory, GB" },
        { value = arrow(k.capA.gpu, k.capB.gpu), label = "GPU power" }, { value = arrow(k.capA.disk, k.capB.disk), label = "Storage, TB" },
        { value = arrow(k.nA, k.nB), label = "Network ports" },
    } })
    meterRow(head, "Full load against supplies", k.need, math.max(k.have, 1) < k.need and k.need * .97 or math.max(k.have, 1), Fmt.w(k.need) .. " of " .. Fmt.w(k.have))
    meterRow(head, "Rack draw after change", k.after, k.feedW, Fmt.w(k.after) .. " of " .. Fmt.w(k.feedW))
    if #k.errs > 0 then NRUI.Alert(parent, { kind = "bad", title = "Cannot apply yet", body = table.concat(k.errs, "\n"), dock = TOP, margin = { 0, 0, 0, 12 } }) end
    if #k.warns > 0 then NRUI.Alert(parent, { kind = "warn", title = "Check before applying", body = table.concat(k.warns, "\n"), dock = TOP, margin = { 0, 0, 0, 12 } }) end

    -- part picker and the slot groups, spread over two columns so neither runs much longer than the other
    local cols = NRUI.Columns(parent, { widths = { .5, 0 } })
    local hL, hR = 0, 0
    local function column(h) if hL <= hR then hL = hL + h return cols[1] end hR = hR + h return cols[2] end

    local bulk = pg.bulk or "one"
    local arrT = b.parts[t]
    local empty = sl[t] - #arrT
    local parts = {}
    for key in pairs(NRACK.Parts[t].items) do local p = NRACK.Part(t, key) p.key = key parts[#parts + 1] = p end
    table.SortByMember(parts, "price", true)
    hR = 150 + #parts * 40 -- the picker goes first, top right, next to the slots
    local pick = NRUI.SectionPanel(cols[2], { title = NRACK.Parts[t].label .. (bulk == "one" and (" " .. i) or ""), flush = true, dock = TOP, margin = { 0, 0, 0, 12 }, right = function(h)
        if cur and bulk == "one" then NRUI.Btn(h, { text = "Remove", small = true, dock = RIGHT, margin = { 8, 0, 0, 0 }, onClick = function() table.remove(b.parts[t], i) ctx.refresh() end }) end
        NRUI.Text(h, { text = bulk == "one" and (cur and ("Fitted: " .. NRACK.Part(t, cur).name) or "Empty slot") or (#arrT .. " of " .. sl[t] .. " fitted"), size = "small", color = "textDim", dock = RIGHT }):SizeToContentsX()
    end })
    -- bulk: fit the clicked part to this slot, to every empty slot of this kind, or to all of them
    if sl[t] > 1 then
        local m = NRUI.Blank(pick) m:Dock(TOP) m:DockMargin(s(16), 0, s(16), s(10)) m:SetTall(s(36))
        NRUI.Segmented(m, { dock = LEFT, value = bulk, options = { { "one", "This slot" }, { "empty", "Empty (" .. empty .. ")" }, { "all", "All " .. sl[t] } },
            onChange = function(v) pg.bulk = v ctx.refresh() end })
    end
    NRUI.Table(pick, { dock = TOP, rows = parts, key = function(p) return p.key end, selectedKey = bulk == "one" and cur or nil,
        onSelect = function(p)
            local arr = b.parts[t]
            if bulk == "empty" then for n = #arr + 1, sl[t] do arr[n] = p.key end
            elseif bulk == "all" then for n = 1, sl[t] do arr[n] = p.key end
            else arr[math.min(i, #arr + 1)] = p.key end
            ctx.refresh()
        end,
        columns = {
            { "Part", "name" },
            { "Value", function(p) return valText(t, p.v) end, align = "r", width = 90 },
            { "Power", function(p) return p.w > 0 and Fmt.w(p.w) or "—" end, align = "r", width = 70 },
            { "Efficiency", function(p) return EFF[t] and string.format("%.1f W/%s", p.w / p.v, EFF[t]) or "—" end, width = 110 },
            { "Price", function(p) local n = spare(ctx, t, p.key) return n > 0 and ("Stored: " .. n) or Fmt.money(NRACK.Price(p.key)) end, align = "r", width = 90 },
            { "", function(p)
                if bulk == "empty" then return { empty > 0 and ("Fill " .. empty) or "Full", empty > 0 and NRUI.Theme.Color.primaryText or "textMuted" } end
                if bulk == "all" then return { "Fit " .. sl[t], NRUI.Theme.Color.primaryText } end
                return p.key == cur and { "Fitted", "good" } or { cur and "Swap" or "Fit", NRUI.Theme.Color.primaryText }
            end, align = "r", width = 70 },
        } })
    NRUI.Text(pick, { text = bulk == "one" and "Click a part to fit it. Removed parts go to storage; parts in storage are fitted for free."
        or "Click a part to fit it to " .. (bulk == "empty" and "every empty " or "every ") .. NRACK.Parts[t].label:lower() .. " slot. Nothing is bought until you press Apply.",
        size = "small", color = "textDim", wrap = true, dock = TOP, margin = { 16, 10, 16, 14 } })

    for _, x in ipairs(TYPES) do
        if (sl[x] or 0) > 0 then
            local arr = b.parts[x]
            local nRows = math.min(#arr + 1, sl[x])
            local host = column(70 + nRows * 46 + (x == "psu" and sl.psu > 1 and 90 or 0) + (sl[x] - #arr - 1 > 0 and 30 or 0))
            local grp = NRUI.SectionPanel(host, { title = NRACK.Parts[x].label, flush = true, dock = TOP, margin = { 0, 0, 0, 12 }, right = function(h)
                if #arr > 0 then NRUI.Btn(h, { text = "Remove all", small = true, kind = "ghost", dock = RIGHT, margin = { 8, 0, 0, 0 }, onClick = function() b.parts[x] = {} ctx.refresh() end }) end
                NRUI.Text(h, { text = #arr .. " of " .. sl[x] .. " fitted", size = "small", color = "textDim", dock = RIGHT }):SizeToContentsX()
            end })
            if x == "psu" and sl.psu > 1 then
                local m = NRUI.Blank(grp) m:Dock(TOP) m:DockMargin(s(16), 0, s(16), s(8)) m:SetTall(s(36))
                NRUI.Segmented(m, { dock = LEFT, value = b.psuMode, options = { { "combined", "Combined" }, { "redundant", "Redundant" } }, onChange = function(v) b.psuMode = v ctx.refresh() end })
                NRUI.Text(grp, { text = MODE_TEXT[b.psuMode], size = "small", color = "textDim", wrap = true, dock = TOP, margin = { 16, 0, 16, 8 } })
            end
            local rows = {}
            for n = 1, nRows do rows[#rows + 1] = { t = x, i = n, key = arr[n] } end
            NRUI.Table(grp, { dock = TOP, rowTall = 46, rows = rows, key = function(r) return r.t .. r.i end, selectedKey = t .. i,
                onSelect = function(r) pg.slot = { t = r.t, i = r.i } ctx.refresh() end,
                columns = {
                    { "Slot", function(r) return { NRACK.Parts[r.t].label .. " " .. r.i, "textDim" } end, width = 130 },
                    { "Part", function(r) return r.key and NRACK.Part(r.t, r.key).name or { "Empty", NRUI.Theme.Color.textMuted } end },
                    { "", function(r) return r.key ~= (d.parts[r.t] or {})[r.i] and { "Changed", NRUI.Theme.Color.primaryText } or "" end, width = 80 },
                    { "Value", function(r) return r.key and valText(r.t, NRACK.Part(r.t, r.key).v) or "" end, align = "r", width = 90 },
                } })
            if sl[x] - #arr - 1 > 0 then NRUI.Text(grp, { text = (sl[x] - #arr - 1) .. " more empty", size = "small", color = "textMuted", dock = TOP, margin = { 16, 6, 16, 12 } }) end
        end
    end
end

NRACK.App.RegisterPage("servers", { title = "Servers", icon = "servers", order = 30, build = function(parent, ctx)
    local list = {}
    for _, d in ipairs(ctx.S.devs or {}) do if NRACK.Defs[d.def].kind == "server" then list[#list + 1] = d end end
    table.sort(list, function(a, b) return a.u > b.u end)
    local pg = ctx.page
    -- a page jump with a selection (dashboard, rack page) opens that server's tab
    if pg.sel then pg.tab, pg.sel = pg.sel, nil end
    local options, found = { { "all", "All servers" } }, pg.tab == "all" or pg.tab == nil
    for _, d in ipairs(list) do options[#options + 1] = { d.id, ctx.names[d.id] or d.def } if d.id == pg.tab then found = true end end
    if not found then pg.tab = "all" end
    NRUI.Tabs(parent, { dock = TOP, margin = { 0, 0, 0, 16 }, options = options, value = pg.tab or "all", onChange = function(v) pg.tab = v ctx.refresh() end })
    if (pg.tab or "all") == "all" then return allServers(parent, ctx, list) end
    for _, d in ipairs(list) do if d.id == pg.tab then return builder(parent, ctx, d) end end
end })
