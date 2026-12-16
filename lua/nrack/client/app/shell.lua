-- Rack app window: top bar, nav rail, page host. Pages register with NRACK.App.RegisterPage and are rebuilt on each state update.
NRACK.App = NRACK.App or {}
local App = NRACK.App
App.Pages = App.Pages or {}

function App.RegisterPage(id, def)
    def.id = id
    def.order = def.order or 500
    App.Pages[id] = def
end


local function fmtMoney(n) return NRACK.Fmt and NRACK.Fmt.money(n) or ("$" .. string.Comma(math.Round(n or 0))) end

function App.State(rack) return IsValid(rack) and NRACK.ClientState and NRACK.ClientState[rack:EntIndex()] end

function App.Send(rack, name, args)
    if NRACK.SendAction then NRACK.SendAction(rack, name, args or {}) end
end

-- Why a server in the snapshot cannot start, or "" (same rule as the server's simulation).
function App.Problem(S, d)
    if d.problem ~= nil then return d.problem or "" end
    local H = NRACK.SimHelpers
    if not H or not NRACK.Defs[d.def] or NRACK.Defs[d.def].kind ~= "server" then return "" end
    local ok, p = pcall(H.startProblem, S, d)
    return ok and p or ""
end

-- Problems and warnings in words, shared by the top bar and the dashboard (same rules as design/app.js issues()).
function App.Issues(ctx)
    local out, S, R, nr = {}, ctx.S or {}, ctx.R or {}, ctx.nr or {}
    local names = {}
    for _, d in ipairs(S.devs or {}) do names[d.id] = d.name or (NRACK.Defs[d.def] and NRACK.Defs[d.def].name) or d.def end
    ctx.names = names
    local function neck(k)
        local L = R.links and R.links[k]
        if not L then return "a full link" end
        if k == "net" then return "internet upload (" .. NRACK.Fmt.mbps(L.cap) .. ")" end
        return (names[L.a] or "?") .. " ↔ " .. (names[L.b] or "?") .. " (" .. (L.n or 1) .. " cable" .. ((L.n or 1) > 1 and "s" or "") .. ", " .. NRACK.Fmt.mbps(L.cap) .. ")"
    end
    ctx.neckText = neck
    if nr.breaker then out[#out + 1] = { kind = "bad", title = "Breaker tripped: the rack has no power", body = "Draw went over the feed limit for 10 seconds. Reduce load or upgrade the feed, then reset it.", page = "power" } end
    for _, d in ipairs(S.devs or {}) do
        local p = App.Problem(S, d)
        if p ~= "" then out[#out + 1] = { kind = "bad", title = names[d.id] .. " cannot start", body = p .. ".", page = "servers", sel = d.id } end
    end
    for _, w in ipairs(R.wans or {}) do
        local id = tostring(w.ext or (w.e and w.e.id) or w.id or "")
        local plan = istable(w.plan) and w.plan or NRACK.Plans[w.plan or ""] or {}
        if nr.wanDown and nr.wanDown[id] then
            out[#out + 1] = { kind = "bad", title = "WAN " .. (w.n or "?") .. " (" .. (plan.name or "") .. ") is down", body = (R.netCap or 0) > 0 and ("Running on backup at " .. NRACK.Fmt.mbps(R.netCap) .. " upload.") or "No internet: every contract that needs upload is offline.", page = "internet" }
        end
    end
    -- loops: a storm takes the whole network down
    for _, l in ipairs(R.loops or {}) do
        local ring = {}
        for i, id in ipairs(l.devs or {}) do ring[i] = names[id] or "?" end
        ring = table.concat(ring, " ↔ ")
        if l.storm then
            out[#out + 1] = { kind = "bad", title = "Broadcast storm: " .. ring, body = "These cables make a loop and nothing on it runs Spanning Tree, so traffic circles forever and every contract on this network is offline. Unplug one of these cables or turn on STP on a managed switch.", page = "ports", sel = l.devs and l.devs[1] }
        end -- loops STP blocked are not problems; the Ports page explains them
    end
    for _, c in ipairs(S.contracts or {}) do
        local st = c.state or "ok"
        if st ~= "ok" and c.reason ~= "Broadcast storm" then -- storm already reported once above
            local f
            for _, x in ipairs(c.flows or (R.flows or {})[c.id] or {}) do if x.neck or x.path == false or x.got == 0 then f = x break end end
            local body = st == "offline" and ((names[c.server] or "Its server") .. " has no route " .. (f and f.to == "nas" and "to the NAS." or "to the internet."))
                or (f and ("Getting " .. NRACK.Fmt.mbps(f.got) .. " of " .. NRACK.Fmt.mbps(f.need) .. (f.to == "nas" and " to the NAS" or " upload") .. ". Limited by " .. (f.neckText or neck(f.neck)) .. ". Add a second cable or a faster card.") or "Not enough bandwidth.")
            out[#out + 1] = { kind = "bad", title = c.who .. " is not being paid", body = body, page = "ports", sel = c.server }
        end
    end
    -- damaged hardware (server/health.lua)
    if NRACK.HealthFrac then
        for _, d in ipairs(ctx.S.devs or {}) do
            local e = Entity(tonumber(d.ent or d.id) or -1)
            if IsValid(e) and NRACK.HealthFrac(e) < 0.5 then
                out[#out + 1] = { kind = NRACK.HealthFrac(e) < 0.35 and "bad" or "warn", title = (d.name or NRACK.Defs[d.def].name) .. " is damaged (" .. math.Round(NRACK.HealthFrac(e) * 100) .. "%)",
                    body = "Repair it on the Rack page before it is destroyed.", page = "rack" }
            end
        end
    end
    local net = R.links and R.links.net
    if net and net.cap > 0 and net.used / net.cap >= .8 and not R.storm then -- a storm fills the line itself, and has its own issue
        out[#out + 1] = { kind = "warn", title = "Upload is at " .. NRACK.Fmt.pct(net.used / net.cap) .. " of " .. NRACK.Fmt.mbps(net.cap), body = "One more streaming contract will not fit. Upgrade the plan or turn on load balancing.", page = "internet" }
    end
    local pf = (R.total or 0) / math.max(R.feedW or 1, 1)
    if pf >= .8 then out[#out + 1] = { kind = pf > 1 and "bad" or "warn", title = "Rack power at " .. NRACK.Fmt.pct(pf) .. " of the " .. (nr.feed or 10) .. " A feed", body = pf > 1 and "The breaker trips after 10 seconds over the limit." or "Over 100% for 10 seconds trips the breaker.", page = "power" } end
    if nr.miner and not nr.minerFound then out[#out + 1] = { kind = "warn", title = (names[nr.minerOn] or "A server") .. " uses more CPU than its contracts need", body = "This can be a miner installed by an attacker. Run a security scan.", page = "security" } end
    return out
end

local frame
function App.RepairAlert(parent, ctx, ent, devId)
    if not IsValid(ent) or not NRACK.HealthFrac then return end
    local missing = NRACK.MaxHealth(ent) - NRACK.Health(ent)
    if missing <= 0 then return end
    local price = math.ceil(missing * (NRACK.GetConfig("RepairCostPerHP") or 8))
    local f = NRACK.HealthFrac(ent)
    NRUI.Alert(parent, { kind = f < 0.35 and "bad" or "warn", title = "Damaged: " .. math.Round(f * 100) .. "% health", dock = TOP, margin = { 0, 10, 0, 0 },
        body = f < 0.35 and "It is sparking and will be destroyed if it takes much more." or "Repair it before it takes more hits.",
        action = { text = "Repair · " .. NRACK.Fmt.money(price), onClick = function() ctx.send("repair", { dev = devId }) end } })
end

function App.Close() if IsValid(frame) then frame:Remove() end end

function App.Open(rack, page)
    App.Close()
    NRUI.UpdateScale()
    NRUI.ApplyTheme()
    local S, C = NRUI.S, NRUI.Theme.Color
    local fw, fh = math.min(ScrW() * .94, S(1720)), math.min(ScrH() * .93, S(980))
    local compact = fw / NRUI.Scale() < 1360
    frame = vgui.Create("EditablePanel")
    frame:SetSize(fw, fh)
    frame:Center()
    frame:MakePopup()
    frame.rack, frame.page, frame.pageState = rack, page or App.lastPage or "overview", App.pageState or {}
    if NRACK.SendAction then NRACK.SendAction(rack, "open", {}) end -- subscribe to live state
    App.pageState = frame.pageState
    frame.Paint = function(_, w, h) draw.RoundedBox(S(10), 0, 0, w, h, C.bg) end
    frame.OnKeyCodePressed = function(_, key) if key == KEY_ESCAPE then App.Close() end end
    -- a frame replaced by App.Open is removed a frame later: its "close" must not unsubscribe the new one
    frame.OnRemove = function(self) if frame == self or not IsValid(frame) then App.Send(rack, "close") gui.HideGameUI() end end

    -- top bar
    local top = vgui.Create("DPanel", frame)
    top:Dock(TOP) top:SetTall(S(52))
    top:DockPadding(S(14), S(9), S(10), S(9))
    top.Paint = function(_, w, h)
        draw.RoundedBoxEx(S(10), 0, 0, w, h, C.header, true, true, false, false)
        surface.SetDrawColor(C.divider) surface.DrawRect(0, h - 1, w, 1)
    end
    frame.top = top

    -- thin icon rail, labels as tooltips (the console's left bar)
    local nav = vgui.Create("DPanel", frame)
    nav:Dock(LEFT) nav:SetWide(S(56))
    nav:DockPadding(S(8), S(10), S(8), S(10))
    nav.Paint = function(_, w, h) draw.RoundedBoxEx(S(10), 0, 0, w, h, C.header, false, false, true, false) surface.SetDrawColor(C.divider) surface.DrawRect(w - 1, 0, 1, h) end
    frame.nav, frame.compact = nav, compact

    local host = vgui.Create("DPanel", frame)
    host:Dock(FILL)
    host.Paint = nil
    frame.host = host
    frame.Think = function() App.RestoreScroll() end

    App.Rebuild(true)
    return frame
end

local function topBar(ctx, issues)
    local top, S, C = frame.top, NRUI.S, NRUI.Theme.Color
    top:Clear()
    local bad = 0
    for _, i in ipairs(issues) do if i.kind == "bad" then bad = bad + 1 end end
    local warn = #issues - bad
    local rackName = IsValid(ctx.rack) and ctx.rack.GetRackName and ctx.rack:GetRackName() or "Rack"
    local size = IsValid(ctx.rack) and ctx.rack.GetSize and ctx.rack:GetSize() or 42
    local logo = NRUI.Blank(top) logo:Dock(LEFT) logo:SetWide(S(30)) logo:DockMargin(0, 0, S(8), 0)
    logo.Paint = function(_, w, h) NRUI.DrawIcon("rack", 0, (h - S(22)) / 2, S(22), C.primaryText) end
    NRUI.Text(top, { text = rackName, size = "sub", weight = 500, dock = LEFT, margin = { 0, 0, 12, 0 } }):SizeToContentsX()
    NRUI.Badge2(top, { text = size .. "U", dock = LEFT, margin = { 0, 7, 16, 7 } })
    local words = {}
    if bad > 0 then words[#words + 1] = bad .. " problem" .. (bad > 1 and "s" or "") end
    if warn > 0 then words[#words + 1] = warn .. " warning" .. (warn > 1 and "s" or "") end
    NRUI.Status(top, { kind = bad > 0 and "bad" or warn > 0 and "warn" or "good", text = #words > 0 and table.concat(words, ", ") or "All good", dock = LEFT, margin = { 0, 7, 0, 7 } })

    local close = vgui.Create("DButton", top)
    close:SetText("") close:Dock(RIGHT) close:SetWide(S(34)) close:DockMargin(S(8), 0, 0, 0) close:SetTooltip("Close (Esc)")
    close.Paint = function(self, w, h)
        if self:IsHovered() then draw.RoundedBox(S(4), 0, 0, w, h, C.panelHi) end
        NRUI.DrawIcon("close", (w - S(18)) / 2, (h - S(18)) / 2, S(18), self:IsHovered() and C.text or C.textDim)
    end
    close.DoClick = App.Close
    local wallet = LocalPlayer().getDarkRPVar and LocalPlayer():getDarkRPVar("money")
    if wallet then NRUI.Text(top, { text = "Wallet " .. fmtMoney(wallet), color = "textDim", dock = RIGHT, margin = { 16, 0, 8, 0 } }):SizeToContentsX() end
    NRUI.Btn(top, { text = "Collect", kind = "primary", small = true, dock = RIGHT, margin = { 10, 4, 0, 3 }, disabled = (ctx.nr.uncollected or 0) <= 0, onClick = function() ctx.send("collect") end })
    NRUI.Text(top, { text = "Uncollected " .. fmtMoney(ctx.nr.uncollected or 0), weight = 500, dock = RIGHT }):SizeToContentsX()
end

local function navBar(ctx, issues)
    local nav, S, C = frame.nav, NRUI.S, NRUI.Theme.Color
    nav:Clear()
    local list = {}
    for _, p in pairs(App.Pages) do list[#list + 1] = p end
    table.sort(list, function(a, b) return a.order < b.order end)
    for _, p in ipairs(list) do
        local b = vgui.Create("DButton", nav)
        b:SetText("")
        b:SetTall(S(40))
        b:Dock(p.order >= 200 and BOTTOM or TOP)
        b:DockMargin(0, 0, 0, S(4))
        b:SetTooltip(p.title)
        local name, on = p.icon or p.id, frame.page == p.id
        local count = p.id == "overview" and #issues or 0
        b.Paint = function(self, w, h)
            if on then draw.RoundedBox(S(6), 0, 0, w, h, C.panelAlt) elseif self:IsHovered() then draw.RoundedBox(S(6), 0, 0, w, h, C.panel) end
            local sz = S(22)
            NRUI.DrawIcon(name, (w - sz) / 2, (h - sz) / 2, sz, on and C.primaryText or self:IsHovered() and C.text or C.textDim)
            if count > 0 then
                local cx, cy, rr = w - S(8), S(9), S(8)
                draw.RoundedBox(rr, cx - rr, cy - rr, rr * 2, rr * 2, C.errorFill)
                draw.SimpleText(count, NRUI.Font("tiny", 700), cx, cy, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            end
        end
        b.DoClick = function() App.Go(p.id) end
    end
end

function App.Go(page, sel)
    if not IsValid(frame) then return end
    frame.page = page
    App.lastPage = page
    if sel ~= nil then frame.pageState[page] = frame.pageState[page] or {} frame.pageState[page].sel = sel end
    App.Rebuild(true)
end

-- Rebuild bars and the current page from the latest state. force = page changed (reset scroll).
-- Every scroll bar under a panel, in layout order, so a rebuilt page can put each one back where it was.
local function scrollBars(pnl, out)
    out = out or {}
    if pnl.GetVBar and IsValid(pnl:GetVBar()) then out[#out + 1] = pnl:GetVBar() end
    for _, c in ipairs(pnl:GetChildren()) do scrollBars(c, out) end
    return out
end

-- force: skip the typing guard (the user acted). keep: keep scroll positions (same page redrawn, e.g. a row was selected);
-- without keep a forced rebuild is a page change and starts at the top.
function App.Rebuild(force, keep)
    if not IsValid(frame) then return end
    local rack = frame.rack
    local st = App.State(rack)
    local host, S = frame.host, NRUI.S
    -- typing into a field must not be wiped by a background update
    if not force then
        local kf = vgui.GetKeyboardFocus()
        if IsValid(kf) and kf:HasParent(host) then return end
    end
    keep = keep or not force
    local saved = {}
    if keep then
        if frame.restoreScroll then saved = frame.restoreScroll -- a restore still under way: keep its target, not the interim 0
        else for i, bar in ipairs(scrollBars(frame.root or host)) do saved[i] = bar:GetScroll() end end
    end
    -- the new page is built in its own root; the old one stays on screen until the new one is laid out and scrolled
    -- into place (App.RestoreScroll swaps them), so a rebuild never flashes an empty or top-scrolled page
    for _, c in ipairs(host:GetChildren()) do if c ~= frame.root then c:Remove() end end -- older pending roots
    local root = vgui.Create("DPanel", host)
    root:Dock(FILL)
    root.Paint = nil
    root:SetAlpha(1) -- invisible, but still painted: some panels size themselves while painting (alpha 0 skips that)
    frame.pendingRoot = root
    frame.pageState[frame.page] = frame.pageState[frame.page] or {}
    local ctx = {
        rack = rack, S = st and st.S or { devs = {}, contracts = {}, cables = {}, ext = {} }, R = st and st.R or {}, nr = st and st.nr or {},
        page = frame.pageState[frame.page], kit = NRUI, scale = S, compact = frame.compact,
        send = function(name, args) App.Send(rack, name, args) end, refresh = function() App.Rebuild(true, true) end, go = App.Go,
    }
    local issues = App.Issues(ctx)
    ctx.issues = issues
    topBar(ctx, issues)
    navBar(ctx, issues)
    local p = App.Pages[frame.page] or App.Pages.overview
    if not p then return end
    if not st then
        App.SwapRoot()
        NRUI.Empty(root, { title = "Waiting for the rack", body = "The server sends this rack's state every few seconds.", dock = FILL })
        frame:InvalidateChildren(true)
        return
    end
    local parent = root
    if p.scroll ~= false then
        local sc = NRUI.Scroll2(root, { dock = FILL })
        sc:DockMargin(S(20), S(20), S(12), S(20))
        parent = vgui.Create("DPanel", sc)
        parent:Dock(TOP)
        parent.Paint = nil
        parent:DockMargin(0, 0, S(8), 0)
        -- canvas grows with its docked children
        parent.PerformLayout = function(self) self:SizeToChildren(false, true) end
    else
        parent = vgui.Create("DPanel", root)
        parent:Dock(FILL)
        parent:DockMargin(S(20), S(20), S(20), S(20))
        parent.Paint = nil
    end
    local ok, err = pcall(p.build, parent, ctx)
    if not ok then
        ErrorNoHaltWithStack(err)
        NRUI.Alert(parent, { kind = "bad", title = "This page failed to draw", body = tostring(err), dock = TOP })
    end
    -- Lay the rebuilt panels out now, in this frame: otherwise they are drawn once unsized at 0,0 before the
    -- next frame's layout, which shows as a flicker on every state update. Twice: the scroll canvas sizes to children.
    frame:InvalidateChildren(true)
    frame:InvalidateChildren(true)
    -- put every scroll bar (page and in-page tables) back. A new scroll panel only learns its canvas size in a later
    -- layout pass (until then it is disabled and SetScroll gives 0), so frame.Think keeps applying it until it holds.
    frame.restoreScroll, frame.restoreUntil, frame.lastSig, frame.stable = nil, SysTime() + 1, nil, 0
    for _, v in pairs(saved) do if v > 0 then frame.restoreScroll = saved break end end
    App.RestoreScroll()
end

-- Shows the pending root and removes the old one.
function App.SwapRoot()
    if not IsValid(frame) or not IsValid(frame.pendingRoot) then return end
    if IsValid(frame.root) then frame.root:Remove() end
    frame.root, frame.pendingRoot = frame.pendingRoot, nil
    frame.root:SetAlpha(255)
end

-- Sizes of every panel under p, as one number: unchanged for a few frames means the layout has settled.
local function layoutSig(p)
    local s = p:GetWide() * 7 + p:GetTall()
    for _, c in ipairs(p:GetChildren()) do s = (s * 31 + layoutSig(c)) % 2147483647 end
    return s
end

-- Runs every frame (frame.Think). The rebuilt page stays hidden until its layout has settled (wrapped text and columns
-- take a few frames: shown at once it visibly shrinks and grows) and its scroll bars are back; then it replaces the old one.
function App.RestoreScroll()
    if not IsValid(frame) then return end
    local pend = IsValid(frame.pendingRoot) and frame.pendingRoot
    if not pend and not frame.restoreScroll then return end
    local timeUp = SysTime() > (frame.restoreUntil or 0)
    local done = true
    if frame.restoreScroll and not timeUp then
        for i, bar in ipairs(scrollBars(pend or frame.root)) do
            local want = frame.restoreScroll[i]
            if want and want > 0 and math.abs((bar.Scroll or 0) - want) > 0.5 then
                bar:SetScroll(want)
                if math.abs((bar.Scroll or 0) - want) > 0.5 then done = false end
            end
        end
    end
    if pend and frame.sigFrame == FrameNumber() then return end -- count each frame once
    if pend then
        frame.sigFrame = FrameNumber()
        local sig = layoutSig(pend)
        frame.stable = sig == frame.lastSig and (frame.stable or 0) + 1 or 0
        frame.lastSig = sig
        if frame.stable < 4 then done = false end -- wrapped labels re-stretch a frame after their width changes
    end
    if done or timeUp then frame.restoreScroll = nil App.SwapRoot() end
end

hook.Add("NRACK.StateUpdated", "nrack_app", function(rack)
    if IsValid(frame) and frame.rack == rack then App.Rebuild(false) end
end)
hook.Add("NRUI.Restyle", "nrack_app", function()
    if IsValid(frame) then local r, p = frame.rack, frame.page App.Open(r, p) end
end)

net.Receive("nrack_open", function()
    local rack = net.ReadEntity()
    if IsValid(rack) then App.Open(rack) end
end)

concommand.Add("nrack_app_close", App.Close)
