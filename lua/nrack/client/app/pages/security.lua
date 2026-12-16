-- Security page: defence rating, malware scan, firmware and the event log (design/pages-ops.js).
-- Also NRACK.Sec, small widgets the Pentest page shares.
if not (NRACK.App and NRACK.App.RegisterPage) then return end
local UI = NRUI
local Sec = {}
NRACK.Sec = Sec

local function C() return NRUI.Theme.Color end

-- Bar painted every frame from frac(), so timers move without rebuilding the page.
function Sec.Bar(parent, frac, kind, o)
    local p = vgui.Create("DPanel", parent)
    p.Paint = function(_, w, h)
        local f = math.Clamp(frac() or 0, 0, 1)
        draw.RoundedBox(h / 2, 0, 0, w, h, C().panelHi)
        if f > 0 then draw.RoundedBox(h / 2, 0, 0, math.max(h, w * f), h, kind and UI.KindColor(kind) or C().series1) end
    end
    o = o or {}
    o.tall = o.tall or 8
    return UI.Common(p, o)
end

-- A text that is re-read every frame (countdowns).
function Sec.Live(parent, fn, o)
    local l = UI.Text(parent, o)
    l.Think = function(self) local t = fn() if t ~= self.last then self.last = t self:SetText(t) self:SizeToContentsX() end end
    return l
end

-- Setting row: title and help on the left, controls docked right.
function Sec.Row(parent, title, body, controls, last)
    local r = vgui.Create("DPanel", parent)
    r:Dock(TOP)
    r:SetTall(UI.S(62))
    r.Paint = function(_, w, h) if not last then surface.SetDrawColor(C().divider) surface.DrawRect(0, h - 1, w, 1) end end
    local right = vgui.Create("DPanel", r)
    right.Paint = nil
    right:Dock(RIGHT)
    right:SetWide(UI.S(170))
    if controls then controls(right) end
    local txt = vgui.Create("DPanel", r)
    txt.Paint = nil
    txt:Dock(FILL)
    UI.Text(txt, { text = title, weight = 500, dock = TOP, margin = { 0, 10, 0, 0 } })
    UI.Text(txt, { text = body, color = "textDim", size = "small", dock = TOP, wrap = true, margin = { 0, 2, 12, 0 } })
    return r
end

function Sec.DevName(ctx, id)
    for _, d in ipairs(ctx.S.devs or {}) do
        if d.id == id then return d.name or (NRACK.Defs[d.def] and NRACK.Defs[d.def].name) or id end
    end
    return id
end

local function defenceKind(score) return score < 4 and "bad" or score < 7 and "warn" or "good" end

