-- Dashboard: money, contracts, bandwidth, power and what needs attention (design/app.js PAGES.overview).
local Fmt = NRACK.Fmt

-- Internet and power cost per hour, from the snapshot's plans and the sim's draw.
local function billsPerHour(ctx)
    local interval = NRACK.GetConfig("BillInterval") or 300
    local internet = 0
    for _, e in ipairs(ctx.S.ext or {}) do
        local plan = NRACK.Plans[(ctx.nr.plans or {})[e.id] or (e.def == "ant" and "g5" or "fibre")]
        if plan then internet = internet + plan.bill * 3600 / interval end
    end
    return internet, (ctx.R.total or 0) / 1000 * (NRACK.GetConfig("KWhPrice") or NRACK.KWH)
end

local function income(ctx)
    local pay = 0
    for _, c in ipairs(ctx.S.contracts or {}) do if (c.state or "ok") == "ok" then pay = pay + c.pay end end
    return pay * (NRACK.GetConfig("PayMultiplier") or 1)
end

-- First steps for a new rack, each with a live tick and a button to the page that does it.
local function steps(ctx)
    local S, R, nr = ctx.S, ctx.R, ctx.nr
    local cabled, gw, srvCabled, srvRun, isp = {}, false, false, false, false
    for _, c in ipairs(S.cables or {}) do cabled[c.a[1]] = true cabled[c.b[1]] = true end
    for _, d in ipairs(S.devs or {}) do
        local k = NRACK.Defs[d.def] and NRACK.Defs[d.def].kind
        if k == "gateway" then gw = true end
        if k == "server" then
            if cabled[d.id] then srvCabled = true end
            if d.running then srvRun = true end
        end
    end
    for _, w in ipairs(R.wans or {}) do if w.c and w.ok then isp = true end end
    return {
        { gw, "Put a gateway in the rack", "Buy a Gateway Lite in F4, carry it to the rack and let go in front of a free space.", f4 = true },
        { isp, "Plug in the internet", "Use the cable tool from an ISP wall port to the gateway's WAN port.", page = "internet" },
        { srvCabled, "Cable a server", "Mount a server and connect its network port to the gateway or a switch.", page = "ports" },
        { srvRun, "Fit a CPU and a power supply", "A server starts once it has both.", page = "servers" },
        { nr.hadContract, "Accept your first contract", "Pick an offer that fits your server. Bills start with your first contract.", page = "contracts", sel = "offers" },
    }
end

local function openF4()
    NRACK.App.Close()
    if DarkRP and DarkRP.openF4Menu then DarkRP.openF4Menu() end
end

local function clock(sec) return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60)) end

