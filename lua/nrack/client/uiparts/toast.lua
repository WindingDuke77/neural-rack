-- Private copy of the Neural UI Kit for Neural Rack (global NRUI), so the addon runs on servers without aaaa_neural-ui-kit.
-- NRUI toast renderer.

NRUI = NRUI or {}
local UI    = NRUI
local Theme = UI.Theme

local stack = {}
local layer, drawToasts -- defined below; UI.Toast creates the layer on first use

local KINDS = {
    info    = { color = "primary", title = "Info",    icon = "info"    },
    success = { color = "success", title = "Success", icon = "check"   },
    warn    = { color = "warn",    title = "Warning", icon = "warning" },
    error   = { color = "error",   title = "Error",   icon = "close"   },
}

-- Word-wraps text to lines no wider than w px in font.
local function wrap(text, font, w)
    surface.SetFont(font)
    local lines, cur = {}, ""
    for word in string.gmatch(text, "%S+") do
        local try = cur == "" and word or (cur .. " " .. word)
        if cur ~= "" and surface.GetTextSize(try) > w then lines[#lines + 1] = cur cur = word else cur = try end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    return lines
end

-- title: optional header (default: the kind's word, e.g. "Success"); the message wraps onto as many lines as it needs.
function UI.Toast(message, kind, duration, title)
    kind = KINDS[kind] and kind or "info"
    duration = duration or 4
    table.insert(stack, 1, {
        text = tostring(message or ""),
        title = title,
        kind = kind,
        bornAt = SysTime(),
        expiresAt = SysTime() + duration,
    })
    for i = #stack, 7, -1 do table.remove(stack, i) end
    if not IsValid(layer) then
        layer = vgui.Create("DPanel")
        layer:SetMouseInputEnabled(false)
        layer:SetKeyboardInputEnabled(false)
        layer:SetDrawOnTop(true)
        layer.Paint = function(self) self:SetSize(ScrW(), ScrH()) drawToasts() end
    end
    layer:SetPos(0, 0)
    layer:SetSize(ScrW(), ScrH())
end

local CARD_H, MARGIN, GAP, ICON_SQ = 58, 24, 10, 34

-- Toasts draw on a click-through panel that stays on top, so they show over the rack app and other menus
-- (a HUD paint hook is always drawn underneath VGUI).
drawToasts = function()
    if #stack == 0 then return end
    local now = SysTime()
    for i = #stack, 1, -1 do
        if stack[i].expiresAt < now then table.remove(stack, i) end
    end
    if #stack == 0 then return end

    local sw = ScrW()
    local y = MARGIN
    for i, t in ipairs(stack) do
        local spec   = KINDS[t.kind]
        local accent = Theme.Color[spec.color]
        local lifeIn  = math.Clamp((now - t.bornAt) / 0.15, 0, 1)
        local lifeOut = math.Clamp((t.expiresAt - now) / 0.5, 0, 1)
        local a = math.min(lifeIn, lifeOut)
        local alpha = a * 255

        -- wrapped once, at most a third of the screen wide, so long messages never run off the edge
        if not t.lines or t.sw ~= sw then
            local maxText = math.floor(sw * 0.3)
            t.lines, t.sw = wrap(t.text, Theme.Font.body, maxText), sw
            surface.SetFont(Theme.Font.body)
            local tw = 0
            for _, l in ipairs(t.lines) do tw = math.max(tw, surface.GetTextSize(l)) end
            t.w = math.max(280, tw + ICON_SQ + 46)
            t.h = math.max(CARD_H, 36 + #t.lines * 19)
        end
        local w, CARD_H = t.w, t.h
        local x  = sw - (w + MARGIN) * lifeIn

        -- Drop shadow only; no square outline (was clipping against the rounded fill).
        draw.RoundedBox(Theme.Radius.md, x + 2, y + 3, w, CARD_H, Color(0, 0, 0, 40 * a))
        draw.RoundedBox(Theme.Radius.md, x, y, w, CARD_H,
            Color(Theme.Color.panel.r, Theme.Color.panel.g, Theme.Color.panel.b, alpha))

        local sqX, sqY = x + 12, y + (CARD_H - ICON_SQ) / 2
        draw.RoundedBox(8, sqX, sqY, ICON_SQ, ICON_SQ, Color(accent.r, accent.g, accent.b, 32 * a))
        if Theme.HasFA() then
            draw.SimpleText(Theme.Icon[spec.icon] or "", Theme.Font.icon,
                sqX + ICON_SQ / 2, sqY + ICON_SQ / 2,
                Color(accent.r, accent.g, accent.b, alpha),
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        else
            draw.RoundedBox(3, sqX + ICON_SQ / 2 - 5, sqY + ICON_SQ / 2 - 5, 10, 10,
                Color(accent.r, accent.g, accent.b, alpha))
        end

        local textX = sqX + ICON_SQ + 12
        draw.SimpleText(t.title or spec.title, Theme.Font.small, textX, y + 14,
            Color(accent.r, accent.g, accent.b, alpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        local tc = Color(Theme.Color.text.r, Theme.Color.text.g, Theme.Color.text.b, alpha)
        for li, l in ipairs(t.lines) do
            draw.SimpleText(l, Theme.Font.body, textX, y + 24 + (li - 0.5) * 19, tc, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        y = y + CARD_H + GAP
    end
end
