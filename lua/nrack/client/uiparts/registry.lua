-- Private copy of the Neural UI Kit for Neural Rack (global NRUI), so the addon runs on servers without aaaa_neural-ui-kit.
-- NRUI registries — generic extension points: panels-by-region, modals,
-- pages, toolbar items, field types. Apps using NRUI plug their own
-- contributions through these and consume them via UI.ListPages etc.

NRUI = NRUI or {}
local UI = NRUI

UI.Panels   = UI.Panels   or {} -- region -> array of defs
UI.Modals   = UI.Modals   or {} -- id -> def
UI.Toolbar  = UI.Toolbar  or {} -- region -> array of defs
UI.Fields   = UI.Fields   or {}
UI.Pages    = UI.Pages    or {} -- id -> def

local function sortByOrder(a, b) return (a.order or 100) < (b.order or 100) end

function UI.RegisterEditorPanel(def)
    assert(def and def.id and def.region and def.Build, "panel needs id, region, Build")
    UI.Panels[def.region] = UI.Panels[def.region] or {}
    local list = UI.Panels[def.region]
    for i = #list, 1, -1 do
        if list[i].id == def.id then table.remove(list, i) end
    end
    table.insert(list, def)
    table.sort(list, sortByOrder)
end

function UI.GetEditorPanels(region) return UI.Panels[region] or {} end

function UI.RegisterModal(def)
    assert(def and def.id and def.Build, "modal needs id and Build")
    UI.Modals[def.id] = def
end

function UI.OpenModal(id, ctx)
    local m = UI.Modals[id]
    if not m then return end
    return m.Build(ctx)
end

function UI.RegisterToolbarItem(def)
    assert(def and def.id and def.label and def.onClick, "toolbar item needs id, label, onClick")
    local region = def.region or "left"
    UI.Toolbar[region] = UI.Toolbar[region] or {}
    local list = UI.Toolbar[region]
    for i = #list, 1, -1 do
        if list[i].id == def.id then table.remove(list, i) end
    end
    table.insert(list, def)
    table.sort(list, sortByOrder)
end

function UI.GetToolbarItems(region) return UI.Toolbar[region] or {} end

function UI.RegisterFieldType(typeId, fn)
    assert(typeId and fn, "field type needs id and renderer")
    UI.Fields[typeId] = fn
end

function UI.RenderField(parent, field, value, onChange)
    local r = UI.Fields[field.type]
    if not r then
        UI.Label(parent, { text = (field.label or "?") .. " (unsupported: " .. tostring(field.type) .. ")", color = "warn", dock = TOP })
        return
    end
    return r(parent, field, value, onChange)
end

function UI.RegisterPage(def)
    assert(def and def.id and def.label and def.Build, "page needs id, label, Build")
    def.order    = def.order or 100
    def.position = def.position or "top"
    UI.Pages[def.id] = def
end

function UI.ListPages(position)
    local out = {}
    for _, p in pairs(UI.Pages) do
        if (not position or p.position == position) and not p.hidden then
            out[#out + 1] = p
        end
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

function UI.GetPage(id) return UI.Pages[id] end