local function build(parent, ctx)
    local t = NRACK.TroubleFor(ctx, parent)
    if not t or not t.defence then
        UI.Empty(parent, { dock = TOP, title = "Loading security", body = "Asking the rack for its defence and scan results." })
        return
    end
    local D, nr, page = t.defence, ctx.nr, ctx.page
    if t.incoming and t.incoming.phase == "run" then
        local a = UI.Alert(parent, { dock = TOP, margin = { 0, 0, 0, 14 }, kind = "bad", title = t.incoming.attacker .. " is attacking this rack",
            body = "Block it before the timer runs out, or they can steal income, knock the rack offline or install a miner. You can also press F6 anywhere.",
            action = { text = "Block attack", onClick = function() ctx.send("block", {}) end } })
        Sec.Live(a, function() return NRACK.Clock(t.incoming.ends - CurTime()) .. " left" end, { dock = RIGHT, weight = 700, color = "error", margin = { 12, 0, 6, 0 } })
    end

    -- defence
    local gw
    for _, d in ipairs(ctx.S.devs or {}) do if NRACK.Defs[d.def] and NRACK.Defs[d.def].kind == "gateway" then gw = NRACK.Defs[d.def] end end
    -- nr.firmware is keyed by device id (client/net.lua); the table needs a list in rack order
    local fwList, old = {}, {}
    for id, f in pairs(nr.firmware or {}) do f.id = f.id or id fwList[#fwList + 1] = f end
    table.sort(fwList, function(a, b) return Sec.DevName(ctx, a.id) < Sec.DevName(ctx, b.id) end)
    for _, f in ipairs(fwList) do if f.ver ~= f.latest then old[#old + 1] = f end end
    local dp = UI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 14 }, title = "Defence " .. D.score .. " of 10", right = function(head)
        Sec.Bar(head, function() return D.score / 10 end, defenceKind(D.score), { dock = RIGHT, wide = 160, margin = { 0, 11, 0, 11 } })
    end })
    Sec.Row(dp, "Threat scanning (" .. D.parts[1] .. " of 3)",
        gw and ("Blocks most attacks at the gateway, but lowers its routing limit from " .. NRACK.Fmt.mbps(gw.route[1]) .. " to " .. NRACK.Fmt.mbps(gw.route[2]) .. ".") or "No gateway fitted.",
        function(r) UI.Toggle(r, { value = nr.scan ~= false, dock = RIGHT, margin = { 0, 20, 0, 20 }, onChange = function(v) ctx.send("setScan", { on = v }) end }) end)
    Sec.Row(dp, "Firewall appliance (" .. D.parts[2] .. " of 3)",
        D.hasFw and "Installed. Scans at 10 Gbps, so the gateway keeps its full speed." or "Not installed. Adds defence and scans without slowing the gateway. Buy one in F4.",
        function(r)
            if D.hasFw then UI.Status(r, { kind = "good", text = "Installed", dock = RIGHT, margin = { 0, 20, 0, 20 } })
            elseif DarkRP and DarkRP.openF4Menu then UI.Btn(r, { text = "Open F4", small = true, dock = RIGHT, margin = { 0, 16, 0, 16 }, onClick = function() DarkRP.openF4Menu() end }) end
        end)
    Sec.Row(dp, "Firmware (" .. D.parts[3] .. " of 2)", D.fresh .. " of " .. D.total .. " devices up to date. Old firmware makes attacks faster.",
        function(r)
            UI.Btn(r, { text = "Update all", small = true, dock = RIGHT, margin = { 0, 16, 0, 16 }, disabled = #old == 0, onClick = function()
                UI.Confirm({ title = "Update " .. #old .. " devices?", message = "Each device restarts and is offline for a few seconds. Contracts that need it stop paying meanwhile.",
                    confirmText = "Update all", onConfirm = function() for _, f in ipairs(old) do ctx.send("firmwareUpdate", { dev = f.id }) end end })
            end })
        end)
    local scanning = t.scan.ends and t.scan.ends > CurTime()
    Sec.Row(dp, "Malware scan (" .. D.parts[4] .. " of 2)", D.lastScan and ("Last scan at " .. D.lastScan .. ". Counts for 30 minutes.") or "Never scanned. Finds miners left by attackers.",
        function(r) UI.Btn(r, { text = scanning and "Scanning" or "Run scan", small = true, dock = RIGHT, margin = { 0, 16, 0, 16 }, disabled = scanning, onClick = function() ctx.send("scan", {}) end }) end, true)

    -- scan result
    local sp = UI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 14 }, title = "Malware scan" })
    if scanning then
        UI.Text(sp, { text = "Scanning " .. #(ctx.S.devs or {}) .. " devices", color = "textDim", dock = TOP, margin = { 0, 0, 0, 8 } })
        Sec.Bar(sp, function() return 1 - (t.scan.ends - CurTime()) / t.scan.total end, nil, { dock = TOP })
        -- the result arrives by itself; ask once the timer is over
        local done = false
        sp.Think = function() if not done and CurTime() > t.scan.ends + 0.5 then done = true NRACK.Trouble[ctx.rack:EntIndex()].at = -1e9 NRACK.TroubleFor(ctx, parent) end end
    elseif t.scan.found then
        UI.Alert(sp, { dock = TOP, kind = "bad", title = "Miner found on " .. (t.scan.minerName or "a server"),
            body = "An unknown process uses about 38% of its CPU" .. (t.scan.since and (", installed during an attack at " .. t.scan.since) or "") .. ". It pays the attacker and raises your power bill.",
            action = { text = "Remove miner", onClick = function() ctx.send("removeMiner", {}) end } })
    elseif t.scan.last then
        UI.Alert(sp, { dock = TOP, kind = "good", title = "No problems found", body = "Scanned every device at " .. t.scan.last .. "." })
    else
        UI.Text(sp, { text = "A scan checks every device for processes that no contract explains.", color = "textDim", dock = TOP, wrap = true })
    end

    -- firmware
    local fp = UI.SectionPanel(parent, { dock = TOP, margin = { 0, 0, 0, 14 }, flush = true, title = "Firmware", right = function(head)
        local f = page.fwSel and fwList[page.fwSel]
        if f and f.ver ~= f.latest then
            UI.Btn(head, { text = "Update " .. Sec.DevName(ctx, f.id), small = true, dock = RIGHT, onClick = function()
                UI.Confirm({ title = "Update " .. Sec.DevName(ctx, f.id) .. "?", message = "It restarts and is offline for a few seconds. Contracts that need it stop paying meanwhile.",
                    confirmText = "Update", onConfirm = function() ctx.send("firmwareUpdate", { dev = f.id }) end })
            end })
        else
            UI.Text(head, { text = "Select a device to update it", color = "textDim", size = "small", dock = RIGHT }):SizeToContentsX()
        end
    end })
    if #fwList == 0 then
        UI.Empty(fp, { dock = TOP, title = "No devices", body = "Mount devices in the rack first." })
    else
        local rows = {}
        for i, f in ipairs(fwList) do rows[i] = f f.i = i end
        UI.Table(fp, { dock = TOP, rows = rows, key = function(f) return f.i end, selectedKey = page.fwSel, onSelect = function(f) page.fwSel = f.i ctx.refresh() end, columns = {
            { "Device", function(f) return Sec.DevName(ctx, f.id) end },
            { "Version", "ver", width = 110 },
            { "Latest", "latest", width = 110 },
            { "Status", function(f) return f.ver == f.latest and { "Up to date", dot = "good" } or { f.age .. " days old", dot = "warn" } end, width = 170 },
        } })
    end

    -- events
    local ep = UI.SectionPanel(parent, { dock = TOP, flush = true, title = "Events" })
    local log, rows = nr.log or {}, {}
    for i = #log, math.max(1, #log - 29), -1 do rows[#rows + 1] = log[i] end
    if #rows == 0 then UI.Empty(ep, { dock = TOP, title = "No events yet", body = "" })
    else UI.Table(ep, { dock = TOP, rows = rows, columns = { { "Time", "t", width = 90 }, { "Event", function(e) return { e.text, dot = e.kind or "" } end } } }) end
end

NRACK.App.RegisterPage("security", { title = "Security", icon = "security", order = 90, build = build })
