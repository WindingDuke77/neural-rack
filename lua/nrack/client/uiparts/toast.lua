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

-- Sizes are design px at 1080p; NRUI.S (components.lua) scales them once it has loaded.
local function S(px) return UI.S and UI.S(px) or px end
local function fade(c, a) return Color(c.r, c.g, c.b, (c.a or 255) * a) end

-- Toasts draw on a click-through panel that stays on top, so they show over the rack app and other menus
-- (a HUD paint hook is always drawn underneath VGUI).
drawToasts = function()
    if #stack == 0 then return end
    local now = SysTime()
    for i = #stack, 1, -1 do
        if stack[i].expiresAt < now then table.remove(stack, i) end
    end
    if #stack == 0 then return end

    local C = Theme.Color
    local fTitle = UI.F and UI.F(14, 600) or Theme.Font.small
    local fBody  = UI.F and UI.F(14) or Theme.Font.body
    local pad, icon, gap = S(14), S(32), S(12)
    local sw = ScrW()
    local y = S(24)
    for _, t in ipairs(stack) do
        local spec   = KINDS[t.kind]
        local accent = C[spec.color] or C.primary
        local lifeIn  = math.Clamp((now - t.bornAt) / 0.2, 0, 1)
        local lifeOut = math.Clamp((t.expiresAt - now) / 0.4, 0, 1)
        local a = math.min(lifeIn, lifeOut)

        -- laid out once per screen size; text wraps at a third of the screen so it never runs off the edge
        if not t.lines or t.sw ~= sw or t.font ~= fBody then
            t.lines, t.sw, t.font = wrap(t.text, fBody, math.floor(sw * 0.3)), sw, fBody
            surface.SetFont(fTitle)
            local tw = surface.GetTextSize(t.title or spec.title)
            surface.SetFont(fBody)
            local _, lh = surface.GetTextSize("Ag")
            for _, l in ipairs(t.lines) do tw = math.max(tw, surface.GetTextSize(l)) end
            t.lh = lh
            t.w = math.max(S(300), pad + icon + gap + tw + pad)
            t.h = math.max(icon, lh * (1 + #t.lines) + S(2)) + pad * 2
        end
        local w, h = t.w, t.h
        local ease = 1 - (1 - lifeIn) ^ 3
        local x = sw - (w + S(24)) * ease
        local r = S(10)

        draw.RoundedBox(r, x, y + S(4), w, h, Color(0, 0, 0, 70 * a))           -- soft shadow
        draw.RoundedBox(r, x, y, w, h, fade(C.border, a))                         -- 1 px border ...
        draw.RoundedBox(r, x + 1, y + 1, w - 2, h - 2, fade(C.panel, a))          -- ... around the card

        -- round badge in the kind's colour with a white glyph
        local ix, iy = x + pad, y + (h - icon) / 2
        draw.RoundedBox(icon / 2, ix, iy, icon, icon, fade(accent, a))
        local isz = S(18)
        if UI.DrawIcon then
            UI.DrawIcon(spec.icon, ix + (icon - isz) / 2, iy + (icon - isz) / 2, isz, Color(255, 255, 255, 255 * a))
        end

        -- title over the wrapped message, centred as a block next to the badge
        local tx = ix + icon + gap
        local ty = y + (h - t.lh * (1 + #t.lines) - S(2)) / 2
        draw.SimpleText(t.title or spec.title, fTitle, tx, ty, fade(C.text, a))
        local body = fade(C.textDim or C.textMuted, a)
        for li, l in ipairs(t.lines) do
            draw.SimpleText(l, fBody, tx, ty + S(2) + t.lh * li, body)
        end

        -- time left, as a thin accent line along the bottom edge
        local left = math.Clamp((t.expiresAt - now) / (t.expiresAt - t.bornAt), 0, 1)
        local bw = (w - r * 2) * left
        if bw > 1 then
            surface.SetDrawColor(fade(accent, 0.8 * a))
            surface.DrawRect(x + r, y + h - S(3), bw, S(2))
        end
        y = y + h + S(10)
    end
end
