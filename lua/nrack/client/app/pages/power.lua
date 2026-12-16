-- Power page: draw against the rack feed, feed upgrades, the breaker, and per-device draw and priority.
if not (NRACK.App and NRACK.App.RegisterPage) then return end

local PRIO = { { "high", "High" }, { "normal", "Normal" }, { "low", "Low" } }

local function devStatus(H, S, d)
    if S.breaker then return "bad", "Off: breaker tripped" end
    if S.restarting and S.restarting[d.id] then return "warn", "Restarting" end
    local ok, why = pcall(H.startProblem, S, d)
    if ok and why ~= "" then return "bad", "Will not start: " .. why end
    return "good", "On"
end

local function uRange(P, d) local u = P.def(d).u or 1 return u > 1 and ("U" .. d.u .. "-" .. (d.u + u - 1)) or ("U" .. d.u) end
local function prioOf(S, d) return (S.prio and S.prio[d.id]) or d.prio or "normal" end

local function changeFeed(P, ctx, feed, total, a)
    if a == feed then return end
    local cost = NRACK.Feeds[a][2] - NRACK.Feeds[feed][2]
    local send = function() ctx.send("setFeed", { amps = a }) end
    if cost <= 0 then
        local trips = total > NRACK.Feeds[a][1]
        return NRUI.Confirm({ title = "Change to a " .. a .. " A feed?", confirmText = "Change feed", onConfirm = send,
            message = trips and ("Your rack draws " .. P.watts(total) .. " but a " .. a .. " A feed gives " .. P.watts(NRACK.Feeds[a][1]) .. ". The breaker will trip within 10 seconds.")
                or ("The limit drops to " .. P.watts(NRACK.Feeds[a][1]) .. ". No refund.") })
    end
    if P.wallet() < cost then return NRUI.Toast("Not enough money: a " .. a .. " A feed costs " .. P.money(cost) .. ".", "error") end
    NRUI.Confirm({ title = "Upgrade to a " .. a .. " A feed?", confirmText = "Pay " .. P.money(cost), onConfirm = send,
        message = "Costs " .. P.money(cost) .. ". The limit rises to " .. P.watts(NRACK.Feeds[a][1]) .. "." })
end

