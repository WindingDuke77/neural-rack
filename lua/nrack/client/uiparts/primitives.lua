-- Private copy of the Neural UI Kit for Neural Rack (global NRUI), so the addon runs on servers without aaaa_neural-ui-kit.
-- NRUI primitive factories. Thin themed wrappers around vgui.

NRUI = NRUI or {}

local UI    = NRUI
local Theme = UI.Theme

local DOCK_MAP = { top = TOP, bottom = BOTTOM, left = LEFT, right = RIGHT, fill = FILL }

local function applyCommon(p, o)
    o = o or {}
    if o.dock then
        local d = type(o.dock) == "string" and DOCK_MAP[o.dock] or o.dock
        p:Dock(d)
    end
    if o.margin then
        local m = o.margin
        if type(m) == "number" then p:DockMargin(m, m, m, m)
        else p:DockMargin(m[1] or 0, m[2] or 0, m[3] or 0, m[4] or 0) end
    end
    if o.pad then
        local pd = o.pad
        if type(pd) == "number" then p:DockPadding(pd, pd, pd, pd)
        else p:DockPadding(pd[1] or 0, pd[2] or 0, pd[3] or 0, pd[4] or 0) end
    end
    if o.tall then p:SetTall(o.tall) end
    if o.wide then p:SetWide(o.wide) end
    if o.size then p:SetSize(o.size[1], o.size[2]) end
    if o.tooltip then p:SetTooltip(o.tooltip) end
    return p
end

function UI.Panel(parent, opts)
    opts = opts or {}
    local p = vgui.Create("DPanel", parent)
    applyCommon(p, opts)
    if opts.bg then
        p.Paint = Theme.Paint.fill(opts.bg, opts.radius or "none")
    else
        p.Paint = function() end
    end
    return p
end

-- Card with hairline border. opts: { dock, margin, tall, wide, pad }
function UI.Card(parent, opts)
    opts = opts or {}
    local p = vgui.Create("DPanel", parent)
    applyCommon(p, opts)
    p.Paint = Theme.Paint.card
    return p
end

function UI.Label(parent, opts)
    opts = opts or {}
    local l = vgui.Create("DLabel", parent)
    l:SetText(opts.text or "")
    l:SetTextColor(Theme.Color[opts.color or "text"])
    l:SetFont(opts.font or Theme.Font.body)
    if opts.wrap then
        l:SetWrap(true) l:SetAutoStretchVertical(true)
        -- Wrapped text reads top-down; keep it pinned to the top-left.
        l:SetContentAlignment(opts.align or 7)
    else
        -- Single-line labels sit in fixed-height rows next to vertically
        -- centred buttons/entries — centre them so headers line up.
        l:SetContentAlignment(opts.align or 4)
    end
    applyCommon(l, opts)
    return l
end

function UI.Title(parent, text, opts) opts = opts or {}; opts.text = text; opts.font = Theme.Font.title;  return UI.Label(parent, opts) end
function UI.H1(parent, text, opts)    opts = opts or {}; opts.text = text; opts.font = Theme.Font.header; return UI.Label(parent, opts) end
function UI.H2(parent, text, opts)    opts = opts or {}; opts.text = text; opts.font = Theme.Font.sub;    return UI.Label(parent, opts) end

function UI.Button(parent, opts)
    opts = opts or {}
    local b = vgui.Create("DButton", parent)
    b:SetText(opts.text or "")
    b:SetFont(opts.font or Theme.Font.btn)
    if opts.bgToken == "primary" or opts.bgToken == "error" then
        b:SetTextColor(color_white)
    else
        b:SetTextColor(Theme.Color[opts.color or "text"])
    end
    b:SetTall(opts.tall or Theme.Tall.btn)
    b.bgToken = opts.bgToken
    b.Paint = Theme.Paint.button
    if opts.onClick      then b.DoClick      = function() opts.onClick(b)      end end
    if opts.onRightClick then b.DoRightClick = function() opts.onRightClick(b) end end
    applyCommon(b, opts)
    return b
end

function UI.Primary(parent, opts) opts = opts or {}; opts.bgToken = "primary"; return UI.Button(parent, opts) end
function UI.Danger(parent, opts)  opts = opts or {}; opts.bgToken = "error";   return UI.Button(parent, opts) end

