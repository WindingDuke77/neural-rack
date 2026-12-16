-- Rack elevation (design/app.js PAGES.rack): every U, each device's real front, labels with leader lines, details of the selected device.
local Fmt = NRACK.Fmt

-- Port light level per "devId:port" from the snapshot's cables and the sim's link use. 0 idle, 1 ok, 2 >= 80 %, 3 >= 98 %.
local function portLevels(ctx)
    local out = {}
    for _, c in ipairs(ctx.S.cables or {}) do
        local L = c.k and ctx.R.links and ctx.R.links[c.k]
        if not L and ctx.R.links then
            local a, b = c.a[1], c.b[1]
            L = ctx.R.links[a < b and (a .. "|" .. b) or (b .. "|" .. a)]
        end
        local f = L and L.cap and L.cap > 0 and (L.used or 0) / L.cap or 0
        local lv = (L and (L.used or 0) > 0) and (f >= .98 and 3 or f >= .8 and 2 or 1) or 0
        out[c.a[1] .. ":" .. c.a[2]] = lv
        out[c.b[1] .. ":" .. c.b[2]] = lv
    end
    return out
end

local function uRange(d)
    local u = NRACK.Defs[d.def].u
    return "U" .. d.u .. (u > 1 and ("–" .. (d.u + u - 1)) or "")
end

