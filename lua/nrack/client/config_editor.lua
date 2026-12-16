-- In-game config editor (admins), in the rack app's look: one tab per category plus Prices, search across every tab,
-- Reset on each changed field. Every change is sent to the server, which validates and saves it.
NRACK = NRACK or {}
NRACK.Overrides = NRACK.Overrides or {}
local frame, body, rebuild
local view = { tab = nil, search = "", price = nil }

local function send(key, value, reset)
    net.Start("nrack_config")
    net.WriteString("set")
    net.WriteString(key)
    net.WriteBool(reset)
    if not reset then net.WriteString(util.TableToJSON({ v = value })) end
    net.SendToServer()
end

local function listText(v) return type(v) == "table" and table.concat(v, ", ") or "" end
local function parseList(s)
    local out = {}
    for part in string.gmatch(s, "[^,]+") do part = string.Trim(part); if part ~= "" then out[#out + 1] = part end end
    return out
end
local function money(n) return n and NRACK.Fmt.money(n) or "" end
local function matches(...)
    if view.search == "" then return true end
    for _, s in ipairs({ ... }) do if s and string.find(string.lower(s), view.search, 1, true) then return true end end
    return false
end

-- Entry that sends on Enter or when it loses focus.
local function entry(parent, value, commit, opts)
    local e = NRUI.Input(parent, { dock = FILL, numeric = opts and opts.numeric, placeholder = opts and opts.placeholder, value = value })
    local last = e:GetValue()
    local function go() local v = e:GetValue() if v ~= last then last = v commit(v) end end
    e.OnEnter = go
    local base = e.OnLoseFocus
    e.OnLoseFocus = function(self) if base then base(self) end go() end
    return e
end

-- One setting: label and help on the left; control, then Reset (only when changed) on the right.
local function fieldRow(parent, f)
    local UI, S = NRUI, NRUI.S
    local changed, cur = NRACK.Overrides[f.key] ~= nil, NRACK.GetConfig(f.key)
    local r = vgui.Create("DPanel", parent)
    r:Dock(TOP) r:SetTall(S(f.help and 58 or 46))
    r.Paint = function(_, w, h) surface.SetDrawColor(UI.Theme.Color.divider) surface.DrawRect(0, h - 1, w, 1) end
    local right = vgui.Create("DPanel", r)
    right:Dock(RIGHT) right:SetWide(S(380)) right:DockPadding(0, S(f.help and 13 or 7), 0, S(f.help and 13 or 7)) right.Paint = nil
    if changed then UI.Btn(right, { text = "Reset", small = true, kind = "ghost", dock = RIGHT, margin = { 8, 0, 0, 0 }, onClick = function() send(f.key, nil, true) end }) end
    local ctl = vgui.Create("DPanel", right)
    ctl:Dock(FILL) ctl.Paint = nil
    if f.type == "bool" then
        UI.Toggle(ctl, { value = cur == true, dock = RIGHT, margin = { 0, 6, 0, 6 }, onChange = function(v) send(f.key, v, false) end })
    elseif f.options then
        local opts = {}
        for i, o in ipairs(f.options) do opts[i] = { o, o } end
        UI.Segmented(ctl, { options = opts, value = cur, dock = RIGHT, onChange = function(v) send(f.key, v, false) end })
    elseif f.type == "number" then
        entry(ctl, tostring(cur), function(v) send(f.key, tonumber(v), false) end, { numeric = true })
    elseif f.type == "jobs" or f.type == "groups" then
        entry(ctl, listText(cur), function(v) send(f.key, parseList(v), false) end, { placeholder = f.type == "jobs" and "Empty = every job" or "superadmin, admin" })
    else
        entry(ctl, tostring(cur or ""), function(v) send(f.key, v, false) end)
    end
    local left = vgui.Create("DPanel", r)
    left:Dock(FILL) left:DockPadding(0, S(f.help and 9 or 13), S(16), 0) left.Paint = nil
    UI.Text(left, { text = f.label .. (changed and "  ·  changed" or ""), weight = 500, dock = TOP, color = changed and "primaryText" or "text" })
    local note = (f.help or "") .. (f.restart and ((f.help and "  " or "") .. "Applies after a map change.") or "")
    if note ~= "" then UI.Text(left, { text = note, size = "small", color = "textDim", dock = TOP, margin = { 0, 2, 0, 0 } }) end
end

local function categories()
    local out, seen = {}, {}
    for _, f in ipairs(NRACK.ConfigSchema) do
        if f.type ~= "price" and not seen[f.category] then seen[f.category] = true out[#out + 1] = { f.category, f.category } end
    end
    out[#out + 1] = { "Prices", "Prices" }
    return out
end

local function buildSettings(parent)
    local UI = NRUI
    local panel, cat, any = nil, nil, false
    for _, f in ipairs(NRACK.ConfigSchema) do
        if f.type ~= "price" and (view.search ~= "" or f.category == view.tab) and matches(f.label, f.help, f.key) then
            if f.category ~= cat then
                cat = f.category
                panel = UI.SectionPanel(parent, { title = cat, dock = TOP, margin = { 0, 0, 0, 12 } })
            end
            fieldRow(panel, f)
            any = true
        end
    end
    return any
end

local function buildPrices(parent)
    local UI, S = NRUI, NRUI.S
    local over = NRACK.Overrides.Prices or {}
    local rows, sel = {}, nil
    for _, it in ipairs(NRACK.PriceItems) do
        if matches(it.name, it.group, it.key) then
            local r = { key = it.key, name = it.name, group = it.group, base = it.base, now = NRACK.Price(it.key), over = over[it.key] }
            rows[#rows + 1] = r
            if r.key == view.price then sel = r end
        end
    end
    if #rows == 0 then return false end
    -- edit bar for the selected item, above the list so it stays in view
    local bar = UI.SectionPanel(parent, { title = sel and sel.name or "Prices", dock = TOP, margin = { 0, 0, 0, 12 } })
    if sel then
        local line = vgui.Create("DPanel", bar)
        line:Dock(TOP) line:SetTall(S(36)) line.Paint = nil
        if sel.over then UI.Btn(line, { text = "Reset", small = true, kind = "ghost", dock = RIGHT, margin = { 8, 3, 0, 3 }, onClick = function() send("Prices." .. sel.key, nil, true) end }) end
        local holder = vgui.Create("DPanel", line)
        holder:Dock(RIGHT) holder:SetWide(S(220)) holder.Paint = nil
        entry(holder, sel.over and tostring(sel.over) or "", function(v)
            if v == "" then send("Prices." .. sel.key, nil, true) else send("Prices." .. sel.key, tonumber(v), false) end
        end, { numeric = true, placeholder = "Default " .. money(math.Round(sel.base * NRACK.GetConfig("PriceMultiplier"))) })
        UI.Text(line, { text = "Catalogue price " .. money(sel.base) .. " times the multiplier, unless you set one here.", color = "textDim", dock = FILL })
    else
        UI.Text(bar, { text = "Pick an item to give it its own price. Empty prices use the catalogue price times the price multiplier.", color = "textDim", wrap = true, dock = TOP })
    end
    local list = UI.SectionPanel(parent, { flush = true, dock = TOP })
    UI.Table(list, {
        columns = {
            { "Item", "name" },
            { "Group", "group", width = 200 },
            { "Catalogue", function(r) return money(r.base) end, align = "r", width = 120 },
            { "Now", function(r) return r.over and { text = money(r.now), kind = "primaryText" } or money(r.now) end, align = "r", width = 120 },
        },
        rows = rows, key = function(r) return r.key end, selectedKey = view.price, dock = TOP,
        onSelect = function(r) view.price = r.key rebuild() end,
    })
    return true
end

rebuild = function()
    if not IsValid(body) then return end
    local scroll = body:GetVBar():GetScroll()
    body:Clear()
    local any
    if view.search == "" then
        any = view.tab == "Prices" and buildPrices(body) or buildSettings(body)
    else
        local a = buildSettings(body)
        any = buildPrices(body) or a
    end
    if not any then NRUI.Empty(body, { title = "Nothing matches", body = "Try another word.", dock = TOP }) end
    timer.Simple(0, function() if IsValid(body) then body:GetVBar():SetScroll(scroll) end end)
end

function NRACK.OpenConfig()
    if not NRUI or not NRUI.SectionPanel then return chat.AddText(Color(240, 96, 92), "[Neural Rack] The config editor UI failed to load.") end
    if IsValid(frame) then frame:Remove() end
    local UI, S = NRUI, NRUI.S
    UI.ApplyTheme()
    local cats = categories()
    view.tab = view.tab or cats[1][1]
    frame = UI.Frame({ title = "Neural Rack config", w = math.min(S(980), ScrW() * 0.92), h = math.min(S(820), ScrH() * 0.9) })
    frame:DockPadding(S(20), S(68), S(20), S(20))
    UI.Text(frame, { text = "Changes save when you press Enter, leave a field or click a switch. Job on/off and colour are only in lua/nrack/nrack_config.lua.",
        size = "small", color = "textDim", wrap = true, dock = TOP, margin = { 0, 0, 0, 10 } })
    local top = vgui.Create("DPanel", frame)
    top:Dock(TOP) top:SetTall(S(40)) top:DockMargin(0, 0, 0, S(12)) top.Paint = nil
    local search = vgui.Create("DPanel", top)
    search:Dock(RIGHT) search:SetWide(S(240)) search.Paint = nil
    local e = NRUI.Input(search, { dock = FILL, placeholder = "Search settings and prices", value = view.search })
    e.OnChange = function(self) view.search = string.lower(string.Trim(self:GetValue())) rebuild() end
    UI.Tabs(top, { options = cats, value = view.tab, dock = FILL, margin = { 0, 0, 16, 0 }, onChange = function(v) view.tab = v rebuild() end })
    body = UI.Scroll2(frame, { dock = FILL })
    rebuild()
end

concommand.Add("nrack_config", function()
    if not NRACK.CanConfigure(LocalPlayer()) then return chat.AddText(Color(240, 96, 92), "[Neural Rack] You do not have permission to change the config.") end
    NRACK.OpenConfig()
end)

net.Receive("nrack_config", function()
    local kind = net.ReadString()
    if kind == "open" then return NRACK.OpenConfig() end
    if kind ~= "sync" then return end
    local n = net.ReadUInt(16)
    local t = util.JSONToTable(util.Decompress(net.ReadData(n)) or "") or {}
    NRACK.Overrides = t.o or {}
    if NRACK.PatchJob then NRACK.PatchJob(t.job) end
    hook.Run("NRACK.ConfigChanged")
    -- rebuild to show the new values, but never under the admin's cursor while they type
    local focus = vgui.GetKeyboardFocus()
    if IsValid(frame) and not (IsValid(focus) and focus:HasParent(body)) then rebuild() end
end)

local function request() net.Start("nrack_config") net.WriteString("get") net.SendToServer() end
hook.Add("InitPostEntity", "NRACK.Config", request)
if IsValid(LocalPlayer()) then request() end -- Lua refresh while connected
