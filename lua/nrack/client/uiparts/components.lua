-- Neural Rack UI components on top of the bundled kit: "unifi" palettes, resolution scaling, Roboto fonts and the
-- widgets the rack app pages use (see RUNTIME_API.md section 3). Sizes in opts are design px at 1080p; NRUI.S scales them.
NRUI = NRUI or {}

-- Shortens text to fit `w` px in `font`, ending in "…". Removes whole UTF-8 characters, so it always gets shorter.
function NRUI.FitText(text, font, w)
    surface.SetFont(font)
    if surface.GetTextSize(text) <= w then return text end
    while #text > 0 and surface.GetTextSize(text .. "…") > w do
        -- drop the last character: step back over UTF-8 continuation bytes (0x80-0xBF) to its first byte; never throws on bad UTF-8
        local i = #text
        while i > 1 and text:byte(i) >= 0x80 and text:byte(i) < 0xC0 do i = i - 1 end
        text = text:sub(1, i - 1)
    end
    return text .. "…"
end
local UI, Theme = NRUI, NRUI.Theme

---------------------------------------------------------------- palettes (same values as design/kit.css)
Theme.Palettes.dark = {
    bg = Color(19, 20, 22), header = Color(24, 25, 28), panel = Color(27, 28, 31), panelAlt = Color(34, 36, 40), panelHi = Color(46, 48, 53), field = Color(19, 20, 22), border = Color(54, 57, 63), divider = Color(39, 41, 45), text = Color(230, 232, 235), textDim = Color(152, 157, 165), textMuted = Color(115, 120, 129), success = Color(57, 181, 74), warn = Color(240, 165, 40), error = Color(235, 72, 72), errorFill = Color(200, 45, 45), series1 = Color(64, 144, 255), series2 = Color(201, 133, 0), rackBody = Color(11, 12, 14), rail = Color(51, 55, 61), accent = Color(0, 111, 255), primaryDown = Color(0, 90, 210),
}
Theme.Palettes.light = {
    bg = Color(245, 246, 247), header = Color(255, 255, 255), panel = Color(255, 255, 255), panelAlt = Color(242, 243, 245), panelHi = Color(228, 230, 234), field = Color(255, 255, 255), border = Color(212, 215, 220), divider = Color(232, 234, 237), text = Color(33, 36, 41), textDim = Color(95, 101, 110), textMuted = Color(122, 128, 137), success = Color(34, 150, 60), warn = Color(184, 116, 0), error = Color(210, 50, 50), errorFill = Color(205, 45, 45), series1 = Color(0, 111, 255), series2 = Color(184, 114, 0), rackBody = Color(11, 12, 14), rail = Color(51, 55, 61), accent = Color(0, 111, 255), primaryDown = Color(0, 90, 210),
}
UI.Accents = {
    blue = { primary = Color(0, 111, 255), primaryHover = Color(38, 133, 255), textDark = Color(77, 151, 255), textLight = Color(0, 95, 220) },
    green = { primary = Color(18, 128, 92), primaryHover = Color(23, 148, 107), textDark = Color(70, 199, 152), textLight = Color(13, 107, 76) },
    violet = { primary = Color(122, 79, 224), primaryHover = Color(139, 99, 234), textDark = Color(181, 155, 255), textLight = Color(98, 56, 201) },
    orange = { primary = Color(189, 79, 13), primaryHover = Color(208, 93, 23), textDark = Color(255, 157, 98), textLight = Color(163, 67, 10) },
}

local cvTheme = CreateClientConVar("nrack_ui_theme", "dark", true, false, "Neural Rack app theme: dark or light")
local cvAccent = CreateClientConVar("nrack_ui_accent", "blue", true, false, "Neural Rack app accent: blue, green, violet, orange")
local cvScale = CreateClientConVar("nrack_ui_scale", "100", true, false, "Neural Rack app size in percent (80-130)", 80, 130)

function UI.ApplyTheme()
    local name = cvTheme:GetString() == "light" and "light" or "dark"
    Theme.SetPalette(name)
    local a = UI.Accents[cvAccent:GetString()] or UI.Accents.blue
    Theme.Color.primary, Theme.Color.primaryHover = a.primary, a.primaryHover
    Theme.Color.primaryText = name == "light" and a.textLight or a.textDark
end
UI.ApplyTheme()

---------------------------------------------------------------- scale and fonts
local scale = 1
function UI.UpdateScale()
    scale = math.Clamp(math.min(ScrW() / 1920, ScrH() / 1080), 0.8, 3) * math.Clamp(cvScale:GetFloat(), 80, 130) / 100
end
UI.UpdateScale()
function UI.Scale() return scale end
function UI.S(px) return math.Round(px * scale) end

local made = {}
-- Font at design size px (never below 12 on screen); the name carries the real size, so a scale change simply makes new fonts.
function UI.F(px, weight)
    local real = math.max(12, math.Round(px * scale))
    weight = weight or 400
    local name = "NRUI.R" .. real .. "." .. weight
    if not made[name] then
        surface.CreateFont(name, { font = "Roboto", size = real, weight = weight, antialias = true, extended = true })
        made[name] = true
    end
    return name
end
UI.FontSize = { tiny = 12, small = 13, body = 15, sub = 17, head = 21, big = 28 }
function UI.Font(kind, weight) return UI.F(UI.FontSize[kind] or 15, weight) end

local function onChange()
    UI.UpdateScale()
    UI.ApplyTheme()
    hook.Run("NRUI.Restyle")
end
cvars.AddChangeCallback("nrack_ui_theme", onChange, "nrui")
cvars.AddChangeCallback("nrack_ui_accent", onChange, "nrui")
cvars.AddChangeCallback("nrack_ui_scale", onChange, "nrui")
hook.Add("OnScreenSizeChanged", "nrui_scale", onChange)

---------------------------------------------------------------- helpers
local C = Theme.Color
local S = UI.S
local DOCKS = { top = TOP, bottom = BOTTOM, left = LEFT, right = RIGHT, fill = FILL }

local function common(p, o)
    if o.dock then p:Dock(DOCKS[o.dock] or o.dock) end
    if o.margin then
        local m = istable(o.margin) and o.margin or { o.margin, o.margin, o.margin, o.margin }
        p:DockMargin(S(m[1] or 0), S(m[2] or 0), S(m[3] or 0), S(m[4] or 0))
    end
    if o.tall then p:SetTall(S(o.tall)) end
    if o.wide then p:SetWide(S(o.wide)) end
    if o.tooltip then p:SetTooltip(o.tooltip) end
    return p
end
UI.Common = common

-- 80 % warn, 98 % full: the same thresholds everywhere.
function UI.Level(f) return (f or 0) >= .98 and "bad" or (f or 0) >= .8 and "warn" or "" end
function UI.LevelColor(f)
    local l = UI.Level(f)
    return l == "bad" and C.error or l == "warn" and C.warn or C.series1
