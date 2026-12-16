-- Internet page: one card per WAN line, failover or load balance, and the broadband plans.
if not (NRACK.App and NRACK.App.RegisterPage) then return end

local MODES = {
    { "failover", "Failover", "Uses WAN 1 only. The next working line takes over when it goes down." },
    { "balance", "Load balance", "Uses every working line at once, so their upload adds up." },
}

local function wanCard(P, ctx, S, R, parent, w, gw)
    local e, plan = w.e, w.plan
    local sig = plan.wireless and (S.signal or 1) or 1
    local down = (S.wanDown and S.wanDown[e.id]) or (ctx.nr and ctx.nr.wanDown and ctx.nr.wanDown[e.id])
    local kind, word
    if not w.c then kind, word = "", "Not plugged in"
    elseif down then kind, word = "bad", "Down"
    elseif P.wanActive(R, w) then kind, word = "good", "Active"
    else kind, word = "", "Standby" end

    local card = NRUI.SectionPanel(parent, { title = "WAN " .. w.n .. " · " .. P.name(e), right = function(h)
        NRUI.Status(h, { kind = kind, text = word, dock = RIGHT })
    end })
    local gp = w.c and gw and P.ports(gw)[w.gwPort or 0]
    NRUI.KV(card, { dock = TOP, rows = {
        { "Plan", plan.name },
        { "Plan speed", P.mbps(plan.down * sig) .. " down / " .. P.mbps(plan.up * sig) .. " up" },
        { "Bill", P.money(plan.bill) .. " per 5 min" },
        { "Faults", plan.fault },
        { "Gateway port", (w.c and gp) and (P.plabel(gw, gp) .. " · " .. NRACK.Cables[w.c.type].name .. ", " .. P.mbps(w.c.cap or 0)) or "Not plugged in" },
    } })
    if w.c and w.c.cap and plan.up * sig > w.c.cap then
        P.label(card, "Limited by the " .. P.mbps(w.c.cap) .. " gateway port. " .. plan.name .. " needs a faster WAN port for full speed.", { color = "warn", size = "small", margin = { 0, 8, 0, 0 } })
    end
    if plan.wireless then
        P.label(card, "Signal " .. P.pct(S.signal or 0), { margin = { 0, 10, 0, 4 } })
        NRUI.Meter(card, { value = S.signal or 0, max = 1, label = "Signal strength", dock = TOP })
        P.label(card, "Speed follows how much open sky the antenna sees. Mount it higher or outdoors for more.", { color = "textDim", size = "small", margin = { 0, 4, 0, 0 } })
    end
    if (w.up or 0) > 0 then
        P.label(card, "Upload " .. P.rate(w.used or 0, w.up) .. " · " .. P.pct((w.used or 0) / w.up), { margin = { 0, 10, 0, 4 } })
        NRUI.Meter(card, { value = w.used or 0, max = w.up, label = "Upload use", dock = TOP })
    else
        P.label(card, "No upload available", { color = "textDim", margin = { 0, 10, 0, 0 } })
    end
    local bar = NRUI.Blank(card)
    bar:Dock(TOP)
    bar:SetTall(P.sc(36))
    bar:DockMargin(0, P.sc(12), 0, 0)
    NRUI.Btn(bar, { text = down and "Restore line" or "Simulate outage", dock = LEFT, disabled = w.c == nil, onClick = function()
        ctx.send("simulateOutage", { ext = tonumber(e.id), down = not down })
    end })
    return card
end