NRACK.App.RegisterPage("power", { title = "Power", icon = "power", order = 70, build = function(parent, ctx)
    local P, H = NRACK.NP, NRACK.SimHelpers
    local S, R, nr, pg = P.state(ctx), ctx.R or {}, ctx.nr or {}, ctx.page
    local total, feedW, feed = R.total or 0, R.feedW or 1, tonumber(S.feed) or 10
    local f, head = total / feedW, feedW - total

    if S.breaker then
        NRUI.Alert(parent, { kind = "bad", title = "Breaker tripped: every device is off", dock = TOP, margin = { 0, 0, 0, 16 },
            body = "The rack drew more than " .. P.watts(feedW) .. " for 10 seconds. Remove load or upgrade the feed, then reset.",
            action = { text = "Reset breaker", onClick = function() ctx.send("resetBreaker", {}) end } })
    elseif f >= .8 then
        NRUI.Alert(parent, { kind = f >= .98 and "bad" or "warn", title = "Rack power at " .. P.pct(f) .. " of the " .. feed .. " A feed", dock = TOP, margin = { 0, 0, 0, 16 },
            body = "Only " .. P.watts(math.max(0, head)) .. " left. Going over 100% for 10 seconds trips the breaker." })
    end

    local ok, b = pcall(H.bills, S, R, NRACK.GetConfig("KWhPrice"))
    local strip = NRUI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 16 } })
    NRUI.StatStrip(strip, { dock = TOP, items = {
        { value = P.watts(total), label = "Draw now" },
        { value = feed .. " A", label = "Feed limit, " .. P.watts(feedW) },
        { value = P.watts(math.max(0, head)), label = "Headroom", level = P.level(f) },
        { value = (R.ups or 0) == 0 and "No UPS" or total > 0 and P.mins(R.ups / total * 60) or "—", label = "UPS runtime at this draw" },
        { value = ok and P.money(b.power) or "—", label = "Power cost per hour" },
    } })

    -- chart (left) and feed choice (right), as tall as the taller one
    local cols = NRUI.Columns(parent, { widths = { 0, 420 }, margin = { 0, 0, 0, 16 } })
    local feedBox = NRUI.SectionPanel(cols[2], { title = "Rack feed", dock = TOP })
    local feeds = table.GetKeys(NRACK.Feeds)
    table.sort(feeds)
    local opts, kv = {}, {}
    for _, a in ipairs(feeds) do
        opts[#opts + 1] = { a, a .. " A" }
        local cost = NRACK.Feeds[a][2] - NRACK.Feeds[feed][2]
        kv[#kv + 1] = { a .. " A, " .. P.watts(NRACK.Feeds[a][1]), a == feed and { "Current", "good" } or cost > 0 and P.money(cost) or "Free" }
    end
    NRUI.Segmented(feedBox, { options = opts, value = feed, dock = TOP, onChange = function(a) changeFeed(P, ctx, feed, total, tonumber(a)) end })
    NRUI.KV(feedBox, { rows = kv, dock = TOP, margin = { 0, 10, 0, 0 } })
    P.label(feedBox, "Going over 100% of the feed for 10 seconds trips the breaker and turns off every device. A UPS keeps the rack running through mains cuts, not through a tripped breaker.", { color = "textDim", size = "small", margin = { 0, 8, 0, 0 } })

    local chartBox = NRUI.SectionPanel(cols[1], { title = "Power draw", dock = TOP })
    local hist = (nr.hist and nr.hist.pw and #nr.hist.pw > 1) and nr.hist.pw or { total, total }
    local top = feedW
    for _, v in ipairs(hist) do top = math.max(top, v) end
    NRUI.LineChart(chartBox, { dock = TOP, series = { { name = "Rack draw", color = NRUI.LevelColor(0), data = hist } },
        max = math.ceil(top * 1.1 / 500) * 500, fmt = P.watts, limit = feedW, limitLabel = "Feed limit " .. P.watts(feedW), span = 30 })

    -- devices
    local hasPdu = false
    for _, d in ipairs(S.devs or {}) do if P.def(d).kind == "pdu" then hasPdu = true end end
    local devs = table.Copy(S.devs or {})
    table.sort(devs, function(a, c) return a.u > c.u end)
    local rows = {}
    for _, d in ipairs(devs) do
        local pw = R.pw and R.pw[d.id] or {}
        rows[#rows + 1] = { d = d, now = pw.now or 0, full = pw.full or 0 }
    end
    local sel
    for _, r in ipairs(rows) do if r.d.id == pg.dev then sel = r end end

    local list = NRUI.SectionPanel(parent, { title = "Devices", dock = TOP, right = function(h)
        P.label(h, hasPdu and "When near the limit, the Smart PDU switches off Low priority devices first." or "Priority only takes effect with a Smart PDU fitted. Select a device to change it.",
            { dock = RIGHT, color = "textDim", size = "small" }):SizeToContentsX()
    end })
    if sel and sel.full > 0 then
        local bar = NRUI.Blank(list)
        bar:Dock(TOP)
        bar:SetTall(P.sc(36))
        bar:DockMargin(0, 0, 0, P.sc(10))
        P.label(bar, "Priority for " .. P.name(sel.d) .. ":", { dock = LEFT, margin = { 0, 0, 12, 0 } }):SizeToContentsX()
        NRUI.Segmented(bar, { options = PRIO, value = prioOf(S, sel.d), dock = LEFT,
            onChange = function(v) ctx.send("setPrio", { dev = tonumber(sel.d.id), level = v }) end })
    end
    NRUI.Table(list, { dock = TOP, rows = rows, selectedKey = pg.dev, key = function(r) return r.d.id end,
        onSelect = function(r) pg.dev = r.d.id ctx.refresh() end,
        columns = {
            { "U", function(r) return uRange(P, r.d) end, width = 80 },
            { "Device", function(r) return { P.name(r.d), nil, sub = (r.d and r.d.name and r.d.name ~= P.def(r.d).name) and P.def(r.d).name or nil } end },
            { "Status", function(r) local k, w = devStatus(H, S, r.d) return { w, nil, dot = k } end },
            { "Priority", function(r) local p = prioOf(S, r.d) return r.full > 0 and (p:sub(1, 1):upper() .. p:sub(2)) or { "No draw", NRUI.Theme.Color.textMuted } end, width = 100 },
            { "Draw now", function(r) return P.watts(r.now) end, width = 100, align = "r" },
            { "Full load", function(r) return P.watts(r.full) end, width = 100, align = "r" },
            { "Supplies", function(r)
                if P.def(r.d).kind ~= "server" then return { "—", NRUI.Theme.Color.textMuted } end
                local okW, w = pcall(H.psuW, S, r.d)
                return P.watts(okW and w or 0) .. " " .. (#((r.d.parts or {}).psu or {}) > 1 and (r.d.psuMode or "combined") or "single")
            end, width = 160 },
            { "Share", function(r) return P.pct(total > 0 and r.now / total or 0) end, width = 80, align = "r" },
        } })
end })
