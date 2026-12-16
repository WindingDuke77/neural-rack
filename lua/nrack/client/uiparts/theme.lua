-- Private copy of the Neural UI Kit for Neural Rack (global NRUI), so the addon runs on servers without aaaa_neural-ui-kit.
-- NRUI Theme. "Admin dashboard" card style in two switchable palettes.
-- NRUI.Theme.SetPalette("light" | "dark") flips every token in place, so
-- paint functions that read NRUI.Theme.Color.* at draw time restyle live.

NRUI = NRUI or {}

local Theme = {}
NRUI.Theme = Theme

Theme.Palettes = {
    dark = {
        bg        = Color( 15,  17,  21),
        panel     = Color( 26,  29,  36),
        panelAlt  = Color( 35,  39,  50),
        panelHi   = Color( 46,  51,  64),
        field     = Color( 13,  15,  19),
        border    = Color( 53,  59,  74),
        divider   = Color( 42,  47,  58),
        header    = Color( 22,  26,  34),

        text      = Color(241, 242, 246),
        textDim   = Color(154, 161, 178),
        textMuted = Color(107, 114, 128),

        primary       = Color( 99, 102, 241),
        primaryHover  = Color(129, 140, 248),
        primaryDown   = Color( 79,  70, 229),

        accent  = Color(192, 132, 252),
        success = Color( 34, 197,  94),
        warn    = Color(234, 179,   8),
        error   = Color(239,  68,  68),
    },
    light = {
        bg        = Color(241, 243, 246),
        panel     = Color(255, 255, 255),
        panelAlt  = Color(243, 244, 246),
        panelHi   = Color(229, 231, 235),
        field     = Color(255, 255, 255),
        border    = Color(209, 213, 219),
        divider   = Color(226, 232, 240),
        header    = Color( 30,  41,  59),

        text      = Color( 31,  41,  55),
        textDim   = Color(107, 114, 128),
        textMuted = Color(156, 163, 175),

        primary       = Color( 79,  70, 229),
        primaryHover  = Color( 67,  56, 202),
        primaryDown   = Color( 55,  48, 163),

        accent  = Color(147,  51, 234),
        success = Color( 22, 163,  74),
        warn    = Color(217, 119,   6),
        error   = Color(220,  38,  38),
    },
}

Theme.Color = {}
Theme.PaletteName = "dark"

function Theme.SetPalette(name)
    local pal = Theme.Palettes[name]
    if not pal then return end
    Theme.PaletteName = name
    for k, v in pairs(pal) do Theme.Color[k] = v end
    cookie.Set("nrui_theme", name)
    hook.Run("NRUI.ThemeChanged", name)
end

Theme.SetPalette(cookie.GetString("nrui_theme", "dark"))

Theme.Radius = { none = 0, sm = 4, md = 10, lg = 14, xl = 18 }
Theme.Pad    = { xs = 4, sm = 8, md = 12, lg = 16, xl = 24 }
Theme.Tall   = { row = 30, btn = 38, header = 52, headerLg = 68 }

local function reg(name, size, weight)
    surface.CreateFont(name, {
        font = "Roboto", size = size, weight = weight or 500, antialias = true, extended = true,
    })
end
reg("NRUI.Title",  30, 800)
reg("NRUI.Header", 22, 700)
reg("NRUI.Sub",    17, 700)
reg("NRUI.Body",   15, 500)
reg("NRUI.Small",  13, 500)
reg("NRUI.Tiny",   11, 500)
reg("NRUI.Btn",    15, 700)

surface.CreateFont("NRUI.FA.18", {
    font = "Font Awesome 6 Free Solid", size = 18, weight = 500, antialias = true, extended = true,
})
surface.CreateFont("NRUI.FA.16", {
    font = "Font Awesome 6 Free Solid", size = 16, weight = 500, antialias = true, extended = true,
})

Theme.Font = {
    title = "NRUI.Title", header = "NRUI.Header", sub = "NRUI.Sub",
    body  = "NRUI.Body",  small  = "NRUI.Small",  tiny = "NRUI.Tiny",
    btn   = "NRUI.Btn",
    icon  = "NRUI.FA.18", iconSmall = "NRUI.FA.16",
}

surface.CreateFont("NRUI.FAProbe", {
    font = "NRUI Definitely Missing Font", size = 18, weight = 500, extended = true,
})
local faAvailable
function Theme.HasFA()
    if faAvailable == nil then
        surface.SetFont("NRUI.FA.18")
        local wFA = surface.GetTextSize("\xEF\x80\x93")
        surface.SetFont("NRUI.FAProbe")
        local wMissing = surface.GetTextSize("\xEF\x80\x93")
        faAvailable = wFA ~= wMissing
    end
    return faAvailable
end

Theme.Icon = {
    dashboard   = "\xEF\x82\x80",
    commands    = "\xEF\x83\xA7",
    permissions = "\xEF\x83\x80",
    wrench      = "\xEF\x82\xAD",
    cog         = "\xEF\x80\x93",
    search      = "\xEF\x80\x82",
    plus        = "\xEF\x81\xA7",
    trash       = "\xEF\x87\xB8",
    close       = "\xEF\x80\x8D",
    play        = "\xEF\x81\x8B",
    save        = "\xEF\x83\x87",
    info        = "\xEF\x83\xA9",
    warning     = "\xEF\x81\xB1",
    check       = "\xEF\x80\x8C",
}

function Theme.Tint(token, alpha)
    local c = Theme.Color[token] or Theme.Color.primary
    return Color(c.r, c.g, c.b, alpha or 28)
end

Theme.Paint = {}

function Theme.Paint.fill(token, radiusKey)
    radiusKey = radiusKey or "md"
    return function(_, w, h)
        draw.RoundedBox(Theme.Radius[radiusKey] or 0, 0, 0, w, h, Theme.Color[token] or color_black)
    end
end

-- Solid rounded card, no border. (Borders + rounded corners using
-- surface.DrawOutlinedRect leave square corners against rounded fills, which
-- looks broken — opt out of the border entirely.)
function Theme.Paint.card(_, w, h)
    draw.RoundedBox(Theme.Radius.md, 0, 0, w, h, Theme.Color.panel)
end

function Theme.Paint.button(self, w, h)
    local base = self.bgToken and Theme.Color[self.bgToken] or Theme.Color.panelAlt
    local hover, down = Theme.Color.panelHi, Theme.Color.panelAlt
    if self.bgToken == "primary" then hover, down = Theme.Color.primaryHover, Theme.Color.primaryDown end
    if self.bgToken == "error"   then hover, down = Theme.Color.error,        Theme.Color.error end
    local c = base
    if self:IsDown() then c = down
    elseif self:IsHovered() then c = hover end
    draw.RoundedBox(Theme.Radius.md, 0, 0, w, h, c)
    if not self.bgToken then
        surface.SetDrawColor(Theme.Color.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
end

function Theme.Paint.frame(_, w, h)
    draw.RoundedBox(Theme.Radius.xl, 0, 0, w, h, Theme.Color.bg)
    draw.RoundedBoxEx(Theme.Radius.xl, 0, 0, w, 52, Theme.Color.header, true, true, false, false)
end

function Theme.Paint.stripe(token)
    return function(_, _, h)
        surface.SetDrawColor(Theme.Color[token] or Theme.Color.primary)
        surface.DrawRect(0, 0, 3, h)
    end
end
