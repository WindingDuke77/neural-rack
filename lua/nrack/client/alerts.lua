-- The attack alert a rack owner sees anywhere on the map (block with F6 or !nrack block),
-- and the cache of hacking/security data the Security and Pentest pages read (net "nrack_trouble").
NRACK = NRACK or {}
NRACK.Trouble = NRACK.Trouble or {}

local alert -- { rack, phase, attacker, ends, steal, hideAt }

net.Receive("nrack_alert", function()
    alert = { rack = net.ReadEntity(), phase = net.ReadString(), attacker = net.ReadString(), ends = net.ReadFloat(), steal = net.ReadUInt(32) }
    if alert.phase == "run" then surface.PlaySound("buttons/blip1.wav") else alert.hideAt = CurTime() + 6 end
end)

local function block()
    if not alert or alert.phase ~= "run" or not IsValid(alert.rack) then return end
    net.Start("nrack_block") net.WriteEntity(alert.rack) net.SendToServer()
end
concommand.Add("nrack_block", block)
hook.Add("PlayerButtonDown", "nrack_alert", function(ply, btn)
    if btn == KEY_F6 and ply == LocalPlayer() and IsFirstTimePredicted() then block() end
end)

local function fonts()
    local s = math.Clamp(math.min(ScrW() / 1920, ScrH() / 1080), 0.8, 3)
    surface.CreateFont("NRACK.Alert", { font = "Roboto", size = math.Round(22 * s), weight = 700, extended = true })
    surface.CreateFont("NRACK.AlertBody", { font = "Roboto", size = math.Round(17 * s), weight = 500, extended = true })
    return s
end
local s = fonts()
hook.Add("OnScreenSizeChanged", "nrack_alert", function() s = fonts() end)

local BG, RED, GREEN, DIM, KEY = Color(13, 15, 19, 235), Color(240, 96, 92), Color(63, 191, 116), Color(196, 203, 214), Color(46, 51, 60)
local TEXT = {
    run = function(a) return a.rack:GetRackName() .. " is under attack", a.attacker .. " can steal up to " .. NRACK.Fmt.money(a.steal) .. ", knock it offline or install a miner." end,
    blocked = function(a) return "Attack blocked", a.attacker .. " cannot attack " .. a.rack:GetRackName() .. " again for a while." end,
    won = function(a) return "Attack succeeded", a.attacker .. " got into " .. a.rack:GetRackName() .. ". Run a security scan on the Security page." end,
    stopped = function(a) return "Attack stopped", "The attack on " .. a.rack:GetRackName() .. " ended before it finished." end,
}

hook.Add("HUDPaint", "nrack_alert", function()
    if not alert or not IsValid(alert.rack) then return end
    if alert.hideAt and CurTime() > alert.hideAt then alert = nil return end
    local title, body = TEXT[alert.phase](alert)
    local left = math.max(0, alert.ends - CurTime())
    local timeText = alert.phase == "run" and string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)) or ""
    surface.SetFont("NRACK.AlertBody")
    local bw = surface.GetTextSize(body)
    surface.SetFont("NRACK.Alert")
    local tw = surface.GetTextSize(title .. "    " .. timeText)
    local pad = 16 * s
    local w = math.max(bw, tw) + pad * 2
    local h = (alert.phase == "run" and 98 or 66) * s
    local x, y = ScrW() / 2 - w / 2, 24 * s
    local col = alert.phase == "blocked" and GREEN or RED
    draw.RoundedBox(8 * s, x, y, w, h, BG)
    draw.RoundedBoxEx(8 * s, x, y, 5 * s, h, col, true, false, true, false)
    draw.SimpleText(title, "NRACK.Alert", x + pad, y + 12 * s, color_white)
    if timeText ~= "" then draw.SimpleText(timeText, "NRACK.Alert", x + w - pad, y + 12 * s, col, TEXT_ALIGN_RIGHT) end
    draw.SimpleText(body, "NRACK.AlertBody", x + pad, y + 42 * s, DIM)
    if alert.phase == "run" then
        surface.SetFont("NRACK.AlertBody")
        local kw = surface.GetTextSize("F6") + 14 * s
        draw.RoundedBox(4 * s, x + pad, y + 68 * s, kw, 22 * s, KEY)
        draw.SimpleText("F6", "NRACK.AlertBody", x + pad + kw / 2, y + 79 * s, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText("Block the attack   (or type !nrack block)", "NRACK.AlertBody", x + pad + kw + 10 * s, y + 79 * s, DIM, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
end)

---------------------------------------------------------------- Security / Pentest page data
local shown = {} -- [rack index] = { panel, ctx } of the last page built from this data

net.Receive("nrack_trouble", function()
    local rack, len = net.ReadEntity(), net.ReadUInt(32)
    local json = util.Decompress(net.ReadData(len)) or ""
    if not IsValid(rack) then return end
    local i, old = rack:EntIndex(), NRACK.Trouble[rack:EntIndex()]
    NRACK.Trouble[i] = util.JSONToTable(json) or {}
    NRACK.Trouble[i].at, NRACK.Trouble[i].raw = CurTime(), json
    -- rebuild only when the data changed and the page that showed it is still on screen
    local sh = shown[i]
    if (not old or old.raw ~= json) and sh and IsValid(sh.panel) and sh.ctx.refresh then sh.ctx.refresh() end
end)

-- Latest data for this page, asking the server again when it is more than 4 s old.
function NRACK.TroubleFor(ctx, panel)
    if not IsValid(ctx.rack) then return end
    local i = ctx.rack:EntIndex()
    local t = NRACK.Trouble[i]
    if not t or CurTime() - t.at > 4 then net.Start("nrack_trouble_get") net.WriteEntity(ctx.rack) net.SendToServer() end
    shown[i] = { panel = panel, ctx = ctx }
    return t
end

function NRACK.Clock(secs)
    secs = math.max(0, math.floor(secs or 0))
    return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end
