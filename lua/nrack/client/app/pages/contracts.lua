-- Contracts page: active contracts with their bandwidth and bottleneck, and new offers to accept.
if not (NRACK.App and NRACK.App.RegisterPage) then return end

local NEEDS = { { "gu", "gpu", "GPU power" }, { "cores", "cpu", "cores" }, { "ram", "ram", "GB RAM" }, { "tb", "disk", "TB" } }

local function isServer(P, d) return P.def(d).kind == "server" end
local function room(H, S, d)
    local c, u = H.capacity(S, d), H.usedBy(S, d)
    return { cpu = c.cpu - u.cpu, ram = c.ram - u.ram, gpu = c.gpu - u.gpu, disk = c.disk - u.disk }
end
local function fitsOn(H, S, c, d)
    local r = room(H, S, d)
    return H.running(S, d) and r.cpu >= c.cores and r.ram >= c.ram and r.gpu >= c.gu and r.disk >= c.tb
end
local function state(R, c) return c.state or (R.states and R.states[c.id]) or "offline" end
local function flows(R, c) return c.flows or (R.flows and R.flows[c.id]) or {} end
-- a flow with nothing received and no bottleneck had no route at all
local function noRoute(f) return f.noRoute or (f.path == nil and f.neck == nil and (f.got or 0) == 0) end

local function status(P, H, S, R, c)
    local st = state(R, c)
    if st == "ok" then return "good", "Paying" end
    if st == "slow" then
        local worst = 1
        for _, f in ipairs(flows(R, c)) do if f.need > 0 then worst = math.min(worst, f.got / f.need) end end
        return "warn", "Slow: " .. P.pct(worst) .. " of bandwidth"
    end
    local srv = P.dev(S, c.server)
    local why
    if not srv then why = "server removed"
    elseif srv.failed then
        why = NRACK.Part(srv.failed.type, srv.failed.key).name .. " failed"
    elseif not H.running(S, srv) then
        why = S.breaker and "breaker tripped" or (S.restarting and S.restarting[srv.id]) and "server restarting" or (H.startProblem(S, srv) ~= "" and H.startProblem(S, srv)) or "server off"
    else
        why = "no route to the internet"
        for _, f in ipairs(flows(R, c)) do if noRoute(f) and f.to == "nas" then why = "no route to the NAS" end end
    end
    return "bad", "Offline: " .. why
end

