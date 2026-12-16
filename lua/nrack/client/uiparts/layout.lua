-- Private copy of the Neural UI Kit for Neural Rack (global NRUI), so the addon runs on servers without aaaa_neural-ui-kit.
-- NRUI layout helpers built on primitives.

NRUI = NRUI or {}
local UI    = NRUI
local Theme = UI.Theme

function UI.Row(parent, opts)
    opts = opts or {}
    opts.dock = opts.dock or TOP
    opts.tall = opts.tall or Theme.Tall.row
    return UI.Panel(parent, opts)
end

function UI.Section(parent, opts)
    opts = opts or {}
    UI.Label(parent, { text = opts.title or "", color = opts.color, dock = TOP, margin = { 0, opts.titleTop or 4, 0, 2 } })
    local body = UI.Panel(parent, { dock = TOP, bg = opts.bg, pad = opts.pad or 4, margin = { 0, 0, 0, opts.bottom or 6 } })
    if opts.tall then body:SetTall(opts.tall) end
    return body
end

function UI.FormRow(parent, opts)
    opts = opts or {}
    local row = UI.Row(parent, { tall = opts.tall or Theme.Tall.row, margin = opts.margin or { 0, 0, 0, 4 } })
    UI.Label(row, { text = opts.label or "", dock = LEFT, wide = opts.labelWide or 110 })
    local content = UI.Panel(row, { dock = FILL })
    return row, content
end

function UI.Spacer(parent, h)
    local s = vgui.Create("DPanel", parent)
    s:Dock(TOP)
    s:SetTall(h or 6)
    s.Paint = function() end
    return s
end