local function elevation(parent, ctx, levels)
    local s, C = ctx.scale, NRUI.Theme.Color
    local p = vgui.Create("DPanel", parent)
    p:Dock(FILL)
    local size = IsValid(ctx.rack) and ctx.rack:GetSize() or 42
    local H = NRACK.SimHelpers
    local hits = {}
    p.Paint = function(self, W, Hh)
        local fs = math.max(12, s(12))
        local font, fontM = NRUI.Font("small"), NRUI.Font("small", 500)
        local pad = s(12)
        local k = math.min((Hh - pad * 2) / (size * NRACK.U + .8), W * .5 / 22)
        local row, numW = NRACK.U * k, fs * 2.2
        local x0, rw = numW + s(6), 22 * k
        local ix, top = x0 + 1.5 * k, pad + .4 * k
        local function yOf(u) return top + (size - u) * row end
        draw.RoundedBox(math.max(2, .3 * k), x0, pad, rw, size * row + .8 * k, C.rackBody)
        for _, rx in ipairs({ x0 + .15 * k, x0 + rw - 1.35 * k }) do
            surface.SetDrawColor(C.rail) surface.DrawRect(rx, pad + .2 * k, 1.2 * k, size * row + .4 * k)
            surface.SetDrawColor(C.rackBody)
            for u = 1, size do surface.DrawRect(rx + .45 * k, yOf(u) + row / 2 - .15 * k, .3 * k, .3 * k) end
        end
        for u = 1, size do
            if row >= fs + 3 or u % 2 == 1 then draw.SimpleText(u, font, numW, yOf(u) + row / 2, C.textMuted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER) end
        end
        local taken = {}
        for _, d in ipairs(ctx.S.devs or {}) do for u = d.u, d.u + NRACK.Defs[d.def].u - 1 do taken[u] = true end end
        surface.SetDrawColor(C.divider)
        for u = 1, size do if not taken[u] then surface.DrawOutlinedRect(ix, yOf(u) + 1, 19 * k, row - 2, 1) end end
        hits = {}
        local labels = {}
        for _, d in ipairs(ctx.S.devs or {}) do
            local def = NRACK.Defs[d.def]
            local y, h = yOf(d.u + def.u - 1), def.u * row
            local on = d.running
            if on == nil then on = H and H.running(ctx.S, d) end
            NRUI.DrawFront(d.def, d.parts and d.parts.nic or {}, ix, y, 19 * k, function(i) return levels[d.id .. ":" .. i] end, nil, on ~= false)
            if ctx.page.sel == d.id then surface.SetDrawColor(C.primaryText) surface.DrawOutlinedRect(ix - 1, y, 19 * k + 2, h, 2) end
            hits[#hits + 1] = { id = d.id, y1 = y, y2 = y + h }
            labels[#labels + 1] = { d = d, y = y + h / 2, on = on ~= false }
        end
        table.SortByMember(labels, "y", true)
        local lx, gap = x0 + rw + s(16), fs + s(5)
        for i, l in ipairs(labels) do l.ty = i > 1 and math.max(l.y, labels[i - 1].ty + gap) or l.y end
        for _, l in ipairs(labels) do
            surface.SetDrawColor(C.border) surface.DrawLine(x0 + rw + 2, l.y, lx - s(6), l.ty)
            draw.RoundedBox(s(4), lx, l.ty - s(4), s(8), s(8), l.on and C.success or C.error)
            local name = ctx.names[l.d.id] or l.d.def
            draw.SimpleText(name, ctx.page.sel == l.d.id and fontM or font, lx + s(14), l.ty, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            surface.SetFont(font)
            draw.SimpleText(" · " .. uRange(l.d), font, lx + s(14) + surface.GetTextSize(name), l.ty, C.textMuted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            -- live columns in the space beside the rack: power draw and state
            local pw = ctx.R.pw and ctx.R.pw[l.d.id]
            local cx = lx + s(300)
            if W - cx > s(200) then
                draw.SimpleText(pw and NRACK.Fmt.w(pw.now or 0) or "", font, cx + s(80), l.ty, C.textDim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
                local blocked = ctx.R.stormDevs and ctx.R.stormDevs[l.d.id]
                local maxHp = NRACK.GetConfig("DeviceHealth") or 250
                local hurt = l.d.hp and l.d.hp >= 0 and l.d.hp < maxHp * 0.5 and math.Round(l.d.hp / maxHp * 100)
                local word = not l.on and "Off" or blocked and "Broadcast storm" or hurt and ("Damaged " .. hurt .. "%") or (ctx.S.restarting and ctx.S.restarting[l.d.id]) and "Restarting" or "Running"
                draw.SimpleText(word, font, cx + s(104), l.ty, (not l.on or blocked or hurt) and C.error or C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            end
            hits[#hits + 1] = { id = l.d.id, y1 = l.ty - gap / 2, y2 = l.ty + gap / 2, x1 = lx }
        end
    end
    p:SetCursor("hand")
    p.OnMousePressed = function(self)
        local mx, my = self:CursorPos()
        for _, h in ipairs(hits) do
            if my >= h.y1 and my <= h.y2 and (not h.x1 or mx >= h.x1) then ctx.page.sel = h.id ctx.refresh() return end
        end
    end
end

local function details(col, ctx, levels)
    local d
    for _, x in ipairs(ctx.S.devs or {}) do if x.id == ctx.page.sel then d = x end end
    if not d then
        local p = NRUI.SectionPanel(col, { dock = TOP, margin = { 0, 0, 0, 16 } })
        NRUI.Empty(p, { title = "Nothing selected", body = "Click a device in the rack.", dock = TOP })
        if IsValid(ctx.rack) and NRACK.HealthFrac and NRACK.HealthFrac(ctx.rack) < 0.99 then
            local rp = NRUI.SectionPanel(col, { title = "Rack frame", dock = TOP, margin = { 0, 0, 0, 16 } })
            NRUI.KV(rp, { dock = TOP, rows = { { "Health", math.Round(NRACK.HealthFrac(ctx.rack) * 100) .. "%" } } })
            NRACK.App.RepairAlert(rp, ctx, ctx.rack, nil)
        end
        return
    end
    local def, H = NRACK.Defs[d.def], NRACK.SimHelpers
    local srv = def.kind == "server"
    local p = NRUI.SectionPanel(col, { title = ctx.names[d.id] or def.name, dock = TOP, margin = { 0, 0, 0, 16 }, right = function(h)
        NRUI.Badge2(h, { text = def.u .. "U", dock = RIGHT, margin = { 0, 4, 0, 3 } })
    end })
    local on = d.running
    if on == nil then on = H and H.running(ctx.S, d) end
    local nPorts, used = #NRACK.Ports(d.def, d.parts and d.parts.nic or {}), 0
    for key in pairs(levels) do if key:StartWith(d.id .. ":") then used = used + 1 end end
    local cs = 0
    for _, c in ipairs(ctx.S.contracts or {}) do if c.server == d.id then cs = cs + 1 end end
    local pw = ctx.R.pw and ctx.R.pw[d.id]
    local rows = {
        { "Model", def.name }, { "Position", uRange(d) },
        { "Status", on and { "Running", "good" } or { ctx.nr.breaker and "No power" or (ctx.nr.restarting or {})[d.id] and "Restarting" or "Off", "bad" } },
        { "Power now", Fmt.w(pw and pw.now or 0) },
    }
    if srv then
        rows[#rows + 1] = { "CPU load", Fmt.pct(d.load or (H and H.cpuLoad(ctx.S, d)) or 0) }
        rows[#rows + 1] = { "Contracts", tostring(cs) }
    end
    if def.ports then rows[#rows + 1] = { "Ports in use", used .. " of " .. nPorts } end
    local ent = Entity(tonumber(d.ent or d.id) or -1)
    if IsValid(ent) and NRACK.HealthFrac then
        local f = NRACK.HealthFrac(ent)
        rows[#rows + 1] = { "Health", { math.Round(f * 100) .. "%", f >= 0.99 and "good" or f >= 0.35 and "warn" or "bad" } }
    end
    NRUI.KV(p, { dock = TOP, rows = rows })
    NRACK.App.RepairAlert(p, ctx, ent, d.id)
    if def.ports then
        NRUI.PortDiagram(p, { S = ctx.S, R = ctx.R, dev = d, maxTile = 24, legend = true, dock = TOP, margin = { 0, 12, 0, 0 }, tooltip = "Click a port to patch it",
            onPort = function() ctx.go("ports", d.id) end })
    end
    local prob = NRACK.App.Problem(ctx.S, d)
    if prob ~= "" then NRUI.Alert(p, { kind = "bad", title = "Cannot start", body = prob .. ".", dock = TOP, margin = { 0, 10, 0, 0 } }) end
    local btns = NRUI.Blank(p)
    btns:Dock(TOP) btns:DockMargin(0, ctx.scale(12), 0, 0) btns:SetTall(ctx.scale(36))
    if srv then NRUI.Btn(btns, { text = "Edit parts", kind = "primary", dock = LEFT, margin = { 0, 0, 8, 0 }, onClick = function() ctx.go("servers", d.id) end }) end
    if def.ports then NRUI.Btn(btns, { text = "Ports", dock = LEFT, margin = { 0, 0, 8, 0 }, onClick = function() ctx.go("ports", d.id) end }) end
    NRUI.Btn(btns, { text = "Take out", dock = LEFT, onClick = function()
        NRUI.Confirm({ title = "Take " .. (ctx.names[d.id] or def.name) .. " out?", confirmText = "Take out", danger = true,
            message = "It slides out onto the floor in front of the rack." .. (cs > 0 and (" " .. cs .. " contract" .. (cs > 1 and "s go" or " goes") .. " offline until it is back.") or ""),
            onConfirm = function() ctx.send("unmount", { dev = d.id }) end })
    end })
    NRUI.Text(p, { text = "You can also press E on it in the world and carry it.", size = "small", color = "textMuted", dock = TOP, wrap = true, margin = { 0, 10, 0, 0 } })
end

NRACK.App.RegisterPage("rack", { title = "Rack", icon = "rack", order = 20, scroll = false, build = function(parent, ctx)
    local s = ctx.scale
    local levels = portLevels(ctx)
    local col = NRUI.Scroll2(parent, { dock = RIGHT })
    col:SetWide(s(380))
    col:DockMargin(s(16), 0, 0, 0)
    local used = 0
    for _, d in ipairs(ctx.S.devs or {}) do used = used + NRACK.Defs[d.def].u end
    local size = IsValid(ctx.rack) and ctx.rack:GetSize() or 42
    local left = NRUI.SectionPanel(parent, { title = (IsValid(ctx.rack) and ctx.rack:GetRackName() or "Rack") .. " · " .. size .. "U", flush = true, dock = FILL, right = function(h)
        NRUI.Text(h, { text = used .. " of " .. size .. " U used", color = "textDim", dock = RIGHT }):SizeToContentsX()
    end })
    elevation(left, ctx, levels)
    details(col, ctx, levels)
    local how = NRUI.SectionPanel(col, { title = "How to install", dock = TOP, margin = { 0, 0, 0, 16 } })
    for i, line in ipairs({ "1. Buy a device in F4. It appears in front of you.", "2. Pick it up (E, gravity gun or physics gun) and aim at a free space in this rack.", "3. Let go: it slides into the U you are looking at. A green outline shows where.", "4. To take one out, look at it and hold " .. string.upper(tostring(NRACK.GetConfig("PullKey") or "G")) .. ". E opens this app." }) do
        NRUI.Text(how, { text = line, wrap = true, dock = TOP, margin = { 0, i > 1 and 6 or 0, 0, 0 } })
    end
    if DarkRP and DarkRP.openF4Menu then
        NRUI.Btn(how, { text = "Open F4 shop", dock = TOP, margin = { 0, 12, 0, 0 }, onClick = function() NRACK.App.Close() DarkRP.openF4Menu() end })
    end
end })