end
local KIND_COLOR = { good = "success", warn = "warn", bad = "error", info = "primaryText", [""] = "text" }
function UI.KindColor(kind) return C[KIND_COLOR[kind or ""] or kind] or C.text end

local function blank(parent) local p = vgui.Create("DPanel", parent) p.Paint = nil return p end
UI.Blank = blank

---------------------------------------------------------------- icons (materials/nrack/ui, made by tools/make_ui_icons.py)
-- Each icon is pre-rendered at these sizes (plus 128 px); keep in step with tools/make_ui_icons.py SIZES.
local ICON_PX = { 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 64 }
local iconMats = {}
local function iconFile(px)
    for _, s in ipairs(ICON_PX) do if math.abs(s - px) <= 1 then return s, s end end  -- near a file: draw it 1:1
    for _, s in ipairs(ICON_PX) do if s > px then return s, px end end                -- else shrink the next one up
    return 128, px
end
-- 1:1 draws use no filtering (GMod's "smooth" softens even a 1:1 texture); scaled draws filter.
function UI.IconMat(name, px)
    local file, d = iconFile(math.Round(px or 64))
    local key = file == 128 and name or (name .. "_" .. file)
    local crisp = d == file
    local ck = crisp and key or key .. "~s"
    local m = iconMats[ck]
    if not m then m = Material("nrack/ui/" .. key .. ".png", crisp and "" or "smooth") iconMats[ck] = m end
    return m
end
-- Draws on whole pixels at a pre-rendered size where one is within 1 px (centred in the asked box), so lines stay crisp.
function UI.DrawIcon(name, x, y, size, col)
    local file, d = iconFile(math.Round(size))
    -- small sizes sit top-left in a power-of-two canvas (GMod blurs other sizes): draw the whole canvas
    local pot = file
    if file < 128 then pot = 16 while pot < file do pot = pot * 2 end end
    local c = pot * d / file
    surface.SetMaterial(UI.IconMat(name, size))
    surface.SetDrawColor(col or C.text)
    surface.DrawTexturedRect(math.Round(x + (size - d) / 2), math.Round(y + (size - d) / 2), c, c)
    draw.NoTexture()
end
UI.KindIcon = { gateway = "gateway", switch = "switch", firewall = "firewall", server = "server", nas = "nas", ups = "ups", battery = "ups", pdu = "pdu", patch = "switch", display = "display", blank = "rack", wall = "wallport", antenna = "antenna" }
function UI.DevIcon(def) local d = NRACK.Defs[def] return d and UI.KindIcon[d.kind] or "server" end

function UI.Text(parent, o)
    local l = vgui.Create("DLabel", parent)
    l:SetText(o.text or "")
    l:SetFont(o.font or UI.Font(o.size or "body", o.weight))
    l:SetTextColor(o.color and (IsColor(o.color) and o.color or C[o.color]) or C.text)
    if o.wrap then l:SetWrap(true) l:SetAutoStretchVertical(true) else l:SizeToContentsY() end
    l:SetContentAlignment(o.align or 4)
    -- docked to a side, a label is as wide as its text (DLabel defaults to 64 px and cuts it off)
    if not o.wrap and not o.wide and (o.dock == LEFT or o.dock == RIGHT or o.dock == "left" or o.dock == "right") then l:SizeToContentsX() end
    return common(l, o)
end

-- Button sized to its text. kind: "" | "primary" | "danger" | "ghost"; small: true
function UI.Btn(parent, o)
    local b = vgui.Create("DButton", parent)
    b:SetText("")
    local font = UI.Font(o.small and "small" or "body", 500)
    surface.SetFont(font)
    local tw = surface.GetTextSize(o.text or "")
    b:SetSize(tw + S(o.small and 20 or 28), S(o.small and 29 or 36))
    b.Paint = function(self, w, h)
        local dis = self:GetDisabled()
        local bg = o.kind == "primary" and (self:IsHovered() and not dis and C.primaryHover or C.primary)
            or o.kind == "danger" and C.errorFill or o.kind == "ghost" and (self:IsHovered() and C.panelHi or nil)
            or (self:IsHovered() and not dis and C.panelHi or C.panelAlt)
        if bg then draw.RoundedBox(S(4), 0, 0, w, h, bg) end
        if not o.kind or o.kind == "" then surface.SetDrawColor(C.border) surface.DrawOutlinedRect(0, 0, w, h, 1) end
        local fg = (o.kind == "primary" or o.kind == "danger") and color_white or C.text
        draw.SimpleText(o.text or "", font, w / 2, h / 2, dis and C.textMuted or fg, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    if o.disabled then b:SetDisabled(true) end
    if o.onClick then b.DoClick = function() if not b:GetDisabled() then o.onClick(b) end end end
    return common(b, o)
end

-- .panel + .phead from the draft. right(head) adds controls docked RIGHT. Children dock below the header.
function UI.SectionPanel(parent, o)
    local p = vgui.Create("DPanel", parent)
    p.Paint = function(_, w, h)
        draw.RoundedBox(S(8), 0, 0, w, h, C.panel)
        if Theme.PaletteName == "light" then surface.SetDrawColor(C.divider) surface.DrawOutlinedRect(0, 0, w, h, 1) end
    end
    local pad = o.flush and 0 or S(16)
    p:DockPadding(pad, pad, pad, pad)
    if o.title then
        local head = blank(p)
        head:Dock(TOP)
        head:SetTall(S(28))
        if o.flush then head:DockMargin(S(16), S(10), S(16), S(6)) else head:DockMargin(0, 0, 0, S(10)) end
        local title = UI.Text(head, { text = string.upper(o.title), size = "small", weight = 700, color = "textDim", dock = LEFT })
        title:SizeToContentsX()
        if o.right then o.right(head) end
        p.head = head
    end
    -- grows to fit its docked children unless it fills its parent;
    -- grow = false: a full-height drawer docked to a side keeps the height its dock gives it
    if o.grow ~= false and o.dock ~= "fill" and o.dock ~= FILL then
        p.PerformLayout = function(self)
            local _, _, _, pb = self:GetDockPadding()
            local bottom = 0
            for _, c in ipairs(self:GetChildren()) do
                if c:IsVisible() then local _, _, _, mb = c:GetDockMargin() bottom = math.max(bottom, c:GetY() + c:GetTall() + mb) end
            end
            if self:GetTall() ~= bottom + pb then self:SetTall(bottom + pb) end
        end
    end
    return common(p, o)
end

-- Text input: dark field, 1 px border that turns the accent colour on focus, theme font and placeholder.
-- o = { value, placeholder, numeric, onEnter(text), onChange(text), tall, dock, margin, wide }
function UI.Input(parent, o)
    local wrap = vgui.Create("DPanel", parent)
    wrap:SetTall(S(o.tall or 36))
    wrap:DockPadding(S(10), 0, S(10), 0)
    local font = UI.Font("body")
    local e = vgui.Create("DTextEntry", wrap)
    e:Dock(FILL)
    e:SetFont(font)
    if o.numeric then e:SetNumeric(true) end
    e:SetValue(tostring(o.value or ""))
    e.placeholder = o.placeholder
    e.Paint = function(self, w, h)
        if self:GetValue() == "" and self.placeholder and not self:HasFocus() then
            draw.SimpleText(self.placeholder, font, S(2), h / 2, C.textMuted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        self:DrawTextEntryText(C.text, C.primary, C.text)
    end
    wrap.Paint = function(_, w, h)
        draw.RoundedBox(S(6), 0, 0, w, h, e:HasFocus() and C.primary or C.border)
        draw.RoundedBox(S(5), 1, 1, w - 2, h - 2, C.field)
    end
    wrap.OnMousePressed = function() e:RequestFocus() end
    if o.onEnter then e.OnEnter = function(self) o.onEnter(self:GetValue()) end end
    if o.onChange then e.OnChange = function(self) o.onChange(self:GetValue()) end end
    e.wrapper = wrap
    common(wrap, o)
    return e
end

function UI.Status(parent, o)
    local p = vgui.Create("DPanel", parent)
    local font = UI.Font(o.size or "body")
    surface.SetFont(font)
    local tw = surface.GetTextSize(o.text or "")
    p:SetSize(tw + S(18), S(22))
    p.Paint = function(_, w, h)
        draw.RoundedBox(S(5), 0, h / 2 - S(4.5), S(9), S(9), o.kind == "" and C.textMuted or UI.KindColor(o.kind))
        draw.SimpleText(o.text or "", font, S(17), h / 2, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    return common(p, o)
end

function UI.Badge2(parent, o)
    local p = vgui.Create("DPanel", parent)
    local font = UI.Font("small", 500)
    surface.SetFont(font)
    local tw = surface.GetTextSize(o.text or "")
    p:SetSize(tw + S(16), S(23))
    p.Paint = function(_, w, h)
        draw.RoundedBox(S(4), 0, 0, w, h, o.color and C[o.color] or C.panelHi)
        draw.SimpleText(o.text or "", font, w / 2, h / 2, o.color == "errorFill" and color_white or C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    return common(p, o)
end

-- items = { { value, label, level = "" | "warn" | "bad" | "good" } }
function UI.StatStrip(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:SetTall(S(o.tall or 58))
    local fv, fl = UI.Font("big", 500), UI.Font("small")
    p.Paint = function(_, w, h)
        local n = #o.items
        if n == 0 then return end
        local cw = w / n
        -- one size for every value in the strip: the largest that fits them all (mixed sizes looked broken)
        local font
        for _, f in ipairs({ fv, UI.Font("head", 500), UI.Font("sub", 500) }) do
            font = f
            surface.SetFont(f)
            local fits = true
            for _, it in ipairs(o.items) do if surface.GetTextSize(it.value or "") > cw - S(28) then fits = false break end end
            if fits then break end
        end
        for i, it in ipairs(o.items) do
            local x = (i - 1) * cw + (i > 1 and S(24) or 0)
            if i > 1 then surface.SetDrawColor(C.divider) surface.DrawRect((i - 1) * cw, 0, 1, h) end
            local col = (it.level and it.level ~= "") and UI.KindColor(it.level) or C.text
            draw.SimpleText(UI.FitText(it.value or "", font, cw - S(28)), font, x, h * .42, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.SimpleText(UI.FitText(it.label or "", fl, cw - S(28)), fl, x, h * .82, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end
    p.SetItems = function(_, items) o.items = items end
    o.tall = nil
    return common(p, o)
end

function UI.Meter(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:SetTall(S(7))
    p.Paint = function(_, w, h)
        local f = (o.max and o.max > 0) and math.Clamp((o.value or 0) / o.max, 0, 1) or 0
        draw.RoundedBox(h / 2, 0, 0, w, h, C.panelHi)
        -- o.kind: a fixed colour (good | warn | bad) for meters where full is good news; default: colour by how full
        if f > 0 then draw.RoundedBox(h / 2, 0, 0, math.max(h, w * f), h, o.kind and UI.KindColor(o.kind) or UI.LevelColor(f)) end
    end
    if o.label then p:SetTooltip(o.label) end
    return common(p, o)
end

-- rows = { { k, v } }, v a string or { text, color }
function UI.KV(parent, o)
    local p = blank(parent)
    local fk, rowH = UI.Font("body"), S(26)
    p:SetTall(#o.rows * rowH)
    p.Paint = function(_, w)
        for i, r in ipairs(o.rows) do
            local y = (i - 0.5) * rowH
            draw.SimpleText(r[1], fk, 0, y, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            local v = r[2]
            draw.SimpleText(istable(v) and v[1] or tostring(v), fk, w, y, istable(v) and (IsColor(v[2]) and v[2] or UI.KindColor(v[2])) or C.text, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end
    end
    return common(p, o)
end

-- Side-by-side columns as tall as the tallest one. o = { widths = { w1, w2, ... }, gap = 16, dock, margin }
-- A width <= 1 is a share of the row, > 1 is design px, 0 takes what is left. Put children in each column with dock = TOP.
-- Columns are placed by hand: docked columns would take their height from the row, whose height comes from the columns.
function UI.Columns(parent, o)
    local row = blank(parent)
    row:Dock(TOP)
    local cols = {}
    for i = 1, #o.widths do
        local c = blank(row)
        c.PerformLayout = function(self)
            local bottom = 0
            for _, ch in ipairs(self:GetChildren()) do
                if ch:IsVisible() then local _, _, _, mb = ch:GetDockMargin() bottom = math.max(bottom, ch:GetY() + ch:GetTall() + mb) end
            end
            if self:GetTall() ~= bottom then self:SetTall(bottom) end
        end
        cols[i] = c
    end
    row.PerformLayout = function(self, w)
        local gap = S(o.gap or 16)
        local free, fills = w - gap * (#cols - 1), 0
        local ws = {}
        for i, v in ipairs(o.widths) do
            if v == 0 then fills = fills + 1 else ws[i] = math.floor(v <= 1 and v * (w - gap * (#cols - 1)) or S(v)) free = free - ws[i] end
        end
        local x, tall = 0, 0
        for i, c in ipairs(cols) do
            local cw = ws[i] or math.floor(math.max(0, free) / math.max(fills, 1))
            c:SetPos(x, 0)
            c:SetWide(cw)
            c:InvalidateChildren(true) -- lays out every section in it, then sizes the column to them
            tall = math.max(tall, c:GetTall())
            x = x + cw + gap
        end
        if self:GetTall() ~= tall then self:SetTall(tall) end
    end
    common(row, { margin = o.margin })
    return cols, row
end

-- action = { text, onClick }: a button under the text
function UI.Empty(parent, o)
    local p = blank(parent)
    local btnH = o.action and S(52) or 0
    p:SetTall(S(o.tall or 110) + btnH)
    local ft, fb = UI.Font("body", 500), UI.Font("body")
    p.Paint = function(_, w, h)
        local cy = (h - btnH) / 2
        draw.SimpleText(o.title or "", ft, w / 2, cy - S(10), C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText(o.body or "", fb, w / 2, cy + S(12), C.textDim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    if o.action then
        local b = UI.Btn(p, { text = o.action.text, kind = "primary", onClick = o.action.onClick })
        p.PerformLayout = function(self, w, h) b:SetPos((w - b:GetWide()) / 2, h - btnH) end -- Btn sizes itself to its text
    end
    return common(p, o)
end

-- kind: good | warn | bad; action = { text, onClick }
function UI.Alert(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:DockPadding(S(40), S(10), S(14), S(10))
    p.Paint = function(_, w, h)
        draw.RoundedBox(S(6), 0, 0, w, h, C.panelAlt)
        surface.SetDrawColor(C.border) surface.DrawOutlinedRect(0, 0, w, h, 1)
        draw.RoundedBox(S(3), S(14), S(15), S(12), S(12), UI.KindColor(o.kind))
    end
    if o.action then UI.Btn(p, { text = o.action.text, small = true, dock = RIGHT, margin = { 10, 4, 0, 4 }, onClick = o.action.onClick }) end
    local body = blank(p) body:Dock(FILL)
    UI.Text(body, { text = o.title or "", weight = 500, dock = TOP, wrap = true })
    if o.body and o.body ~= "" then UI.Text(body, { text = o.body, color = "textDim", size = "small", dock = TOP, wrap = true, margin = { 0, 2, 0, 0 } }) end
    -- wrapped labels need a layout pass before the height is known
    p.PerformLayout = function(self)
        local h = 0
        for _, c in ipairs(body:GetChildren()) do local _, t, _, b = c:GetDockMargin() h = h + c:GetTall() + t + b end
        local want = math.max(S(44), h + S(20))
        if self:GetTall() ~= want then self:SetTall(want) end
    end
    return common(p, o)
end

-- options = { { value, label } }
function UI.Segmented(parent, o)
    local p = vgui.Create("DPanel", parent)
    local font = UI.Font("body")
    surface.SetFont(font)
    local widths, total = {}, S(6)
    for i, op in ipairs(o.options) do widths[i] = surface.GetTextSize(op[2]) + S(24) total = total + widths[i] end
    p:SetSize(total, S(36))
    p.Paint = function(_, w, h)
        draw.RoundedBox(S(6), 0, 0, w, h, C.panelAlt)
        local x = S(3)
        for i, op in ipairs(o.options) do
            local on = op[1] == o.value
            if on then draw.RoundedBox(S(4), x, S(3), widths[i], h - S(6), Theme.PaletteName == "light" and C.panel or C.panelHi) end
            draw.SimpleText(op[2], on and UI.Font("body", 500) or font, x + widths[i] / 2, h / 2, on and C.text or C.textDim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            x = x + widths[i]
        end
    end
    p:SetCursor("hand")
    p.OnMousePressed = function(self)
        local mx = self:CursorPos()
        local x = S(3)
        for i, op in ipairs(o.options) do
            if mx >= x and mx < x + widths[i] then
                if op[1] ~= o.value then o.value = op[1] if o.onChange then o.onChange(op[1]) end end
                return
            end
            x = x + widths[i]
        end
    end
    return common(p, o)
end

function UI.Tabs(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:SetTall(S(38))
    local font, fontOn = UI.Font("body"), UI.Font("body", 500)
    local function spans(w)
        surface.SetFont(fontOn)
        local x, out = 0, {}
        for i, op in ipairs(o.options) do local tw = surface.GetTextSize(op[2]) out[i] = { x, tw } x = x + tw + S(22) end
        return out
    end
    p.Paint = function(_, w, h)
        surface.SetDrawColor(C.divider) surface.DrawRect(0, h - 1, w, 1)
        for i, sp in ipairs(spans(w)) do
            local op, on = o.options[i], o.options[i][1] == o.value
            draw.SimpleText(op[2], on and fontOn or font, sp[1], h / 2 - S(2), on and C.text or C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            if on then surface.SetDrawColor(C.primaryText) surface.DrawRect(sp[1], h - S(2), sp[2], S(2)) end
        end
    end
    p:SetCursor("hand")
    p.OnMousePressed = function(self)
        local mx = self:CursorPos()
        for i, sp in ipairs(spans(self:GetWide())) do
            if mx >= sp[1] and mx <= sp[1] + sp[2] + S(10) then
                local v = o.options[i][1]
                if v ~= o.value then o.value = v if o.onChange then o.onChange(v) end end
                return
            end
        end
    end
    return common(p, o)
end

function UI.Toggle(parent, o)
    local p = vgui.Create("DButton", parent)
    p:SetText("")
    p:SetSize(S(40), S(22))
    p.Paint = function(_, w, h)
        draw.RoundedBox(h / 2, 0, 0, w, h, o.value and C.primary or C.border)
        local k = h - S(6)
        draw.RoundedBox(k / 2, o.value and (w - k - S(3)) or S(3), S(3), k, k, color_white)
    end
    p.DoClick = function() o.value = not o.value if o.onChange then o.onChange(o.value) end end
    return common(p, o)
end

function UI.Slider(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:SetTall(S(22))
    local function frac() return (o.value - o.min) / (o.max - o.min) end
    -- the track is inset by the thumb radius so the thumb is never cut off at min or max
    p.Paint = function(_, w, h)
        local r = S(8)
        local tw = w - r * 2
        draw.RoundedBox(S(2), r, h / 2 - S(2), tw, S(4), C.panelHi)
        draw.RoundedBox(S(2), r, h / 2 - S(2), tw * frac(), S(4), C.primary)
        draw.RoundedBox(r, r + tw * frac() - r, h / 2 - r, r * 2, r * 2, color_white)
    end
    local function set(self)
        local r = S(8)
        local x = math.Clamp((self:CursorPos() - r) / math.max(1, self:GetWide() - r * 2), 0, 1)
        local v = math.Round((o.min + x * (o.max - o.min)) / (o.step or 1)) * (o.step or 1)
        if v ~= o.value then o.value = v if o.onChange then o.onChange(v, true) end end
    end
    p.OnMousePressed = function(self) self.drag = true self:MouseCapture(true) set(self) end
    p.OnMouseReleased = function(self) self.drag = false self:MouseCapture(false) if o.onChange then o.onChange(o.value, false) end end
    p.Think = function(self) if self.drag then set(self) end end
    return common(p, o)
end

function UI.Legend(parent, o)
    local p = blank(parent)
    p:SetSize(S(220), S(24))
    local font = UI.Font("small")
    p.Paint = function(_, w, h)
        local x = w
        surface.SetFont(font)
        for i = #o.items, 1, -1 do
            local it = o.items[i]
            local tw = surface.GetTextSize(it.name)
            x = x - tw
            draw.SimpleText(it.name, font, x, h / 2, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            x = x - S(21)
            draw.RoundedBox(S(1), x, h / 2 - S(1.5), S(14), S(3), it.color)
            x = x - S(16)
        end
    end
    return common(p, o)
end

---------------------------------------------------------------- Table
-- columns = { { label, field | fn(row) -> string | { text, color/kind, sub, dot }, align = "r", width = design px } }
function UI.Table(parent, o)
    local p = vgui.Create("DPanel", parent)
    local rowH, headH = S(o.rowTall or (o.sub and 46 or 38)), S(34)
    local fb, fs, fh = UI.Font("body"), UI.Font("small"), UI.Font("small", 500)
    local function cell(col, row)
        if isfunction(col[2]) then return col[2](row) end
        return row[col[2]]
    end
    local function layout(w)
        local fixed, flex = 0, 0
        for _, c in ipairs(o.columns) do if c.width then fixed = fixed + S(c.width) else flex = flex + 1 end end
        local x, out = S(16), {}
        local fw = math.max(S(60), (w - S(32) - fixed) / math.max(flex, 1))
        for i, c in ipairs(o.columns) do local cw = c.width and S(c.width) or fw out[i] = { x, cw } x = x + cw end
        return out
    end
    p.PerformLayout = function(self) self:SetTall(headH + #o.rows * rowH) end
    p:SetTall(headH + #o.rows * rowH)
    p.Paint = function(self, w, h)
        local cols = layout(w)
        surface.SetDrawColor(C.divider) surface.DrawRect(0, headH - 1, w, 1)
        for i, c in ipairs(o.columns) do
            local r = c.align == "r"
            draw.SimpleText(c[1], fh, r and cols[i][1] + cols[i][2] - S(12) or cols[i][1], headH / 2, C.textDim, r and TEXT_ALIGN_RIGHT or TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        local hy = self:IsHovered() and select(2, self:CursorPos())
        for ri, row in ipairs(o.rows) do
            local y = headH + (ri - 1) * rowH
            local sel = o.key and o.selectedKey ~= nil and o.key(row) == o.selectedKey
            if sel then surface.SetDrawColor(C.panelHi) surface.DrawRect(0, y, w, rowH)
            elseif o.onSelect and hy and hy >= y and hy < y + rowH then surface.SetDrawColor(C.panelAlt) surface.DrawRect(0, y, w, rowH) end
            if ri < #o.rows then surface.SetDrawColor(C.divider) surface.DrawRect(0, y + rowH - 1, w, 1) end
            for i, c in ipairs(o.columns) do
                local v, x, cw = cell(c, row), cols[i][1], cols[i][2]
                local text, col, sub, dot = v, C.text, nil, nil
                local chip
                if istable(v) then text, sub, dot, chip = v[1] or v.text or "", v.sub, v.dot, v.chip col = IsColor(v[2]) and v[2] or v[2] and UI.KindColor(v[2]) or C.text end
                text = tostring(text or "")
                local r = c.align == "r"
                local tx = r and x + cw - S(12) or x
                if dot then draw.RoundedBox(S(5), tx, y + rowH / 2 - S(4.5), S(9), S(9), dot == "" and C.textMuted or UI.KindColor(dot)) tx = tx + S(17) col = C.text end
                -- port chip: a small tile in the link-speed colour, like the console's port column
                if chip then draw.RoundedBox(S(3), tx, y + rowH / 2 - S(9), S(18), S(18), IsColor(chip) and chip or C.panelHi) tx = tx + S(26) end
                local cy = sub and y + rowH / 2 - S(8) or y + rowH / 2
                -- clip long text so columns never overlap
                surface.SetFont(fb)
                local maxw = cw - S(14) - (dot and S(17) or 0) - (chip and S(26) or 0)
                local bar = istable(v) and v.bar
                if bar then maxw = maxw - math.min(S(90), cw * .45) - S(10) end
                text = NRUI.FitText(text, fb, maxw)
                draw.SimpleText(text, fb, tx, cy, col, r and TEXT_ALIGN_RIGHT or TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                if bar then -- use bar like the console's port table, next to the percentage
                    local bw, tw = math.min(S(90), cw * .45), surface.GetTextSize(text)
                    local bx = r and (tx - tw - S(10) - bw) or (tx + tw + S(10))
                    draw.RoundedBox(S(2), bx, cy - S(2), bw, S(4), C.panelHi)
                    if bar > 0 then draw.RoundedBox(S(2), bx, cy - S(2), math.max(S(4), bw * math.Clamp(bar, 0, 1)), S(4), UI.LevelColor(bar)) end
                end
                if sub then draw.SimpleText(sub, fs, tx, cy + S(17), C.textDim, r and TEXT_ALIGN_RIGHT or TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
            end
        end
    end
    if o.onSelect then
        p:SetCursor("hand")
        p.OnMousePressed = function(self)
            local _, my = self:CursorPos()
            local i = math.floor((my - headH) / rowH) + 1
            if o.rows[i] then o.onSelect(o.rows[i]) end
        end
    end
    p.SetRows = function(_, rows) o.rows = rows p:InvalidateLayout() end
    return common(p, o)
end

---------------------------------------------------------------- LineChart
-- series = { { name, color, data = { numbers } } }, max, fmt(n), limit, limitLabel, span (minutes)
function UI.LineChart(parent, o)
    local p = vgui.Create("DPanel", parent)
    p:SetTall(S(o.tall or 240))
    o.tall = nil
    local ft = UI.Font("tiny")
    local fmt = o.fmt or tostring
    p.Paint = function(self, w, h)
        local n = #(o.series[1] and o.series[1].data or {})
        local fs = math.max(12, S(12))
        local L, R, T, B = fs * 5.2, S(8), fs, fs * 2
        local function X(i) return L + (i - 1) / math.max(n - 1, 1) * (w - L - R) end
        local function Y(v) return T + (1 - math.Clamp(v / o.max, 0, 1)) * (h - T - B) end
        for _, f in ipairs({ 0, .5, 1 }) do
            local y = Y(f * o.max)
            surface.SetDrawColor(C.divider) surface.DrawRect(L, y, w - L - R, 1)
            draw.SimpleText(fmt(f * o.max), ft, L - S(8), y, C.textDim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end
        if o.limit then
            local y = Y(o.limit)
            surface.SetDrawColor(C.error) surface.DrawRect(L, y, w - L - R, S(1.5))
            draw.SimpleText(o.limitLabel or "", ft, L + S(6), y - S(3), C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
        end
        for _, s in ipairs(o.series) do
            surface.SetDrawColor(s.color)
            for i = 2, n do
                local x1, y1, x2, y2 = X(i - 1), Y(s.data[i - 1]), X(i), Y(s.data[i])
                surface.DrawLine(x1, y1, x2, y2) surface.DrawLine(x1, y1 + 1, x2, y2 + 1)
            end
        end
        draw.SimpleText((o.span or 30) .. " min ago", ft, L, h - fs * .7, C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText("Now", ft, w - R, h - fs * .7, C.textDim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        if self:IsHovered() and n > 1 then
            local mx = self:CursorPos()
            local i = math.Clamp(math.Round((mx - L) / (w - L - R) * (n - 1)) + 1, 1, n)
            local x = X(i)
            surface.SetDrawColor(C.textMuted) surface.DrawRect(x, T, 1, h - T - B)
            local ago = math.Round((n - i) / (n - 1) * (o.span or 30))
            local lines = { { ago > 0 and (ago .. " min ago") or "Now", C.textDim } }
            for _, s in ipairs(o.series) do lines[#lines + 1] = { s.name .. "  " .. fmt(s.data[i] or 0), s.color } end
            surface.SetFont(ft)
            local tw = 0 for _, l in ipairs(lines) do tw = math.max(tw, surface.GetTextSize(l[1])) end
            local bw, bh = tw + S(20), #lines * S(18) + S(10)
            local bx = x > w * .6 and x - bw - S(10) or x + S(10)
            draw.RoundedBox(S(4), bx, T, bw, bh, C.panelHi)
            for li, l in ipairs(lines) do draw.SimpleText(l[1], ft, bx + S(10), T + S(5) + (li - 0.5) * S(18), li == 1 and C.textDim or C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
        end
    end
    return common(p, o)
end

---------------------------------------------------------------- Device fronts (rack elevation)
local fronts = {}
-- The front VMTs are VertexLitGeneric (lit in the world); 2D drawing needs an unlit copy of the same texture.
function UI.FrontMaterial(def)
    if not fronts[def] then
        fronts[def] = CreateMaterial("nrui_front_" .. def, "UnlitGeneric", { ["$basetexture"] = "nrack/fronts/" .. def, ["$vertexcolor"] = 1 })
    end
    return fronts[def]
end

local LED = { [0] = Color(74, 79, 87), Color(63, 191, 116), Color(232, 172, 47), Color(240, 96, 92) }
-- Draw a device front at x, y, width w. portLevel(i) -> nil (free) | 0..3. Returns the port boxes in px for hit tests.
function UI.DrawFront(def, nics, x, y, w, portLevel, selPort, powered)
    local d = NRACK.Defs[def]
    local k = w / 19
    local h = d.u * NRACK.U * k
    surface.SetDrawColor(255, 255, 255)
    surface.SetMaterial(UI.FrontMaterial(def))
    surface.DrawTexturedRect(x, y, w, h)
    draw.NoTexture()
    surface.SetDrawColor(powered == false and LED[3] or LED[1])
    surface.DrawRect(x + (.55 - .13) * k, y + h / 2 - .13 * k, .26 * k, .26 * k)
    local boxes = {}
    local builtIn = 0
    for _, pp in ipairs(d.ports or {}) do builtIn = builtIn + pp[3] end
    for _, b in ipairs(NRACK.PortBoxes(def, nics or {})) do
        local bx, by, bw, bh = x + b.x * k, y + b.y * k, b.w * k, b.h * k
        if b.p.i > builtIn then surface.SetDrawColor(11, 13, 16) surface.DrawRect(bx, by, bw, bh) end
        local lv = portLevel and portLevel(b.p.i)
        if lv then surface.SetDrawColor(powered == false and LED[0] or LED[lv] or LED[1]) surface.DrawRect(bx, by + bh + .03 * k, bw, math.max(1, .08 * k)) end
        if selPort == b.p.i then surface.SetDrawColor(C.primaryText) surface.DrawOutlinedRect(bx - 1, by - 1, bw + 2, bh + 2, 2) end
        boxes[#boxes + 1] = { i = b.p.i, x = bx, y = by, w = bw, h = bh, p = b.p }
    end
    return boxes, h
end

---------------------------------------------------------------- Port diagram (the console's port view)
-- Link colours by negotiated speed; "darker" shades mark the in-between speeds.
local SPEEDS = { { 25000, Color(24, 95, 200), "25 GbE" }, { 10000, Color(45, 140, 245), "10 GbE" }, { 2500, Color(36, 140, 58), "2.5 GbE" }, { 1000, Color(57, 181, 74), "GbE" }, { 0, Color(214, 160, 32), "FE" } }
function UI.SpeedInfo(mbps)
    for _, s in ipairs(SPEEDS) do if (mbps or 0) >= s[1] then return s[2], s[3] end end
end

-- "devId:port" of every port that leads towards the gateway (for the gateway itself: its plugged WAN ports).
function UI.Uplinks(S)
    local ext, up, adj, gw = {}, {}, {}, nil
    for _, d in ipairs(S.ext or {}) do ext[d.id] = true end
    for _, d in ipairs(S.devs or {}) do local df = NRACK.Defs[d.def] if df and df.kind == "gateway" then gw = d.id break end end
    if not gw then return up end
    for _, c in ipairs(S.cables or {}) do
        local a, b = c.a[1], c.b[1]
        if ext[a] and b == gw then up[gw .. ":" .. c.b[2]] = true
        elseif ext[b] and a == gw then up[gw .. ":" .. c.a[2]] = true
        elseif not ext[a] and not ext[b] then
            adj[a] = adj[a] or {} adj[a][#adj[a] + 1] = { b, c.b[2] }
            adj[b] = adj[b] or {} adj[b][#adj[b] + 1] = { a, c.a[2] }
        end
    end
    local seen, q = { [gw] = true }, { gw }
    while #q > 0 do
        local x = table.remove(q, 1)
        for _, e in ipairs(adj[x] or {}) do
            if not seen[e[1]] then seen[e[1]] = true up[e[1] .. ":" .. e[2]] = true q[#q + 1] = e[1] end
        end
    end
    return up
end

-- o = { S, R, dev (snapshot dev), selPort, neighbours = bool, legend = bool, maxTile = design px }
-- Layout in px relative to the diagram's top-left: tiles in the device's port order, RJ45 group then SFP group, 2 rows.
function UI.PortLayout(o, maxW)
    local d, St, R = o.dev, o.S or {}, o.R or {} -- St: rack state (S is the scale function)
    local ports = NRACK.Ports(d.def, d.parts and d.parts.nic or {}, d.wans)
    local groups, rj, sf, nWan = {}, {}, {}, 0
    for _, p in ipairs(ports) do
        if p.conn == "sfp" then sf[#sf + 1] = p else rj[#rj + 1] = p end
        if p.kind == "wan" then nWan = nWan + 1 end
    end
    if #rj > 0 then groups[#groups + 1] = rj end
    if #sf > 0 then groups[#groups + 1] = sf end
    local cols = 0
    for _, g in ipairs(groups) do cols = cols + math.ceil(#g / 2) end
    local units = cols * 1.2 - .2 + .6 * math.max(0, #groups - 1)
    local t = math.max(12, math.floor(math.min(S(o.maxTile or 34), math.max(maxW, S(100)) / math.max(units, 1))))
    local g = math.max(2, math.Round(t * .2))
    local labH = o.neighbours and math.Round(t * .55 + S(18)) or 0
    local L = { t = t, g = g, labH = labH, tiles = {}, legend = {} }
    local x = 0
    for _, grp in ipairs(groups) do
        for k, p in ipairs(grp) do
            L.tiles[#L.tiles + 1] = { p = p, x = x + math.floor((k - 1) / 2) * (t + g), y = labH + ((k - 1) % 2) * (t + g), row = (k - 1) % 2,
                label = NRACK.PortLabel(d.def, ports, p) }
        end
        x = x + math.ceil(#grp / 2) * (t + g) - g + math.Round(t * .6)
    end
    L.w = math.max(0, x - math.Round(t * .6))
    L.legendY = labH * 2 + t * 2 + g + (o.legend and S(10) or 0)
    L.h = L.legendY + (o.legend and S(18) or 0)

    -- what is plugged into each port
    local byId, up, seen, free, anyUp, anyFull = {}, UI.Uplinks(St), {}, false, false, false
    for _, x2 in ipairs(St.devs or {}) do byId[x2.id] = x2 end
    for _, x2 in ipairs(St.ext or {}) do byId[x2.id] = x2 end
    for _, tl in ipairs(L.tiles) do
        local i, c = tl.p.i, nil
        for _, x2 in ipairs(St.cables or {}) do
            if (x2.a[1] == d.id and x2.a[2] == i) or (x2.b[1] == d.id and x2.b[2] == i) then c = x2 break end
        end
        if c then
            local other = (c.a[1] == d.id and c.a[2] == i) and c.b or c.a
            local od = byId[other[1]]
            local op = od and NRACK.Ports(od.def, od.parts and od.parts.nic or {}, od.wans)[other[2]]
            local cab = NRACK.Cables[c.type]
            tl.speed = c.cap or math.min(tl.p.speed, op and op.speed or tl.p.speed, cab and cab.max or tl.p.speed)
            tl.color, tl.speedName = UI.SpeedInfo(tl.speed)
            local a, b = c.a[1], c.b[1]
            local link = R.links and (R.links[c.k or ""] or R.links[a < b and (a .. "|" .. b) or (b .. "|" .. a)])
            tl.f = link and (link.cap or 0) > 0 and (link.used or 0) / link.cap or 0
            tl.full = tl.f >= .98
            tl.up = up[d.id .. ":" .. i] or false
            tl.other = od
            tl.otherName = od and (od.name or (NRACK.Defs[od.def] and NRACK.Defs[od.def].name)) or "?"
            seen[tl.speedName] = tl.color
            anyUp, anyFull = anyUp or tl.up, anyFull or tl.full
        else
            free = true
        end
    end
    for _, s in ipairs(SPEEDS) do if seen[s[3]] then L.legend[#L.legend + 1] = { s[3], s[2] } end end
    if free then L.legend[#L.legend + 1] = { "Disconnected", C.panelHi } end
    if anyUp then L.legend[#L.legend + 1] = { "Uplink", nil, "uplink" } end
    if anyFull then L.legend[#L.legend + 1] = { "Full link", C.error, "warning" } end
    -- legend items wrap onto more lines when the panel is narrow
    if o.legend and #L.legend > 0 then
        surface.SetFont(UI.Font("small"))
        local lx, line, lineH = 0, 0, S(20)
        for _, it in ipairs(L.legend) do
            local iw = (it[3] and S(12) or S(10)) + S(6) + surface.GetTextSize(it[1])
            if lx > 0 and lx + iw > maxW then lx, line = 0, line + 1 end
            it.x, it.y = lx, line * lineH
            lx = lx + iw + S(16)
        end
        L.h = L.legendY + (line + 1) * lineH
    end
    return L
end

function UI.PortAt(L, x, y)
    for _, tl in ipairs(L.tiles) do
        if x >= tl.x and x <= tl.x + L.t and y >= tl.y and y <= tl.y + L.t then return tl end
    end
end

local function fitText(text, font, w) return NRUI.FitText(text, font, w) end

-- Draw a laid-out diagram at x, y. hoverI = port index under the cursor.
function UI.DrawPorts(o, L, x, y, hoverI)
    local t, g = L.t, L.g
    local r = math.max(2, math.Round(t * .14))
    local fNum, fTag, fName = UI.F(t * .34 / scale, 700), UI.F(t * .26 / scale, 700), UI.F(11)
    local ic = math.Round(t * .55)
    local tic = math.Round(t * .42) -- in-tile icon: top half, clear of the port number in the bottom-left corner
    for _, tl in ipairs(L.tiles) do
        local X, Y = x + tl.x, y + tl.y
        local on = tl.color ~= nil
        if tl.full then
            draw.RoundedBox(r, X, Y, t, t, C.error)
            draw.RoundedBox(math.max(1, r - 1), X + 2, Y + 2, t - 4, t - 4, C.panelAlt)
            UI.DrawIcon("warning", X + (t - tic) / 2, Y + t * .1, tic, C.error)
        else
            draw.RoundedBox(r, X, Y, t, t, on and tl.color or C.panelHi)
            if tl.up then UI.DrawIcon("uplink", X + (t - tic) / 2, Y + t * .1, tic, color_white)
            elseif tl.p.conn == "sfp" then
                -- SFP cage: the word on big tiles, a bar along the top on small ones (the word ran into the port number)
                local fg = on and color_white or C.textDim
                if t >= 34 then draw.SimpleText("SFP", fTag, X + t / 2, Y + t * .26, fg, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
                else surface.SetDrawColor(fg.r, fg.g, fg.b, 150) surface.DrawRect(X + math.Round(t * .2), Y + math.Round(t * .14), t - math.Round(t * .4), math.max(2, math.Round(t * .1))) end
            end
        end
        draw.SimpleText(tl.label, fNum, X + math.max(2, t * .1), Y + t - math.max(1, t * .06), tl.full and C.error or on and color_white or C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
        if o.selPort == tl.p.i then
            surface.SetDrawColor(C.primaryText) surface.DrawOutlinedRect(X - 3, Y - 3, t + 6, t + 6, 2)
        elseif hoverI == tl.p.i then
            surface.SetDrawColor(C.textDim) surface.DrawOutlinedRect(X - 2, Y - 2, t + 4, t + 4, 1)
        end
        -- what is on the other end: icon next to the tile, name beyond it
        if L.labH > 0 and tl.other then
            local cx = X + t / 2
            local name = fitText(tl.otherName, fName, (t + g) * 1.7) -- may spill over half a column each side; full names read better
            local icCol = C.textDim
            if tl.row == 0 then
                UI.DrawIcon(UI.KindIcon[(NRACK.Defs[tl.other.def] or {}).kind] or "server", cx - ic / 2, Y - g - ic, ic, icCol)
                draw.SimpleText(name, fName, cx, Y - g - ic - S(2), C.textDim, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
            else
                UI.DrawIcon(UI.KindIcon[(NRACK.Defs[tl.other.def] or {}).kind] or "server", cx - ic / 2, Y + t + g, ic, icCol)
                draw.SimpleText(name, fName, cx, Y + t + g + ic + S(2), C.textDim, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
            end
        end
    end
    if o.legend and #L.legend > 0 then
        local font = UI.Font("small")
        surface.SetFont(font)
        for _, it in ipairs(L.legend) do
            local lx, ly = x + (L.legendX or 0) + (it.x or 0), y + L.legendY + (it.y or 0)
            local sz = S(10)
            if it[3] then UI.DrawIcon(it[3], lx - S(2), ly + S(9) - S(7), S(14), it[2] or C.textDim) sz = S(12)
            else draw.RoundedBox(S(2), lx, ly + S(9) - sz / 2, sz, sz, it[2]) end
            draw.SimpleText(it[1], font, lx + sz + S(6), ly + S(9), C.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end
end

-- Panel wrapper: o = { S, R, dev, selPort, onPort(i), neighbours, legend, maxTile, align = "left" | "center" }
function UI.PortDiagram(parent, o)
    local p = vgui.Create("DPanel", parent)
    local L, lw
    local function lay(w) if not L or lw ~= w then L, lw = UI.PortLayout(o, w), w end return L end
    p:SetTall(S(120))
    p.PerformLayout = function(self, w) local l = lay(w) if self:GetTall() ~= l.h then self:SetTall(l.h) end end
    p.Paint = function(self, w)
        local l = lay(w)
        self.ox = o.align == "left" and 0 or math.floor((w - l.w) / 2)
        l.legendX = -self.ox -- the legend wraps to the panel's width, so it starts at the panel's left edge, not the centred tiles
        local hov
        if self:IsHovered() then local mx, my = self:CursorPos() hov = UI.PortAt(l, mx - self.ox, my) end
        UI.DrawPorts(o, l, self.ox, 0, hov and hov.p.i)
    end
    if o.onPort then
        p:SetCursor("hand")
        p.OnMousePressed = function(self, mc)
            if mc ~= MOUSE_LEFT then return end
            local mx, my = self:CursorPos()
            local tl = UI.PortAt(lay(self:GetWide()), mx - (self.ox or 0), my)
            if tl then o.selPort = tl.p.i o.onPort(tl.p.i) end
        end
    end
    return common(p, o)
end

---------------------------------------------------------------- Scroll (scaled, themed)
function UI.Scroll2(parent, o)
    local s = vgui.Create("DScrollPanel", parent)
    local bar = s:GetVBar()
    bar:SetWide(S(6))
    bar.Paint = nil
    bar.btnUp.Paint, bar.btnDown.Paint = nil, nil
    bar.btnGrip.Paint = function(_, w, h) draw.RoundedBox(w / 2, 0, 0, w, h, C.panelHi) end
    s:GetCanvas():DockPadding(0, 0, S(12), 0) -- gutter between content and the scrollbar
    return common(s, o or {})
end

---------------------------------------------------------------- confirm dialog (replaces the kit's fixed-size one)
-- opts = { title, message, confirmText, cancelText, danger = true for destructive actions, onConfirm, onCancel }
-- A centred card over a dimmed screen. Esc or a click outside cancels, Enter confirms.
function UI.Confirm(opts)
    opts = opts or {}
    local bg = vgui.Create("DPanel")
    bg:SetSize(ScrW(), ScrH())
    bg:MakePopup()
    bg:SetKeyboardInputEnabled(true)
    bg.born = SysTime()
    local function close(ok)
        if not IsValid(bg) then return end
        bg:Remove()
        if ok then if opts.onConfirm then opts.onConfirm() end
        elseif opts.onCancel then opts.onCancel() end
    end
    bg.Paint = function(self, w, h)
        surface.SetDrawColor(0, 0, 0, 150 * math.Clamp((SysTime() - self.born) / .12, 0, 1))
        surface.DrawRect(0, 0, w, h)
    end
    bg.OnMousePressed = function() close(false) end
    bg.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then close(false) elseif key == KEY_ENTER or key == KEY_PAD_ENTER then close(true) end
    end

    local pad = S(22)
    local card = vgui.Create("DPanel", bg)
    card:SetWide(math.min(S(460), ScrW() - S(40)))
    card.Paint = function(_, w, h)
        draw.RoundedBox(S(10), 0, 0, w, h, C.border)
        draw.RoundedBox(S(10), 1, 1, w - 2, h - 2, C.panel)
    end
    card.OnMousePressed = function() end -- clicks on the card do not reach the backdrop

    local title = UI.Text(card, { text = opts.title or "Are you sure?", font = UI.F(18, 600), wrap = true })
    local msg = opts.message and opts.message ~= "" and UI.Text(card, { text = opts.message, color = "textDim", wrap = true })
    local ok = UI.Btn(card, { text = opts.confirmText or "Confirm", kind = opts.danger and "danger" or "primary", onClick = function() close(true) end })
    local cancel = UI.Btn(card, { text = opts.cancelText or "Cancel", onClick = function() close(false) end })

    card.PerformLayout = function(self, w)
        local inner = w - pad * 2
        title:SetPos(pad, pad) title:SetWide(inner) title:SizeToContentsY()
        local y = pad + title:GetTall()
        if msg then msg:SetPos(pad, y + S(8)) msg:SetWide(inner) msg:SizeToContentsY() y = y + S(8) + msg:GetTall() end
        y = y + S(22)
        ok:SetPos(w - pad - ok:GetWide(), y)
        cancel:SetPos(ok:GetX() - S(8) - cancel:GetWide(), y)
        local h = y + ok:GetTall() + pad
        if self:GetTall() ~= h then self:SetTall(h) end
        self:SetPos((ScrW() - w) / 2, (ScrH() - h) / 2)
    end
    card:InvalidateLayout(true)
    bg:RequestFocus()
    return bg
end
