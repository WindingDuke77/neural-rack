-- Key prompts under the crosshair, and the held pull-out key for mounted devices.
local C_BG, C_KEY, C_KEYTXT, C_TXT, C_RING, C_DIM = Color(13, 15, 19, 225), Color(236, 239, 244), Color(20, 22, 26), Color(232, 236, 242), Color(0, 111, 255), Color(255, 255, 255, 40)

local prompts, n = { {}, {}, {} }, 0
local pull = { dev = nil, start = 0, fired = false }

local function keyName()
    return string.upper(tostring(NRACK.GetConfig and NRACK.GetConfig("PullKey") or "G"))
end
local function keyCode()
    return input.GetKeyCode(string.lower(keyName())) or KEY_G
end

local function add(key, text, hold)
    n = n + 1
    local p = prompts[n] or {}
    prompts[n] = p
    p.key, p.hold = key, hold
    p.label = hold and ("Hold: " .. text) or text
end

-- What the player is looking at: (mounted device, its rack), (nil, rack) for an empty space, or a loose device.
local function target(ply)
    local tr = ply:GetEyeTrace()
    local e = tr.Entity
    if not IsValid(e) or tr.HitPos:DistToSqr(ply:GetShootPos()) > 150 * 150 then return end
    if not (e.IsMounted or e.DeviceAimedAt) then return end -- just spawned: script table not attached yet
    if e:GetClass() == "nrack_device" then
        if e:IsMounted() then return e, e:GetRack() end
        return nil, nil, e
    end
    if e:GetClass() == "nrack_rack" then return e:DeviceAimedAt(ply), e end
end

hook.Add("Think", "NRACK.Interact", function()
    n = 0
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or vgui.CursorVisible() or ply:IsTyping() then pull.dev = nil return end
    -- carrying a device that would snap into a rack: say where it lands
    local snaps = NRACK.World and NRACK.World.snapping or {}
    for k = 1, #snaps do
        local s = snaps[k]
        if IsValid(s) and IsValid(s:GetSnapRack()) and s:GetSnapU() > 0 and s:GetPos():DistToSqr(ply:GetPos()) < 250 * 250 then
            local u, h = s:GetSnapU(), s:DefT().u
            add("Release", "Fit " .. s:DisplayName() .. " at U" .. u .. (h > 1 and ("-" .. (u + h - 1)) or ""))
            break
        end
    end
    local dev, rack, loose = target(ply)
    if n > 0 then
        -- carrying: the prompts below belong to the item in hand, not the rack behind it
    elseif loose then
        add("E", "Pick up")
    elseif IsValid(rack) and NRACK.CanTouch(ply, rack) then
        add("E", "Open " .. rack:GetRackName())
        if IsValid(dev) then add(keyName(), "Pull out " .. dev:DisplayName(), true) end
    end
    -- held pull key: must keep looking at the same device for the whole hold
    if IsValid(dev) and IsValid(rack) and input.IsKeyDown(keyCode()) then
        if pull.dev ~= dev then pull.dev, pull.start, pull.fired = dev, CurTime(), false end
        if not pull.fired and CurTime() - pull.start >= (NRACK.GetConfig and NRACK.GetConfig("PullHoldTime") or 0.35) then
            pull.fired = true
            net.Start("nrack_pull") net.WriteEntity(dev) net.SendToServer()
        end
    elseif not input.IsKeyDown(keyCode()) then
        pull.dev = nil
    end
end)

surface.CreateFont("NRACK.Prompt", { font = "Roboto", size = 18, weight = 500, extended = true })
surface.CreateFont("NRACK.PromptKey", { font = "Roboto", size = 16, weight = 700, extended = true })

hook.Add("HUDPaint", "NRACK.Interact", function()
    if n == 0 then return end
    local hold = NRACK.GetConfig and NRACK.GetConfig("PullHoldTime") or 0.35
    -- below the hover card; higher up while the cable tool's own panel occupies the lower middle
    local wep = LocalPlayer():GetActiveWeapon()
    local tool = IsValid(wep) and wep:GetClass() == "nrack_cabletool"
    local cx, y, gap = ScrW() / 2, math.floor(ScrH() * (tool and 0.6 or 0.74)), 18
    -- measure the whole row so it stays centred under the crosshair
    surface.SetFont("NRACK.Prompt")
    local total = 0
    for i = 1, n do
        local tw = surface.GetTextSize(prompts[i].label)
        surface.SetFont("NRACK.PromptKey")
        local kw = math.max(26, surface.GetTextSize(prompts[i].key) + 14)
        surface.SetFont("NRACK.Prompt")
        prompts[i].kw, prompts[i].tw = kw, tw
        total = total + kw + 8 + tw + (i < n and gap or 0)
    end
    local x = cx - total / 2
    draw.RoundedBox(8, x - 12, y - 8, total + 24, 42, C_BG)
    for i = 1, n do
        local p = prompts[i]
        draw.RoundedBox(5, x, y, p.kw, 26, C_KEY)
        draw.SimpleText(p.key, "NRACK.PromptKey", x + p.kw / 2, y + 13, C_KEYTXT, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        if p.hold then
            -- progress bar under the key cap while it is held
            surface.SetDrawColor(C_DIM)
            surface.DrawRect(x, y + 28, p.kw, 3)
            if pull.dev and not pull.fired then
                surface.SetDrawColor(C_RING)
                surface.DrawRect(x, y + 28, p.kw * math.Clamp((CurTime() - pull.start) / math.max(hold, 0.01), 0, 1), 3)
            end
        end
        draw.SimpleText(p.label, "NRACK.Prompt", x + p.kw + 8, y + 13, C_TXT, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        x = x + p.kw + 8 + p.tw + gap
    end
end)