NRACK.App.RegisterPage("internet", { title = "Internet", icon = "internet", order = 60, build = function(parent, ctx)
    local P = NRACK.NP
    local S, R = P.state(ctx), ctx.R or {}
    local gw = P.gateway(S)
    local gwOn = gw and NRACK.SimHelpers.running(S, gw)

    if not gwOn then
        NRUI.Alert(parent, { kind = "bad", title = "No gateway is running", dock = TOP, margin = { 0, 0, 0, 16 },
            body = "Nothing in this rack can reach the internet. Fit a gateway and plug the WAN lines into it." })
    elseif (R.route or 0) < (R.netCap or 0) then
        local full = P.def(gw).route and P.def(gw).route[1] or R.route
        NRUI.Alert(parent, { kind = "warn", title = "The gateway is the bottleneck", dock = TOP, margin = { 0, 0, 0, 16 },
            body = P.name(gw) .. " routes at most " .. P.mbps(R.route) .. (S.scan and " with threat scanning on" or "") .. ", but your lines give " .. P.mbps(R.netCap) .. " of upload. "
                .. (S.scan and ("Turning scanning off raises its limit to " .. P.mbps(full) .. ", or a firewall appliance can do the scanning instead.") or "A faster gateway raises the limit."),
            action = { text = "Security", onClick = function() P.nav(ctx, "security") end } })
    end

    -- WAN cards side by side; the row is as tall as the tallest card
    local wans = P.wans(S, R)
    if #wans > 0 then
        local row = NRUI.Blank(parent)
        row:Dock(TOP)
        row:DockMargin(0, 0, 0, P.sc(16))
        local cards = {}
        for _, w in ipairs(wans) do cards[#cards + 1] = wanCard(P, ctx, S, R, row, w, gwOn and gw) end
        -- cards are placed by hand: a docked card would take its height from the row, whose height comes from the cards
        row.PerformLayout = function(self, rw)
            local gap, tall = P.sc(16), 0
            local cw = math.floor((rw - gap * (#cards - 1)) / #cards)
            for i, c in ipairs(cards) do
                c:SetPos((i - 1) * (cw + gap), 0)
                c:SetWide(cw)
                c:InvalidateLayout(true) -- lays out its docked children and grows to fit them
                tall = math.max(tall, c:GetTall())
            end
            if self:GetTall() ~= tall then self:SetTall(tall) end
        end
    end

    local mode = S.wanMode or "failover"
    local mp = NRUI.SectionPanel(parent, { title = "How the lines are used", dock = TOP, margin = { 0, 0, 0, 16 }, right = function(h)
        local opts = {}
        for _, m in ipairs(MODES) do opts[#opts + 1] = { m[1], m[2] } end
        NRUI.Segmented(h, { options = opts, value = mode, dock = RIGHT, onChange = function(v) ctx.send("setWanMode", { mode = v }) end })
    end })
    for _, m in ipairs(MODES) do
        P.label(mp, m[2] .. (m[1] == mode and " (in use)" or "") .. ". " .. m[3], { color = m[1] == mode and "text" or "textDim", margin = { 0, 4, 0, 0 } })
    end

    local plans = NRUI.SectionPanel(parent, { title = "Broadband plans", dock = TOP, right = function(h)
        P.label(h, "Billed every 5 minutes. Hosting uses upload.", { dock = RIGHT, color = "textDim", size = "small" }):SizeToContentsX()
    end })
    local keys = table.GetKeys(NRACK.Plans)
    table.sort(keys, function(a, b) return NRACK.Plans[a].up < NRACK.Plans[b].up end)
    local rows = {}
    for _, k in ipairs(keys) do rows[#rows + 1] = { key = k, p = NRACK.Plans[k] } end
    NRUI.Table(plans, { dock = TOP, rows = rows, columns = {
        { "Plan", function(r) return { r.p.name, nil, sub = r.p.wireless and "Wireless, speed follows signal" or nil } end },
        { "Down", function(r) return P.mbps(r.p.down) end, width = 110, align = "r" },
        { "Up", function(r) return P.mbps(r.p.up) end, width = 110, align = "r" },
        { "Bill per 5 min", function(r) return P.money(r.p.bill) end, width = 130, align = "r" },
        { "Faults", function(r) return r.p.fault end, width = 100 },
        { "In use on", function(r)
            local on = {}
            for _, w in ipairs(wans) do if w.planKey == r.key then on[#on + 1] = "WAN " .. w.n end end
            return #on > 0 and { table.concat(on, ", "), "good" } or ""
        end, width = 120 },
    } })
    -- the table only shows text, so the plan switches sit below it, one row per line
    for _, w in ipairs(wans) do
        local isAnt = P.def(w.e).kind == "antenna"
        local bar = NRUI.Blank(plans)
        bar:Dock(TOP)
        bar:SetTall(P.sc(36))
        bar:DockMargin(0, P.sc(12), 0, 0)
        P.label(bar, "WAN " .. w.n .. " (" .. P.name(w.e) .. "):", { dock = LEFT, margin = { 0, 0, 12, 0 } }):SizeToContentsX()
        for _, k in ipairs(keys) do
            local p = NRACK.Plans[k]
            if isAnt == (p.wireless == true) then
                local cur = w.planKey == k
                NRUI.Btn(bar, { text = cur and (p.name .. " (current)") or ("Use " .. p.name), small = true, kind = cur and "" or nil, dock = LEFT, margin = { 0, 3, 8, 3 }, disabled = cur,
                    onClick = function() ctx.send("setPlan", { ext = tonumber(w.e.id), plan = k }) end })
            end
        end
    end
end })