function UI.Entry(parent, opts)
    opts = opts or {}
    local wrap = vgui.Create("DPanel", parent)
    wrap:SetTall(opts.tall or (opts.multiline and 96 or 40))
    applyCommon(wrap, opts)
    wrap:DockPadding(12, opts.multiline and 8 or 2, 12, opts.multiline and 8 or 2)

    local e = vgui.Create("DTextEntry", wrap)
    e:Dock(FILL)
    e:SetFont(opts.font or Theme.Font.body)
    if opts.multiline then e:SetMultiline(true) end
    if opts.numeric   then e:SetNumeric(true)  end
    e:SetValue(tostring(opts.value or ""))
    if opts.placeholder then e:SetPlaceholderText(opts.placeholder) end
    if e.SetPlaceholderColor then e:SetPlaceholderColor(Theme.Color.textMuted) end
    e:SetTextColor(Theme.Color.text)
    e:SetCursorColor(Theme.Color.primary)
    e:SetHighlightColor(Theme.Color.primary)
    e.Paint = function(self, w, h)
        self:DrawTextEntryText(Theme.Color.text, Theme.Color.primary, Theme.Color.text)
    end

    wrap.Paint = function(_, w, h)
        -- Rounded border: paint a larger rounded box in the border colour, then
        -- a slightly smaller rounded fill on top. surface.DrawOutlinedRect would
        -- leave square corners against the rounded fill.
        local focused = IsValid(e) and e:HasFocus()
        local borderCol = focused and Theme.Color.primary or Theme.Color.border
        local inset = focused and 2 or 1
        draw.RoundedBox(Theme.Radius.md, 0, 0, w, h, borderCol)
        draw.RoundedBox(Theme.Radius.md - 1, inset, inset, w - inset * 2, h - inset * 2,
            Theme.Color.field or Theme.Color.panel)
    end
    e.wrapper = wrap

    if opts.onChange then e.OnChange = function(self) opts.onChange(self:GetValue()) end end
    if opts.onEnter  then e.OnEnter  = function(self) opts.onEnter(self:GetValue())  end end
    return e
end

function UI.Scroll(parent, opts)
    local s = vgui.Create("DScrollPanel", parent)
    applyCommon(s, opts)
    local bar = s:GetVBar()
    if bar then
        bar:SetWide(6)
        bar.Paint = function(_, w, h)
            surface.SetDrawColor(Theme.Color.divider) surface.DrawRect(0, 0, w, h)
        end
        if IsValid(bar.btnGrip) then
            bar.btnGrip.Paint = function(_, w, h) draw.RoundedBox(3, 0, 0, w, h, Theme.Color.panelHi) end
        end
        if IsValid(bar.btnUp)   then bar.btnUp.Paint   = function() end end
        if IsValid(bar.btnDown) then bar.btnDown.Paint = function() end end
    end
    return s
end