local function moneyLoop(parent, ctx)
    local S, nr = ctx.S, ctx.nr
    -- first steps
    local list, done = steps(ctx), 0
    for _, st in ipairs(list) do if st[1] then done = done + 1 end end
    if done < #list then
        local p = NRUI.SectionPanel(parent, { title = "First steps (" .. done .. " of " .. #list .. ")", dock = TOP, margin = { 0, 0, 0, 16 } })
        local nextShown = false
        for _, st in ipairs(list) do
            if st[1] then
                NRUI.Status(p, { kind = "good", text = st[2], dock = TOP, margin = { 0, 0, 0, 6 } })
            elseif not nextShown then
                nextShown = true
                NRUI.Alert(p, { kind = "warn", title = st[2], body = st[3], dock = TOP, margin = { 0, 2, 0, 8 },
                    action = { text = st.f4 and "Open F4" or ((NRACK.App.Pages[st.page] or {}).title or "Open"), onClick = function() if st.f4 then openF4() else ctx.go(st.page, st.sel) end end } })
            else
                NRUI.Status(p, { kind = "textDim", text = st[2], dock = TOP, margin = { 0, 0, 0, 6 } })
            end
        end
    end
    -- demand spikes
    for _, c in ipairs(S.contracts or {}) do
        local sp = c.spike
        if sp then
            local what = sp.to == "nas" and "NAS traffic" or "upload"
            NRUI.Alert(parent, { kind = sp.ok and "good" or "bad", dock = TOP, margin = { 0, 0, 0, 16 },
                title = "Demand spike: " .. c.who .. " · " .. clock(sp.left) .. " left",
                body = sp.ok and ("Carrying 2x " .. what .. ". Keep it up to earn " .. Fmt.money(sp.bonus) .. " when it ends.")
                    or ("Not enough headroom for 2x " .. what .. ": this spike's " .. Fmt.money(sp.bonus) .. " bonus is lost."),
                action = { text = "Contracts", onClick = function() ctx.go("contracts", c.id) end } })
        end
    end
    -- worn and failed parts
    for _, d in ipairs(S.devs or {}) do
        for t, ws in pairs(d.wear or {}) do
            for i, w in ipairs(ws) do
                local key = d.parts and d.parts[t] and d.parts[t][i]
                local failed = d.failed and d.failed.type == t and d.failed.index == i
                if key and (failed or w >= 0.8) then
                    local part = NRACK.Part(t, key)
                    NRUI.Alert(parent, { kind = failed and "bad" or "warn", dock = TOP, margin = { 0, 0, 0, 16 },
                        title = (d.name or NRACK.Defs[d.def].name) .. ": " .. part.name .. (failed and " failed" or (" worn " .. math.floor(w * 100) .. "%")),
                        body = failed and "The server is down until you replace it." or "It fails at 100% and takes the server down. Replace it before then.",
                        action = { text = "Replace · " .. Fmt.money(NRACK.Price(key) or part.price), onClick = function() ctx.send("replacePart", { dev = d.id, type = t, index = i }) end } })
                end
            end
        end
    end
    -- upgrade advisor
    if done == #list and #(nr.advice or {}) > 0 then
        local p = NRUI.SectionPanel(parent, { title = "What to upgrade next", dock = TOP, margin = { 0, 0, 0, 16 } })
        for _, a in ipairs(nr.advice) do
            NRUI.Alert(p, { kind = a.gain > 0 and "good" or "warn", dock = TOP, margin = { 0, 0, 0, 8 },
                title = a.title .. (a.gain > 0 and (" · about +" .. Fmt.money(a.gain) .. "/h") or ""), body = a.body,
                action = { text = a.f4 and "Open F4" or ((NRACK.App.Pages[a.page] or {}).title or "Open"), onClick = function() if a.f4 then openF4() else ctx.go(a.page, a.sel) end end } })
        end
    end
end

NRACK.App.RegisterPage("overview", { title = "Dashboard", icon = "overview", order = 10, build = function(parent, ctx)
    local S, R, nr, s = ctx.S, ctx.R, ctx.nr, ctx.scale
    local net = R.links and R.links.net
    local pay = R.income or income(ctx)
    local billNet, billPower = billsPerHour(ctx)
    if istable(R.bills) then billNet, billPower = R.bills.internet or billNet, R.bills.power or billPower
    elseif isnumber(R.bills) then billNet, billPower = R.bills, 0 end
    if nr.grace then billNet, billPower = 0, 0 end -- no bills until the first contract
    local profit = pay * 60 - billNet - billPower
    local paying = 0
    for _, c in ipairs(S.contracts or {}) do if (c.state or "ok") == "ok" then paying = paying + 1 end end
    local feedW = R.feedW or 2300

    local stats = NRUI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 16 } })
    NRUI.StatStrip(stats, { dock = TOP, items = {
        { value = Fmt.money(profit), label = nr.grace and "Profit per hour, no bills yet" or "Profit per hour after bills", level = profit < 0 and "bad" or "" },
        { value = Fmt.money(nr.uncollected or 0), label = "Uncollected" },
        { value = paying .. " of " .. #(S.contracts or {}), label = "Contracts paying", level = paying < #(S.contracts or {}) and "warn" or "" },
        { value = net and (Fmt.mbps(net.used) .. " / " .. Fmt.mbps(net.cap)) or "Offline", label = "Upload used", level = net and net.cap > 0 and NRUI.Level(net.used / net.cap) or "bad" },
        { value = Fmt.w(R.total or 0) .. " / " .. Fmt.w(feedW), label = "Power draw", level = NRUI.Level((R.total or 0) / feedW) },
        { value = (R.ups or 0) > 0 and (math.Round(R.ups / math.max(R.total or 1, 1) * 60) .. " min") or "No UPS", label = "Battery runtime" },
    } })

    moneyLoop(parent, ctx)

    local cols = NRUI.Columns(parent, { widths = { 0, .39 } })
    local left, right = cols[1], cols[2]

    -- traffic chart
    local hist = nr.hist or {}
    local up, nas = hist.up or {}, hist.nas or {}
    if #up < 2 then up, nas = { net and net.used or 0, net and net.used or 0 }, { 0, 0 } end
    local chartP = NRUI.SectionPanel(left, { title = "Traffic, last 30 minutes", dock = TOP, margin = { 0, 0, 0, 16 }, right = function(h)
        NRUI.Legend(h, { dock = RIGHT, items = { { name = "Upload", color = NRUI.Theme.Color.series1 }, { name = "NAS traffic", color = NRUI.Theme.Color.series2 } } })
    end })
    local cap = net and net.cap or 0
    -- scale to what the lines can reach, so a 50 Mbps line is not squashed under a 1 Gbps axis
    local top = math.max(cap, 10)
    for _, v in ipairs(up) do top = math.max(top, v) end
    for _, v in ipairs(nas) do top = math.max(top, v) end
    NRUI.LineChart(chartP, { dock = TOP, tall = 240, max = top * 1.25, fmt = Fmt.mbps, limit = cap > 0 and cap or nil, limitLabel = "Upload limit", span = 30,
        series = { { name = "Upload", color = NRUI.Theme.Color.series1, data = up }, { name = "NAS traffic", color = NRUI.Theme.Color.series2, data = nas } } })

    -- contracts
    local cP = NRUI.SectionPanel(left, { title = "Contracts", flush = true, dock = TOP, right = function(h)
        NRUI.Btn(h, { text = "All contracts", small = true, dock = RIGHT, onClick = function() ctx.go("contracts") end })
    end })
    if #(S.contracts or {}) == 0 then
        NRUI.Empty(cP, { title = "No contracts yet", body = "Accept offers on the Contracts page.", dock = TOP })
    else
        NRUI.Table(cP, { dock = TOP, sub = true, rows = S.contracts, key = function(c) return c.id end,
            onSelect = function(c) ctx.go("contracts", c.id) end,
            columns = {
                { "Customer", function(c) return { c.who, sub = c.type .. " on " .. (ctx.names[c.server] or "?") } end },
                { "Status", function(c) local st = c.state or "ok" return st == "ok" and { "Paying", dot = "good" } or st == "slow" and { "Too slow, not paid", dot = "bad" } or { "Offline", dot = "bad" } end },
                { "Uptime", function(c) return { string.format("%.1f%% of %d%%", c.uptime or 100, c.target or 99), (c.uptime or 100) < (c.target or 0) and "bad" or nil } end, align = "r", width = 170 },
                { "Pay", function(c) return Fmt.money(c.pay) .. "/min" end, align = "r", width = 110 },
            } })
    end

    -- needs attention
    local aP = NRUI.SectionPanel(right, { title = "Needs attention", dock = TOP, margin = { 0, 0, 0, 16 }, right = function(h)
        if #ctx.issues > 0 then NRUI.Badge2(h, { text = tostring(#ctx.issues), dock = RIGHT, margin = { 0, 4, 0, 3 } }) end
    end })
    if #ctx.issues == 0 then
        NRUI.Empty(aP, { title = "Nothing needs attention", body = "Every contract is paid and nothing is near a limit.", dock = TOP })
    else
        for _, i in ipairs(ctx.issues) do
            NRUI.Alert(aP, { kind = i.kind, title = i.title, body = i.body, dock = TOP, margin = { 0, 0, 0, 10 },
                action = i.page and { text = (NRACK.App.Pages[i.page] or {}).title or "Open", onClick = function() ctx.go(i.page, i.sel) end } })
        end
    end

    -- rack summary
    local used = 0
    for _, d in ipairs(S.devs or {}) do used = used + (NRACK.Defs[d.def] and NRACK.Defs[d.def].u or 0) end
    local size = IsValid(ctx.rack) and ctx.rack:GetSize() or 42
    local rP = NRUI.SectionPanel(right, { title = "Rack", dock = TOP, right = function(h)
        NRUI.Btn(h, { text = "Open rack", small = true, dock = RIGHT, onClick = function() ctx.go("rack") end })
    end })
    NRUI.KV(rP, { dock = TOP, rows = {
        { "Space used", used .. " of " .. size .. " U" }, { "Devices", tostring(#(S.devs or {})) },
        { "Bills per hour", Fmt.money(billNet + billPower) }, { "Income per hour", Fmt.money(pay * 60) },
        { "Reputation", nr.tier and (nr.tier.name .. " · " .. nr.tier.xp .. " of " .. nr.tier.xpNeed .. " to next") or ((nr.rep or 0) .. " of 5") },
        { "Contract slots", #(S.contracts or {}) .. " of " .. (nr.tier and nr.tier.slots or "?") },
    } })
end })