local function offerFit(P, H, S, rep, o)
    if (o.lockRep or 0) > rep then return nil, "Needs reputation " .. o.lockRep end
    local srvs, ok = {}, {}
    for _, d in ipairs(S.devs or {}) do
        if isServer(P, d) and H.running(S, d) then
            srvs[#srvs + 1] = d
            if fitsOn(H, S, o, d) then ok[#ok + 1] = d end
        end
    end
    if #ok > 0 then return ok end
    for _, n in ipairs(NEEDS) do
        local best = 0
        for _, d in ipairs(srvs) do best = math.max(best, room(H, S, d)[n[2]]) end
        if best < o[n[1]] then return nil, "Needs " .. o[n[1]] .. " " .. n[3] .. ", best server has " .. best .. " free" end
    end
    return nil, "No server fits all needs at once"
end

local function activeView(P, H, ctx, S, R, pg, parent)
    local list = S.contracts or {}
    if #list == 0 then
        local n = #((ctx.nr and ctx.nr.offers) or {})
        return NRUI.Empty(parent, { title = "No active contracts", body = "Accept an offer to start earning.", dock = TOP,
            action = n > 0 and { text = "See " .. n .. " offer" .. (n == 1 and "" or "s"), onClick = function() pg.tab = "offers" ctx.refresh() end } or nil })
    end
    local tbl = NRUI.SectionPanel(parent, { title = "Active contracts", dock = TOP, flush = true, margin = { 0, 0, 0, 16 } })
    NRUI.Table(tbl, { dock = TOP, rows = list, sub = true, selectedKey = pg.contract, key = function(c) return c.id end,
        onSelect = function(c) pg.contract = c.id ctx.refresh() end,
        columns = {
            { "Customer", function(c) return { c.who, nil, sub = c.type } end },
            { "Server", function(c) local d = P.dev(S, c.server) return d and P.name(d) or "—" end, width = 120 },
            { "Needs", function(c) return { c.cores .. " cores · " .. c.ram .. " GB" .. (c.gu > 0 and (" · " .. c.gu .. " GPU") or ""), nil, sub = c.tb .. " TB · up " .. P.mbps(c.up) .. (c.nas > 0 and (" · NAS " .. P.mbps(c.nas)) or "") } end },
            { "Status", function(c) local k, w = status(P, H, S, R, c) return { w, nil, dot = k } end },
            { "Uptime", function(c) local u = c.uptime or 100 return { string.format("%.1f%%", u), u < c.target and "bad" or nil, sub = "target " .. c.target .. "%" } end, width = 110, align = "r" },
            { "Time left", function(c)
                local done = 1 - c.left / math.max(c.len0 or c.left, 0.01)
                return { P.mins(c.left), nil, sub = math.floor(done * 100) .. "% · bonus " .. P.money(c.bonus or 0) }
            end, width = 130, align = "r" },
            { "Pay", function(c) return P.money(c.pay) .. "/min" end, width = 100, align = "r" },
        } })

    local c
    for _, x in ipairs(list) do if x.id == pg.contract then c = x end end
    if not c then return NRUI.Empty(parent, { title = "Select a contract", body = "Its bandwidth, bottleneck and options show here.", dock = TOP }) end

    local cols = NRUI.Columns(parent, { widths = { 0, 440 } })
    local opt = NRUI.SectionPanel(cols[2], { title = "Options", dock = TOP })
    local srv = P.dev(S, c.server)
    NRUI.KV(opt, { dock = TOP, rows = {
        { "Type", c.type }, { "Server", srv and P.name(srv) or "—" }, { "Pay", P.money(c.pay) .. "/min" },
        { "Uptime", string.format("%.1f%% of %d%%", c.uptime or 100, c.target) }, { "Time left", P.mins(c.left) },
        { "Bonus if it finishes now", { P.money(c.bonus or 0), "good" } }, { "Penalty if it fails or you cancel", { P.money(c.penalty or 0), "error" } },
    } })
    NRUI.Meter(opt, { value = (c.len0 or c.left) - c.left, max = math.max(c.len0 or c.left, 0.01), label = "Contract progress", dock = TOP, margin = { 0, 10, 0, 0 }, kind = "good" })
    if c.spike then
        P.label(opt, "Demand spike: 2x " .. (c.spike.to == "nas" and "NAS traffic" or "upload") .. ", " .. P.mins(c.spike.left / 60) .. " left, " ..
            (c.spike.ok and ("worth " .. P.money(c.spike.bonus)) or "missed"), { color = c.spike.ok and "success" or "error", margin = { 0, 8, 0, 0 } })
    end
    local moves = {}
    for _, d in ipairs(S.devs or {}) do if isServer(P, d) and d.id ~= c.server and fitsOn(H, S, c, d) then moves[#moves + 1] = { label = P.name(d), value = d.id } end end
    if #moves > 0 then
        P.combo(opt, { options = moves, value = "Move to another server…", dock = TOP, margin = { 0, 10, 0, 0 },
            onSelect = function(v) ctx.send("moveContract", { id = c.id, server = tonumber(v) }) end })
    else
        P.label(opt, "No other server has room for it.", { color = "textDim", margin = { 0, 10, 0, 0 } })
    end
    local rep = (ctx.nr or {}).rep or 0
    local bar = NRUI.Blank(opt)
    bar:Dock(TOP)
    bar:SetTall(P.sc(36))
    bar:DockMargin(0, P.sc(12), 0, 0)
    NRUI.Btn(bar, { text = "Cancel contract", kind = "danger", dock = LEFT, onClick = function()
        NRUI.Confirm({ title = "Cancel " .. c.who .. "?", confirmText = "Cancel contract", danger = true,
            message = "The contract ends now and stops paying. Penalty " .. P.money(c.penalty or 0) .. " from uncollected, and reputation drops from " .. rep .. " to " .. math.max(0, rep - 1) .. ".",
            onConfirm = function() ctx.send("cancelContract", { id = c.id }) end })
    end })

    local kind, word = status(P, H, S, R, c)
    local fl = NRUI.SectionPanel(cols[1], { title = c.who, dock = TOP, right = function(h) NRUI.Status(h, { kind = kind, text = word, dock = RIGHT }) end })
    local fs = flows(R, c)
    if #fs == 0 then P.label(fl, "This contract needs no bandwidth.", { color = "textDim" }) end
    for _, f in ipairs(fs) do
        local good = f.got >= f.need * .95
        local line = NRUI.Blank(fl)
        line:Dock(TOP)
        line:SetTall(P.sc(48))
        line:DockMargin(0, 0, 0, P.sc(6))
        P.label(line, f.to == "net" and "Internet upload" or "Traffic to NAS", { dock = LEFT, wide = 150 })
        P.label(line, P.mbps(f.got) .. " of " .. P.mbps(f.need), { dock = RIGHT, wide = 170, align = 6 })
        local mid = NRUI.Blank(line)
        mid:Dock(FILL)
        mid:DockMargin(P.sc(8), P.sc(10), P.sc(8), 0)
        NRUI.Meter(mid, { value = f.got, max = f.need, label = "Bandwidth received", dock = TOP, kind = good and "good" or "bad" })
        P.label(mid, noRoute(f) and "No route" or f.neck and ("Limited by " .. P.neckText(S, R, f.neck)) or "Full speed",
            { color = good and "textDim" or "error", size = "small", margin = { 0, 4, 0, 0 } })
    end
    P.label(fl, "Under 95% of its bandwidth counts as down: it stops paying and its uptime falls.", { color = "textDim", size = "small", margin = { 0, 8, 0, 0 } })
end

local function offersView(P, H, ctx, S, R, pg, parent)
    local nr = ctx.nr or {}
    local offers = nr.offers or {}
    if #offers == 0 then return NRUI.Empty(parent, { title = "No offers right now", body = "New customers arrive every few minutes.", dock = TOP }) end
    local rep = nr.rep or 0
    local tbl = NRUI.SectionPanel(parent, { title = "Offers", dock = TOP, flush = true, margin = { 0, 0, 0, 16 } })
    NRUI.Table(tbl, { dock = TOP, rows = offers, sub = true, selectedKey = pg.offer, key = function(o) return o.id end,
        onSelect = function(o) pg.offer = o.id ctx.refresh() end,
        columns = {
            { "Customer", function(o) return { o.who, nil, sub = o.type } end },
            { "Needs", function(o) return { o.cores .. " cores · " .. o.ram .. " GB" .. (o.gu > 0 and (" · " .. o.gu .. " GPU") or ""), nil, sub = o.tb .. " TB · up " .. P.mbps(o.up) .. (o.nas > 0 and (" · NAS " .. P.mbps(o.nas)) or "") } end },
            { "Pay", function(o) return P.money(o.pay) .. "/min" end, width = 100, align = "r" },
            { "Length", function(o) return P.mins(o.len) end, width = 100, align = "r" },
            { "Fits", function(o)
                local ok, why = offerFit(P, H, S, rep, o)
                return ok and { #ok .. " server" .. (#ok > 1 and "s" or ""), "good" } or { why, NRUI.Theme.Color.textDim }
            end },
        } })

    local o
    for _, x in ipairs(offers) do if x.id == pg.offer then o = x end end
    if not o then return NRUI.Empty(parent, { title = "Select an offer", body = "Pick a server for it and accept it here.", dock = TOP }) end
    local box = NRUI.SectionPanel(parent, { title = o.who, dock = TOP })
    local ok, why = offerFit(P, H, S, rep, o)
    if not ok then return P.label(box, why, { color = "textDim" }) end
    pg.offerSrv = pg.offerSrv or {}
    local chosen = ok[1]
    for _, d in ipairs(ok) do if d.id == pg.offerSrv[o.id] then chosen = d end end
    local opts = {}
    for _, d in ipairs(ok) do opts[#opts + 1] = { label = P.name(d), value = d.id } end
    local line = NRUI.Blank(box)
    line:Dock(TOP)
    line:SetTall(P.sc(36))
    NRUI.Btn(line, { text = "Accept", kind = "primary", dock = RIGHT, margin = { 8, 0, 0, 0 }, onClick = function()
        ctx.send("acceptOffer", { offer = o.id, server = tonumber(chosen.id) })
        pg.offer = nil
    end })
    P.combo(line, { options = opts, value = P.name(chosen), dock = FILL, onSelect = function(v) pg.offerSrv[o.id] = v ctx.refresh() end })
    local load = R.links and R.links.net and R.links.net.load or 0
    local netCap = R.netCap or 0
    local warn = netCap == 0 and "No internet connection" or (load + o.up > netCap) and ("Upload would be " .. P.pct((load + o.up) / netCap) .. " of your internet (" .. P.mbps(netCap) .. ")")
    if warn then P.label(box, warn, { color = "warn", margin = { 0, 8, 0, 0 } }) end
end

NRACK.App.RegisterPage("contracts", { title = "Contracts", icon = "contracts", order = 80, build = function(parent, ctx)
    local P, H = NRACK.NP, NRACK.SimHelpers
    local S, R, nr, pg = P.state(ctx), ctx.R or {}, ctx.nr or {}, ctx.page
    if pg.sel == "offers" then pg.tab, pg.sel = "offers", nil
    elseif pg.sel then pg.contract, pg.tab, pg.sel = pg.sel, "active", nil end
    pg.tab = pg.tab or "active"
    local list, paying, perMin = S.contracts or {}, 0, 0
    for _, c in ipairs(list) do if state(R, c) == "ok" then paying = paying + 1 perMin = perMin + c.pay end end
    local strip = NRUI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 16 } })
    NRUI.StatStrip(strip, { dock = TOP, items = {
        { value = nr.tier and nr.tier.name or ((nr.rep or 0) .. " of 5"), label = nr.tier and ("Reputation " .. nr.tier.rep .. " of 5 · " .. nr.tier.xp .. "/" .. nr.tier.xpNeed .. " to next") or "Reputation" },
        { value = #list .. " of " .. (nr.tier and nr.tier.slots or "?"), label = "Contract slots", level = nr.tier and #list >= nr.tier.slots and "warn" or nil },
        { value = paying .. " of " .. #list, label = "Contracts paying", level = paying < #list and "warn" or nil },
        { value = P.money(perMin), label = "Income per minute" },
        { value = P.money(perMin * 60), label = "Income per hour" },
    } })
    local nx = nr.tier and nr.tier.next
    if nx then
        P.label(parent, "Finish contracts on time to become a " .. nx.name .. ": " .. nx.slots .. " contract slots, +" .. nx.payBonus .. "% pay on new offers" ..
            (#nx.types > 0 and (", unlocks " .. table.concat(nx.types, " and ")) or "") .. ".", { color = "textDim", margin = { 0, 0, 0, 12 } })
    end
    NRUI.Tabs(parent, { dock = TOP, margin = { 0, 0, 0, 12 }, value = pg.tab,
        options = { { "active", "Active (" .. #list .. ")" }, { "offers", "Offers (" .. #(nr.offers or {}) .. ")" } },
        onChange = function(v) pg.tab = v ctx.refresh() end })
    if pg.tab == "active" then activeView(P, H, ctx, S, R, pg, parent) else offersView(P, H, ctx, S, R, pg, parent) end
end })