function UI.Frame(opts)
    opts = opts or {}
    local f = vgui.Create("DFrame")
    f:SetTitle("")
    f:SetSize(opts.w or 600, opts.h or 400)
    f:Center()
    if opts.sizable then f:SetSizable(true) end
    f:MakePopup()
    f:ShowCloseButton(false)

    local TITLE_H = 56
    f.Paint = function(_, w, h)
        draw.RoundedBox(Theme.Radius.lg, 0, 0, w, h, Theme.Color.bg)
        draw.RoundedBoxEx(Theme.Radius.lg, 0, 0, w, TITLE_H, Theme.Color.header, true, true, false, false)
        draw.SimpleText(opts.title or "", Theme.Font.header, 20, TITLE_H / 2, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local close = vgui.Create("DButton", f)
    close:SetText("")
    close:SetSize(36, 36)
    close.Paint = function(self, w, h)
        local hovered = self:IsHovered()
        if hovered then
            draw.RoundedBox(6, 0, 0, w, h, Theme.Color.panelHi or Color(46, 48, 53))
        end
        local c = hovered and color_white or Color(255, 255, 255, 180)
        -- the same close icon as the rack app; a plain X when the icon set has not loaded
        if UI.DrawIcon then UI.DrawIcon("close", (w - 18) / 2, (h - 18) / 2, 18, c)
        else draw.SimpleText("X", Theme.Font.sub, w / 2, h / 2, c, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
    end
    close.DoClick = function() f:Close() end
    local function repositionClose()
        if IsValid(close) and IsValid(f) then close:SetPos(f:GetWide() - 36 - 10, 10) end
    end
    repositionClose()
    f.OnSizeChanged = function() repositionClose() end

    if opts.onClose then
        local orig = f.OnClose
        f.OnClose = function(self) if orig then orig(self) end opts.onClose(self) end
    end
    return f
end

function UI.Combo(parent, opts)
    opts = opts or {}
    local c = vgui.Create("DComboBox", parent)
    c:SetTall(opts.tall or Theme.Tall.row + 4)
    c:SetFont(opts.font or Theme.Font.body)
    c:SetTextColor(Theme.Color.text)
    c.Paint = function(_, w, h)
        draw.RoundedBox(Theme.Radius.md, 0, 0, w, h, Theme.Color.border)
        draw.RoundedBox(Theme.Radius.md - 1, 1, 1, w - 2, h - 2,
            Theme.Color.field or Theme.Color.panel)
    end
    local list = opts.options
    if type(list) == "function" then list = list() end
    for _, o in ipairs(list or {}) do
        if type(o) == "table" then c:AddChoice(o.label, o.value)
        else c:AddChoice(tostring(o), o) end
    end
    if opts.value ~= nil then c:SetValue(tostring(opts.value)) end
    if opts.onSelect then c.OnSelect = function(_, _, _, data) opts.onSelect(data) end end
    applyCommon(c, opts)
    return c
end

function UI.Check(parent, opts)
    opts = opts or {}
    local c = vgui.Create("DCheckBoxLabel", parent)
    c:SetText(opts.text or "")
    c:SetTextColor(Theme.Color.text)
    c:SetFont(Theme.Font.body)
    c:SetValue(opts.value == true)
    if opts.onChange then c.OnChange = function(_, v) opts.onChange(v) end end
    applyCommon(c, opts)
    return c
end

function UI.ColorPicker(parent, opts)
    opts = opts or {}
    local m = vgui.Create("DColorMixer", parent)
    m:SetTall(opts.tall or 140)
    m:SetPalette(false); m:SetAlphaBar(false)
    local v = opts.value or { r = 59, g = 130, b = 246 }
    m:SetColor(Color(v.r or 59, v.g or 130, v.b or 246))
    if opts.onChange then m.ValueChanged = function(_, col) opts.onChange({ r = col.r, g = col.g, b = col.b }) end end
    applyCommon(m, opts)
    return m
end

function UI.Badge(parent, opts)
    opts = opts or {}
    local p = vgui.Create("DPanel", parent)
    p:SetTall(opts.tall or 22)
    surface.SetFont(Theme.Font.small)
    local tw = surface.GetTextSize(opts.text or "")
    p:SetWide(tw + 18)
    local col = Theme.Color[opts.color or "panelHi"]
    p.Paint = function(_, w, h)
        draw.RoundedBox(Theme.Radius.md, 0, 0, w, h, col)
        draw.SimpleText(opts.text or "", Theme.Font.small, w / 2, h / 2, Theme.Color.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    applyCommon(p, opts)
    return p
end

function UI.Prompt(opts)
    opts = opts or {}
    local f = UI.Frame({ title = opts.title or "Input", w = 480, h = 230 })
    local body = UI.Panel(f, { dock = FILL, margin = { 20, 68, 20, 16 } })

    local bar = UI.Panel(body, { dock = BOTTOM, tall = 38 })
    UI.Button(bar, { text = "Cancel", dock = RIGHT, wide = 100, margin = { 10, 0, 0, 0 },
        onClick = function() if opts.onCancel then opts.onCancel() end f:Close() end,
    })
    UI.Primary(bar, { text = opts.confirmText or "Confirm", dock = RIGHT, wide = 120,
        onClick = function()
            local v = f._promptEntry and f._promptEntry:GetValue() or ""
            if opts.onConfirm then opts.onConfirm(v) end
            f:Close()
        end,
    })

    UI.Label(body, { text = opts.label or "", color = "textDim", dock = TOP, margin = { 0, 0, 0, 8 } })
    local entry = UI.Entry(body, {
        dock = TOP, value = opts.default or "", placeholder = opts.placeholder,
        tall = 40,
    })
    f._promptEntry = entry
    timer.Simple(0, function() if IsValid(entry) then entry:RequestFocus() end end)

    entry.OnEnter = function(self)
        if opts.onConfirm then opts.onConfirm(self:GetValue() or "") end
        f:Close()
    end
    return f
end

function UI.Confirm(opts)
    opts = opts or {}
    local f = UI.Frame({ title = opts.title or "Confirm", w = 460, h = 200 })
    local body = UI.Panel(f, { dock = FILL, margin = { 16, 64, 16, 16 } })

    UI.Label(body, { text = opts.message or "", dock = TOP, wrap = true, color = "text" })
    UI.Spacer(body, 16)

    local bar = UI.Panel(body, { dock = BOTTOM, tall = 36 })
    UI.Button(bar, { text = "Cancel", dock = RIGHT, wide = 100, margin = { 8, 0, 0, 0 },
        onClick = function() if opts.onCancel then opts.onCancel() end f:Close() end,
    })
    UI.Danger(bar, { text = opts.confirmText or "Confirm", dock = RIGHT, wide = 120,
        onClick = function() if opts.onConfirm then opts.onConfirm() end f:Close() end,
    })
    return f
end

function UI.MultiSelectGrouped(parent, opts)
    opts = opts or {}
    local container = UI.Panel(parent, { dock = opts.dock or TOP, bg = "panelAlt", pad = 6 })
    if opts.tall then container:SetTall(opts.tall) end
    local scroll = UI.Scroll(container, { dock = FILL })

    local sel = {}
    for _, v in ipairs(opts.value or {}) do sel[v] = true end

    local function emit()
        local out = {}
        for k, on in pairs(sel) do if on then out[#out + 1] = k end end
        table.sort(out)
        opts.onChange(out)
    end

    local collapsed = {}
    local function render()
        scroll:Clear()
        for _, grp in ipairs(opts.groups or {}) do
            local hdr = vgui.Create("DButton", scroll)
            hdr:Dock(TOP); hdr:SetTall(24); hdr:DockMargin(0, 6, 0, 4); hdr:SetText("")
            local key = grp.title
            hdr.Paint = function(_, w, h)
                local arrow = collapsed[key] and "+ " or "- "
                draw.SimpleText(arrow .. string.upper(grp.title or ""), Theme.Font.small, 0, h / 2,
                    Theme.Color.textDim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                surface.SetFont(Theme.Font.small)
                local tw = surface.GetTextSize(arrow .. string.upper(grp.title or ""))
                surface.SetDrawColor(Theme.Color.divider)
                surface.DrawRect(tw + 8, h / 2, w - tw - 8, 1)
            end
            hdr.DoClick = function() collapsed[key] = not collapsed[key]; render() end

            if not collapsed[key] then
                for _, o in ipairs(grp.options or {}) do
                    local label = type(o) == "table" and o.label or tostring(o)
                    local value = type(o) == "table" and o.value or o
                    UI.Check(scroll, {
                        text = label, value = sel[value] == true, dock = TOP, margin = { 8, 2, 4, 2 },
                        onChange = function(on) sel[value] = on or nil; emit() end,
                    })
                end
            end
        end
    end
    render()
    return container
end

function UI.MultiSelect(parent, opts)
    opts = opts or {}
    local container = UI.Panel(parent, { dock = opts.dock or TOP, bg = "panelAlt", pad = 6 })
    if opts.tall then container:SetTall(opts.tall) end
    local scroll = UI.Scroll(container, { dock = FILL })

    local sel = {}
    for _, v in ipairs(opts.value or {}) do sel[v] = true end

    local list = opts.options or {}
    if type(list) == "function" then list = list() end

    local function emit()
        local out = {}
        for k, on in pairs(sel) do if on then out[#out + 1] = k end end
        table.sort(out)
        opts.onChange(out)
    end

    for _, o in ipairs(list) do
        local label = type(o) == "table" and o.label or tostring(o)
        local value = type(o) == "table" and o.value or o
        UI.Check(scroll, {
            text = label, value = sel[value] == true, dock = TOP, margin = { 4, 2, 4, 2 },
            onChange = function(on) sel[value] = on or nil; emit() end,
        })
    end
    return container
end
