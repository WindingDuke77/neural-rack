include("shared.lua")

-- Live lights and small screens over the baked front texture (layout matches design/app.js face()).
local W = NRACK.World
local SCALE = W.SCALE
local C = W.C
local glow = Material("sprites/light_glow02_add")
-- one socket each, same look as the baked ports (tools/build_models.py draw_rj45 / draw_sfp)
local SOCK = { rj45 = Material("nrack/port_rj45"), sfp = Material("nrack/port_sfp") }

-- 3D2D frame on the front face: x right, y down, in 1/SCALE inch.
function ENT:FaceFrame()
    return self:LocalToWorld(Vector(0.04, -9.5, self:DefT().u * NRACK.U)), self:LocalToWorldAngles(Angle(0, 90, 90))
end

local function rect(x, y, w, h, col)
    surface.SetDrawColor(col)
    surface.DrawRect(x * SCALE, y * SCALE, w * SCALE, h * SCALE)
end

local function text(s, fnt, x, y, col)
    draw.SimpleText(s, fnt, x * SCALE, y * SCALE, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end

function ENT:DrawPorts(on, load)
    local boxes, builtIn = W.Boxes(self)
    for k = 1, #boxes do
        local b = boxes[k]
        local i = b.p.i
        if i > builtIn then -- network card ports are not in the texture
            surface.SetMaterial(SOCK[b.p.conn] or SOCK.rj45)
            surface.SetDrawColor(255, 255, 255)
            local bottom = b.y > self:DefT().u * NRACK.U / 2 - .1
            if b.p.conn == "rj45" and bottom then -- latch faces down on the bottom row
                surface.DrawTexturedRectUV(b.x * SCALE, b.y * SCALE, b.w * SCALE, b.h * SCALE, 0, 1, 1, 0)
            else
                surface.DrawTexturedRect(b.x * SCALE, b.y * SCALE, b.w * SCALE, b.h * SCALE)
            end
            draw.NoTexture()
        end
        -- lights the light window baked under each port (tools/build_models.py), blinking with traffic
        local lv = W.PortLevel(self, i)
        if lv ~= nil and (lv ~= 1 or not on or W.Blink(i, load)) then
            rect(b.x + b.w * .2, b.y + b.h + .03, b.w * .6, .08, W.LevelColor(lv, on))
        end
    end
end

-- Same bay grid as the drive cage in front_tex() in tools/build_models.py (cage 10.12-17.95 in, caddies from 10.2).
function ENT:DrawDisks(d, h, on, load, disks)
    local n = d.slots.disk
    local cols = n > 8 and 6 or 4
    local rows = math.ceil(n / cols)
    local bw, bh = (17.95 - 10.12 - 0.16) / cols, math.min(.9, (h - .4) / rows)
    local by = (h - rows * bh) / 2
    for i = 0, math.min(disks, n) - 1 do
        local x, y = 10.2 + (i % cols) * bw, by + math.floor(i / cols) * bh
        rect(x + .2, y + bh / 2 - .04, .2, .08, (on and W.Blink(i + 3, load)) and C.ok or C.dim)
    end
end

function ENT:DrawScreens(d, h, on, info)
    if d.kind == "ups" then
        rect(2, h / 2 - .55, 3.4, 1.1, C.lcd)
        if on and info then
            text(info.upsLine1, "NRACK.W22", 2.2, h / 2 - .25, C.lcdText)
            text(info.upsLine2, "NRACK.W18", 2.2, h / 2 + .28, C.lcdText)
        end
    elseif d.kind == "display" then
        self:DrawDashboard(on, info)
    elseif d.kind == "gateway" then
        -- right end of the front (ports start at the left); same window as GATEWAY_SCREEN in tools/build_models.py
        rect(15.55, .3, 2.9, 1.15, C.screen)
        if on and info and #info.wans > 0 then
            for k = 1, math.min(2, #info.wans) do
                local w = info.wans[k]
                text(w.text, "NRACK.W14", 15.65, .3 + k * .38 - .05, w.color)
            end
        elseif on then
            text("WAN ...", "NRACK.W14", 15.65, .875, C.scrDim)
        end
    end
end

-- 6U status display: the screen fills fx 0.8..18.2, fy 0.6..9.9 of the front. Every string comes prebuilt from W.Info.
local SX, SY, SW, SH = 1.3, 0.45, 16.4, 9.5 -- glass area of dev_6u (DISPLAY_SCREEN in tools/build_models.py)
local function bar(y, frac)
    rect(1.3, y, 16.4, .4, C.track)
    if frac > 0 then rect(1.3, y, 16.4 * frac, .4, frac >= .98 and C.full or frac >= .8 and C.warn or C.ok) end
end
local function textR(s, fnt, x, y, col)
    draw.SimpleText(s, fnt, x * SCALE, y * SCALE, col, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
end

function ENT:DrawDashboard(on, info)
    rect(SX, SY, SW, SH, C.screen)
    if not on then return text("No power", "NRACK.W48", 1.3, 5.25, C.scrDim) end
    local rack = self:GetRack()
    text(IsValid(rack) and rack:GetRackName() or "Not in a rack", "NRACK.W48", 1.3, 1.45, C.white)
    if not info then return text("Waiting for data", "NRACK.W32", 1.3, 3.2, C.scrDim) end
    textR(info.status, "NRACK.W32", 17.7, 1.45, info.statusColor)
    text(info.incomeText, "NRACK.W64", 1.3, 3.05, C.scrText)
    text("income", "NRACK.W26", 1.3, 4.0, C.scrDim)
    text(info.paidText, "NRACK.W64", 10.2, 3.05, info.paying < info.contracts and C.warn or C.scrText)
    text("contracts paying", "NRACK.W26", 10.2, 4.0, C.scrDim)
    text("Upload", "NRACK.W26", 1.3, 4.95, C.scrDim) textR(info.upValue, "NRACK.W26", 17.7, 4.95, C.white)
    bar(5.35, info.upFrac)
    text("Power", "NRACK.W26", 1.3, 6.25, C.scrDim) textR(info.pwValue, "NRACK.W26", 17.7, 6.25, C.white)
    bar(6.65, info.pwFrac)
    local h = info.hist
    if h and #h > 1 then
        -- last 30 minutes of upload, scaled to the busiest point
        local x0, y0, w, ht, n = 1.3 * SCALE, 8.75 * SCALE, 16.4 * SCALE, 1.3 * SCALE, #h
        surface.SetDrawColor(C.spark)
        for k = 2, n do
            surface.DrawLine(x0 + (k - 2) / (n - 1) * w, y0 - (h[k - 1] or 0) / info.histMax * ht, x0 + (k - 1) / (n - 1) * w, y0 - (h[k] or 0) / info.histMax * ht)
        end
    end
    if info.warn then text(info.warn, "NRACK.W32", 1.3, 9.4, info.breaker and C.full or C.warn) end
end

function ENT:Draw(flags)
    self:DrawModel(flags)
    local d = self:DefT()
    if not d or EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    local h = d.u * NRACK.U
    local on = self:GetPowered()
    local load = W.DevLoad(self)
    local info = self:IsMounted() and W.Info(self:GetRack()) or nil
    local pos, ang = self:FaceFrame()
    cam.Start3D2D(pos, ang, 1 / SCALE)
        draw.NoTexture()
        -- status light strip: white running, red mounted without power, dark when loose
        rect(.48, h / 2 - math.min(.3, h * .2), .12, math.min(.6, h * .4), on and C.ledWhite or (self:IsMounted() and C.full or C.off))
        self:DrawPorts(on, load)
        if d.slots and d.slots.disk then
            local disks = info and info.disks[tostring(self:EntIndex())] or 0
            if disks > 0 then self:DrawDisks(d, h, on, load, disks) end
        end
        self:DrawScreens(d, h, on, info)
    cam.End3D2D()
end

function ENT:DrawTranslucent()
    local d = self:DefT()
    if not d or not self:GetPowered() or EyePos():DistToSqr(self:GetPos()) > W.LightDistSqr() then return end
    render.SetMaterial(glow)
    render.DrawSprite(self:LocalToWorld(NRACK.FaceLocal(self:GetDef(), .54, d.u * NRACK.U / 2) + Vector(.1, 0, 0)), 1.4, 1.4, C.ledWhite)
end
