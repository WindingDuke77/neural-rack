--[[ Chat and console commands

Chat:    !nrack <command> [args]      (also !rackconfig for the config editor)
Console: nrack <command> [args]

Admin commands need the nrack_admin privilege (SAM, ULX or CAMI) or a group in AdminGroups; config needs nrack_config.
]]
NRACK.Commands = {}
local ORDER = {}

local function reply(ply, msg)
    if IsValid(ply) then ply:ChatPrint("[Neural Rack] " .. msg) else print("[Neural Rack] " .. msg) end
end

local function add(name, admin, args, help, run)
    NRACK.Commands[name] = { admin = admin, args = args, help = help, run = run }
    ORDER[#ORDER + 1] = name
end

local function isAdmin(ply) return NRACK.IsAdmin(ply) end

local function owns(ply, e)
    local o = e.CPPIGetOwner and e:CPPIGetOwner()
    return o == ply or (e.Getowning_ent and e:Getowning_ent() == ply)
end

local CLASSES = { nrack_rack = true, nrack_device = true, nrack_wallport = true, nrack_antenna = true, nrack_fiberpoint = true }

local function aimed(ply)
    local tr = ply:GetEyeTrace()
    local e = tr.Entity
    if IsValid(e) and CLASSES[e:GetClass()] and tr.HitPos:Distance(ply:GetShootPos()) < 200 then return e end
end

local function setOwner(e, ply)
    if e.CPPISetOwner then e:CPPISetOwner(ply) end
    if e.Setowning_ent then e:Setowning_ent(ply) end
    e:SetCreator(ply)
end

-- Item keys accepted by give: rack12/24/42, wall, ant, cabletool and every rack device key.
local function makeItem(ply, key, pos, ang)
    local size = tonumber(key:match("^rack(%d+)$"))
    local e
    if size and NRACK.RackSizes[size] then
        e = ents.Create("nrack_rack") e:SetSize(size)
    elseif key == "wall" then e = ents.Create("nrack_wallport")
    elseif key == "ant" then e = ents.Create("nrack_antenna")
    elseif NRACK.Defs[key] and NRACK.Defs[key].u and not NRACK.Defs[key].ext then
        e = ents.Create("nrack_device") e:SetDef(key)
    else
        return nil
    end
    e:SetPos(pos) e:SetAngles(ang)
    e:Spawn()
    setOwner(e, ply)
    return e
end

local function frontOf(ply, dist)
    local fwd = ply:GetForward() fwd.z = 0 fwd:Normalize()
    local tr = util.TraceLine({ start = ply:GetPos() + Vector(0, 0, 40) + fwd * dist, endpos = ply:GetPos() + fwd * dist - Vector(0, 0, 200), filter = ply })
    return tr.HitPos, Angle(0, ply:EyeAngles().y + 180, 0), fwd
end

local function fill(dev, parts, mode)
    dev.parts = parts
    dev.psuMode = mode or "combined"
    dev:PartsChanged()
end

add("help", false, "", "List the commands you can use", function(ply)
    for _, n in ipairs(ORDER) do
        local c = NRACK.Commands[n]
        if not c.admin or isAdmin(ply) then reply(ply, "!nrack " .. n .. (c.args ~= "" and (" " .. c.args) or "") .. "  -  " .. c.help .. (c.admin and " (admin)" or "")) end
    end
end)

add("config", "config", "", "Open the server config editor", function(ply)
    if not IsValid(ply) then return reply(ply, "Edit lua/nrack/nrack_config.lua, or open the editor in game.") end
    net.Start("nrack_config") net.WriteString("open") net.Send(ply)
end)

add("info", false, "", "Show what the rack or device you look at is doing", function(ply)
    local e = IsValid(ply) and aimed(ply)
    if not e then return reply(ply, "Look at a rack or a device first.") end
    if e:GetClass() == "nrack_rack" then
        local n, used = 0, 0
        for _, d in pairs(e:Devices()) do n = n + 1 used = used + d:DefT().u end
        reply(ply, string.format("%s: %dU rack, %d devices, %d of %d U used.", e:GetRackName(), e:GetSize(), n, used, e:GetSize()))
        if not e.nrState then return end
        local i, F = NRACK.RackInfo(e), NRACK.Fmt
        local wans = {}
        for _, w in ipairs(i.wans) do wans[#wans + 1] = w.label .. " " .. w.state end
        reply(ply, string.format("%d of %d contracts paying, %s/min, %s uncollected. Upload %s of %s. Power %s of %s.",
            i.paying, i.contracts, F.money(i.income), F.money(math.floor(e.nr.uncollected or 0)), F.mbps(i.upUsed), F.mbps(i.upCap), F.w(i.total), F.w(i.feedW or 0)))
        local problem = i.breaker and "Breaker tripped: no power." or i.storm and "Broadcast storm: a cable loop took the network down." or nil
        return reply(ply, (#wans > 0 and ("Internet: " .. table.concat(wans, ", ") .. ". ") or "No internet line. ") .. (problem or "No problems."))
    end
    if e:GetClass() ~= "nrack_device" then return reply(ply, e.PrintName .. ": plug it into a gateway WAN port with the cable tool.") end
    local d, plugged, ports = e:DefT(), 0, NRACK.EntPorts(e)
    for i in ipairs(ports) do if NRACK.CableAt(e, i) then plugged = plugged + 1 end end
    reply(ply, string.format("%s (%s, %dU): %s, %s, %d of %d ports plugged.", e:DisplayName(), d.name, d.u,
        e:IsMounted() and ("in " .. e:GetRack():GetRackName() .. " at U" .. e:GetU()) or "not in a rack",
        e:GetPowered() and "powered" or "no power", plugged, #ports))
end)

add("name", false, "<new name>", "Rename the rack or device you look at", function(ply, args)
    local e = IsValid(ply) and aimed(ply)
    local name = table.concat(args, " "):sub(1, 32)
    if not e or (e:GetClass() ~= "nrack_rack" and e:GetClass() ~= "nrack_device") then return reply(ply, "Look at a rack or a device first.") end
    if not NRACK.CanTouch(ply, e) then return reply(ply, "That belongs to someone else.") end
    if name == "" then return reply(ply, "Usage: !nrack name <new name>") end
    if e:GetClass() == "nrack_rack" then e:SetRackName(name) else e:SetLabel(name) end
    reply(ply, "Renamed to " .. name .. ".")
end)

add("unplug", false, "", "Unplug every cable from the device you look at", function(ply)
    local e = IsValid(ply) and aimed(ply)
    if not e then return reply(ply, "Look at a device first.") end
    if not NRACK.CanTouch(ply, e) then return reply(ply, "That belongs to someone else.") end
    local n = 0
    for i = #NRACK.CableList, 1, -1 do
        local c = NRACK.CableList[i]
        if c.a == e or c.b == e then NRACK.Unplug(c) n = n + 1 end
    end
    reply(ply, n == 0 and "No cables to unplug." or ("Unplugged " .. n .. " cable" .. (n > 1 and "s." or ".")))
end)

add("mine", false, "", "List your racks and loose devices", function(ply)
    local racks, loose = {}, 0
    for _, e in ipairs(ents.GetAll()) do
        if CLASSES[e:GetClass()] and owns(ply, e) then
            if e:GetClass() == "nrack_rack" then racks[#racks + 1] = e
            elseif e:GetClass() == "nrack_device" and not e:IsMounted() then loose = loose + 1 end
        end
    end
    if #racks == 0 and loose == 0 then return reply(ply, "You have no rack items out.") end
    for _, r in ipairs(racks) do
        local n = 0 for _ in pairs(r:Devices()) do n = n + 1 end
        reply(ply, string.format("%s: %dU, %d devices, %d m away.", r:GetRackName(), r:GetSize(), n, math.Round(r:GetPos():Distance(ply:GetPos()) * 0.0254)))
    end
    if loose > 0 then reply(ply, loose .. " device" .. (loose > 1 and "s are" or " is") .. " not in a rack.") end
end)

add("items", true, "", "List the item names give accepts", function(ply)
    local keys = { "rack12", "rack24", "rack42", "wall", "ant", "cabletool" }
    for _, g in ipairs(NRACK.ShopGroups) do for _, k in ipairs(g[2]) do keys[#keys + 1] = k end end
    local named = {}
    for _, k in ipairs(keys) do local d = NRACK.Defs[k] named[#named + 1] = d and (k .. " (" .. d.name .. ")") or k end
    reply(ply, "Items: " .. table.concat(named, ", "))
    local parts = {}
    for _, t in ipairs(NRACK.PartOrder) do for k, it in SortedPairs(NRACK.Parts[t].items) do parts[#parts + 1] = k .. " (" .. it[1] .. ")" end end
    reply(ply, "Parts (go into the storage of the rack you look at): " .. table.concat(parts, ", "))
end)

add("give", true, "<item> [count]", "Spawn an item in front of you (see !nrack items)", function(ply, args)
    if not IsValid(ply) then return reply(ply, "Run it in game.") end
    local key, count = args[1] or "", math.Clamp(tonumber(args[2]) or 1, 1, 10)
    if key == "cabletool" then ply:Give("nrack_cabletool") return reply(ply, "Gave you the cable tool.") end
    -- a part (CPU, RAM, ...) goes into the storage of the rack in view, where the server builder fits it for free
    for _, t in ipairs(NRACK.PartOrder) do
        if NRACK.Parts[t].items[key] then
            local e = aimed(ply)
            local rack = IsValid(e) and (e:GetClass() == "nrack_rack" and e or e.GetRack and e:GetRack())
            if not IsValid(rack) then return reply(ply, "Look at a rack: parts go into its storage.") end
            local nr = NRACK.RackData(rack)
            nr.spare[t] = nr.spare[t] or {}
            nr.spare[t][key] = (nr.spare[t][key] or 0) + count
            hook.Run("NRACK.RackChanged", rack)
            return reply(ply, "Put " .. count .. "x " .. NRACK.Parts[t].items[key][1] .. " in " .. rack:GetRackName() .. "'s storage.")
        end
    end
    local pos, ang, fwd = frontOf(ply, 70)
    local right = ang:Right()
    for i = 1, count do
        if not makeItem(ply, key, pos + right * (i - 1) * 26 + Vector(0, 0, 2), ang) then return reply(ply, "Unknown item '" .. key .. "'. See !nrack items.") end
    end
    reply(ply, "Spawned " .. count .. "x " .. key .. ".")
end)

-- A rack for owner at pos/ang from a spec: devs = { { key, u, parts, psuMode } }, returns the rack and its devices by index.
local function demoRack(owner, pos, ang, size, name, devs)
    local rack = makeItem(owner, "rack" .. size, pos, ang)
    rack:SetRackName(name)
    local phys = rack:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) end
    local out = {}
    for i, d in ipairs(devs) do
        local e = makeItem(owner, d[1], pos + Vector(0, 0, 100 + i * 4), ang)
        e:MountTo(rack, d[2])
        if d[3] then fill(e, d[3], d[4]) end
        out[i] = e
    end
    return rack, out
end

-- Bots that play the other rack owners (needs free player slots: a listen or dedicated server, not singleplayer).
local function demoBots(n)
    local bots = {}
    for _, b in ipairs(player.GetBots()) do if b:Nick():find("^Rack Bot") then bots[#bots + 1] = b end end
    for i = #bots + 1, n do
        if player.GetCount() >= game.MaxPlayers() then break end
        local b = player.CreateNextBot("Rack Bot " .. i)
        if IsValid(b) then bots[#bots + 1] = b end
    end
    for _, b in ipairs(bots) do
        if TEAM_NETENGINEER and b.changeTeam and b:Team() ~= TEAM_NETENGINEER then b:changeTeam(TEAM_NETENGINEER, true, true) end
        if b.addMoney and (b:getDarkRPVar("money") or 0) < 50000 then b:addMoney(100000) end
    end
    return bots
end

local function acceptOffers(owner, rack, max)
    if not IsValid(rack) then return 0 end
    NRACK.Evaluate(rack, false)
    local nr, n = NRACK.RackData(rack), 0
    for _, d in SortedPairs(rack:Devices()) do
        if d:DefT().kind == "server" and n < max then
            for _, o in ipairs(table.Copy(nr.offers)) do
                if n < max and NRACK.Actions.acceptOffer(owner, rack, nr, { offer = o.id, server = d:EntIndex() }) then n = n + 1 break end
            end
        end
    end
    NRACK.Evaluate(rack, false)
    return n
end

-- A street of racks to test with: yours, a linked second rack, and three bot players' racks, two shared fiber
-- points, running contracts, a broadcast storm to find and an attack on your rack to block.
local function demoMulti(ply)
    local base, ang, fwd = frontOf(ply, 150)
    local right = -ang:Right() -- left to right as the player sees it
    local function at(k) local tr = util.TraceLine({ start = base + right * k + Vector(0, 0, 60), endpos = base + right * k - Vector(0, 0, 200), filter = ply }) return tr.HitPos end
    local bots = demoBots(3)
    local starter, hoster, hacker = bots[1] or ply, bots[2] or ply, bots[3] or ply
    local CH = { cpu = { "c16" }, ram = { "r64", "r64" }, gpu = {}, disk = { "ssd2", "ssd2" }, nic = {}, psu = { "p500" } }
    local SMALL = { cpu = { "c4" }, ram = { "r16" }, gpu = {}, disk = { "hdd8" }, nic = {}, psu = { "p500" } }

    -- two shared fiber points between the racks (not saved to the map: the demo is temporary)
    -- on the wall behind the racks at chest height when there is one within reach, else standing on the floor
    local function pointAt(k)
        local from = at(k) + Vector(0, 0, 50)
        local tr = util.TraceLine({ start = from, endpos = from + fwd * 260, mask = MASK_SOLID_BRUSHONLY })
        if tr.Hit and math.abs(tr.HitNormal.z) < 0.3 then return NRACK.SpawnPoint(tr.HitPos + tr.HitNormal * 0.1, tr.HitNormal:Angle()) end
        return NRACK.SpawnPoint(at(k) + Vector(0, 0, 1), ang)
    end
    local pA, pB = pointAt(-40), pointAt(200)
    pA.nrDemo, pB.nrDemo = true, true

    local main, m = demoRack(ply, at(-110), ang, 42, ply:Nick() .. "'s main rack", {
        { "gw_pro", 41 }, { "sw24", 39 }, { "ch_std", 29, CH },
        { "ch_gpu", 23, { cpu = { "c32", "c32" }, ram = { "r128", "r128", "r128", "r128" }, gpu = { "g2", "g2" }, disk = { "nvme8" }, nic = { "n10" }, psu = { "p2000", "p2000" } } },
        { "nas", 21 }, { "display", 32 }, { "pdu", 3 }, { "ups", 1 }, { "patch", 42 }, { "cableman", 40 }, { "blank", 38 }, { "blank", 31 }, { "batt", 4 } })
    m[5].parts = { disk = { "hdd8", "hdd8", "hdd8", "hdd8" } }
    local ant = makeItem(ply, "ant", at(-160), ang)
    local second, s = demoRack(ply, at(30), ang, 24, ply:Nick() .. "'s second rack", {
        { "sw24", 24 }, { "ch_compact", 20, SMALL }, { "ch_compact", 18, CH } })
    local r1, b1 = demoRack(starter, at(100), ang, 12, "Starter rack", { { "gw_lite", 12 }, { "sw8", 11 }, { "ch_compact", 9, SMALL } })
    local wall1 = makeItem(starter, "wall", at(135), ang)
    local r2, b2 = demoRack(hoster, at(260), ang, 24, "Hosting rack", { { "gw_pro", 24 }, { "sw24p", 23 }, { "ch_std", 20, CH }, { "ch_std", 17, CH } })
    local r3, b3 = demoRack(hacker, at(330), ang, 12, "Pentest rack", { { "gw_lite", 12 }, { "ch_std", 9, { cpu = { "c64" }, ram = { "r64" }, gpu = {}, disk = { "ssd2" }, nic = {}, psu = { "p1000" } } } })
    local wall3 = makeItem(hacker, "wall", at(365), ang)

    timer.Simple(0.6, function()
        local function plug(a, ap, b, bp, t) if IsValid(a) and IsValid(b) then local ok, why = NRACK.Connect(a, ap, b, bp, t) if not ok then reply(ply, "Demo cable skipped: " .. tostring(why)) end end end
        -- yours: fiber point A -> gateway WAN 1, 5G antenna -> WAN 2 (standby), switch, servers, NAS; fibre to the second rack
        plug(pA, 1, m[1], 1, "fibre") plug(ant, 1, m[1], 2, "cat6a") plug(m[2], 1, m[1], 3, "cat6a")
        plug(m[3], 1, m[2], 2, "cat6a") plug(m[4], 1, m[2], 3, "cat6a") plug(m[5], 1, m[2], 4, "cat6a")
        plug(m[2], 25, s[1], 25, "fibre") plug(s[2], 1, s[1], 1, "cat6a") plug(s[3], 1, s[1], 2, "cat6a")
        -- starter: its own wall port; its unmanaged switch is cabled into itself (a broadcast storm to find and fix)
        plug(wall1, 1, b1[1], 1, "cat5e") plug(b1[2], 1, b1[1], 3, "cat5e") plug(b1[3], 1, b1[2], 2, "cat5e") plug(b1[2], 7, b1[2], 8, "cat5e")
        -- hoster: shares fiber point A with you (port 2) and also uses point B
        plug(pA, 2, b2[1], 1, "fibre") plug(pB, 1, b2[1], 2, "cat6a") plug(b2[2], 1, b2[1], 3, "cat6a")
        plug(b2[3], 1, b2[2], 2, "cat6a") plug(b2[4], 1, b2[2], 3, "cat6a")
        -- hacker
        plug(wall3, 1, b3[1], 1, "cat5e") plug(b3[2], 1, b3[1], 3, "cat6a")
    end)
    -- offers appear on each rack's first economy tick: keep trying for a while
    local tries = 0
    timer.Create("nrack_demo_offers", 2, 8, function()
        tries = tries + 1
        local a = (IsValid(main) and #NRACK.RackData(main).contracts < 2 and acceptOffers(ply, main, 2 - #NRACK.RackData(main).contracts) or 0)
        if IsValid(second) and #NRACK.RackData(second).contracts == 0 then acceptOffers(ply, second, 1) end
        if IsValid(r1) and #NRACK.RackData(r1).contracts == 0 then acceptOffers(starter, r1, 1) end
        if IsValid(r2) and #NRACK.RackData(r2).contracts < 2 then acceptOffers(hoster, r2, 2 - #NRACK.RackData(r2).contracts) end
    end)
    timer.Simple(2, function()
        local a = 0
        if IsValid(r2) then NRACK.RackData(r2).uncollected = 2500 end
        -- the pentest rack attacks your main rack, so you get the alert (Block it from the alert or Security page)
        local old = NRACK.Overrides.NewRackProtection
        NRACK.Overrides.NewRackProtection = 0
        local ok, why = false, "no attack action"
        if hacker ~= ply and NRACK.Actions.attack then ok, why = NRACK.Actions.attack(hacker, r3, NRACK.RackData(r3), { target = main:EntIndex() }) end
        NRACK.Overrides.NewRackProtection = old
        reply(ply, "Test street ready: your two linked racks (contracts start in a few seconds), Starter (storm on its switch), Hosting (shares fiber point A), Pentest " ..
            (ok and "(attacking your main rack now)" or ("(no attack: " .. tostring(why) .. ")")) .. ". " .. #bots .. " bot owners. '!nrack cleanup all' removes it.")
    end)
end

add("demo", true, "[multi]", "Spawn a cabled 42U rack; 'multi' spawns a test street with bot owners, shared fiber points, contracts and an attack", function(ply, args)
    if not IsValid(ply) then return reply(ply, "Run it in game.") end
    if args and args[1] == "multi" then return demoMulti(ply) end
    local pos, ang = frontOf(ply, 90)
    local right = ang:Right()
    local rack = makeItem(ply, "rack42", pos, ang)
    rack:SetRackName(ply:Nick() .. "'s rack")
    local phys = rack:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) end
    local function dev(key, u)
        local e = makeItem(ply, key, pos + Vector(0, 0, 100), ang)
        e:MountTo(rack, u)
        return e
    end
    -- laid out like a real rack: network at the top, the 6U screen at eye level, servers under it, power at the bottom
    dev("patch", 42)
    local gw = dev("gw_pro", 41)
    dev("cableman", 40)
    local sw = dev("sw24", 39)
    dev("blank", 38)
    dev("display", 32)
    dev("blank", 31)
    local web, game = dev("ch_std", 29), dev("ch_std", 27)
    local gpu, nas = dev("ch_gpu", 23), dev("nas", 21)
    dev("batt", 4) dev("pdu", 3) dev("ups", 1)
    fill(web, { cpu = { "c16" }, ram = { "r64", "r64" }, gpu = {}, disk = { "ssd2", "ssd2" }, nic = {}, psu = { "p500" } })
    fill(game, { cpu = { "c32" }, ram = { "r64", "r64", "r64", "r64" }, gpu = {}, disk = { "nvme8" }, nic = {}, psu = { "p1000" } })
    fill(gpu, { cpu = { "c32", "c32" }, ram = { "r128", "r128", "r128", "r128" }, gpu = { "g2", "g2" }, disk = { "nvme8" }, nic = { "n10" }, psu = { "p2000", "p2000" } })
    nas.parts = { disk = { "hdd8", "hdd8", "hdd8", "hdd8" } }
    local wall = makeItem(ply, "wall", pos + right * -34 + Vector(0, 0, 2), ang)
    local ant = makeItem(ply, "ant", pos + right * 40, ang)
    -- let physics settle the loose items before measuring cable lengths
    timer.Simple(0.5, function()
        if not IsValid(rack) then return end
        local function plug(a, ap, b, bp, t)
            local ok, why = NRACK.Connect(a, ap, b, bp, t)
            if not ok then reply(ply, "Demo cable skipped: " .. why) end
        end
        plug(wall, 1, gw, 1, "fibre")
        plug(ant, 1, gw, 2, "cat6a")
        plug(sw, 1, gw, 3, "cat6a")
        plug(web, 1, sw, 2, "cat6a")
        plug(gpu, 1, sw, 3, "cat6a")
        plug(nas, 1, sw, 4, "cat6a")
        plug(game, 1, sw, 5, "cat6a")
        plug(gpu, 3, sw, 25, "dac")
    end)
    reply(ply, "Demo rack spawned. Carry devices in and out with E, plug cables with !nrack give cabletool.")
end)

-- Every model in front of the player, labelled, to review the set: devices floating in one row (grouped by shop group),
-- racks behind them with the 42U loaded and cabled with every cable type so each plug can be seen.
local function clearShowcase()
    for _, e in ipairs(ents.GetAll()) do if e.nrShowcase then e:Remove() end end
end
add("showcase", true, "[clear]", "Lay out every model in front of you to inspect them (clear removes it)", function(ply, args)
    clearShowcase()
    if args[1] == "clear" then return reply(ply, "Showcase removed.") end
    if not IsValid(ply) then return reply(ply, "Run it in game.") end
    local base, ang = frontOf(ply, 70)
    local right, fwd = ang:Right(), -ang:Forward() -- fwd points away from the player
    local function mark(e, label)
        if not IsValid(e) then return end
        e.nrShowcase = true
        if label then e:SetNWString("nrShowcase", label) end
        local phys = e:GetPhysicsObject()
        if IsValid(phys) then phys:EnableMotion(false) phys:Sleep() end
        return e
    end
    -- one row, centred on the player, a wider gap between shop groups
    local items, x = {}, 0
    for gi, g in ipairs(NRACK.ShopGroups) do
        for _, k in ipairs(g[2]) do
            local d = NRACK.Defs[k]
            if d and d.u and not d.ext then items[#items + 1] = { k = k, x = x } x = x + 24 end
        end
        x = x + 14
    end
    local half = (x - 38) / 2
    for _, it in ipairs(items) do
        local d = NRACK.Defs[it.k]
        mark(makeItem(ply, it.k, base + right * (it.x - half) + Vector(0, 0, 40), ang), d.name .. " · " .. d.u .. "U")
    end
    -- racks behind the row
    local back = base + fwd * 70
    local racks = {}
    for i, size in ipairs({ 12, 24, 42 }) do
        racks[size] = mark(makeItem(ply, "rack" .. size, back + right * ((i - 2) * 46), ang), size .. "U rack")
    end
    local fill = { { "gw_pro", 41 }, { "sw48", 40 }, { "agg", 39 }, { "patch", 38 }, { "fw", 37 }, { "ch_compact", 36 }, { "ch_std", 34 }, { "ch_gpu", 30 },
        { "ch_store", 26 }, { "nas", 24 }, { "display", 17 }, { "cableman", 16 }, { "blank", 15 }, { "pdu", 5 }, { "batt", 3 }, { "ups", 1 } }
    local in42 = {}
    for _, f in ipairs(fill) do
        local e = makeItem(ply, f[1], racks[42]:GetPos() + Vector(0, 0, 120), ang)
        if IsValid(e) then e.nrShowcase = true e:MountTo(racks[42], f[2]) in42[f[1]] = e end
    end
    local wall = mark(makeItem(ply, "wall", back + right * 80 + Vector(0, 0, 2), ang), "ISP wall port")
    local ant = mark(makeItem(ply, "ant", back + right * 104, ang), "5G antenna")
    -- one of every cable type, so every plug and cable can be inspected
    timer.Simple(0.5, function()
        if not IsValid(racks[42]) then return end
        local function plug(a, ap, b, bp, kind) if IsValid(a) and IsValid(b) then NRACK.Connect(a, ap, b, bp, kind) end end
        plug(wall, 1, in42.gw_pro, 1, "fibre")        -- fibre: LC duplex into the 10G WAN cage
        plug(ant, 1, in42.gw_pro, 2, "cat6a")         -- Cat6A into the 2.5G WAN
        plug(in42.gw_pro, 3, in42.sw48, 1, "cat5e")   -- Cat5e
        plug(in42.sw48, 2, in42.ch_std, 1, "cat6a")   -- Cat6A
        plug(in42.sw48, 49, in42.agg, 1, "dac")       -- DAC between SFP cages
        plug(in42.agg, 2, in42.fw, 1, "fibre")        -- fibre between SFP cages
    end)
    reply(ply, "Showcase: " .. #items .. " devices in a row, 3 racks (42U loaded and cabled with every cable type), wall port and antenna. '!nrack showcase clear' removes it.")
end)

add("pointtool", "config", "", "Get the fiber point tool: place shared internet points around the map", function(ply)
    if not IsValid(ply) then return reply(ply, "Run it in game.") end
    ply:Give("nrack_pointtool")
    ply:SelectWeapon("nrack_pointtool")
    reply(ply, "Fiber point tool: left click a wall to place, right click a point to remove. Points save for this map. This map has " .. #NRACK.MapPoints() .. ".")
end)

add("cleanup", false, "[all]", "Remove your rack items (admins: 'all' removes everyone's)", function(ply, args)
    local all = args[1] == "all"
    if all and not isAdmin(ply) then return reply(ply, "Only admins can remove everyone's items.") end
    local n = 0
    for _, e in ipairs(ents.GetAll()) do
        -- map fiber points are not anyone's items: only the point tool removes them
        if CLASSES[e:GetClass()] and (e:GetClass() ~= "nrack_fiberpoint" or (all and e.nrDemo)) and (all or owns(ply, e)) and not (e:GetClass() == "nrack_device" and e:IsMounted()) then
            if e:GetClass() == "nrack_rack" then for _, d in pairs(e:Devices()) do d:Remove() n = n + 1 end end
            e:Remove() n = n + 1
        end
    end
    reply(ply, "Removed " .. n .. " item" .. (n == 1 and "." or "s."))
end)

function NRACK.RunCommand(ply, name, args)
    local c = NRACK.Commands[(name or "help"):lower()]
    if not c then return reply(ply, "Unknown command. Type !nrack help.") end
    if c.admin == "config" and not NRACK.CanConfigure(ply) then return reply(ply, "You need the nrack_config permission.") end
    if c.admin == true and not isAdmin(ply) then return reply(ply, "That command is for admins (nrack_admin permission).") end
    c.run(ply, args or {})
end

hook.Add("PlayerSay", "NRACK.Commands", function(ply, text)
    local lower = text:lower()
    if lower:match("^!rackconfig") then NRACK.RunCommand(ply, "config", {}) return "" end
    if lower ~= "!nrack" and not lower:match("^!nrack%s") then return end
    local args = string.Explode("%s+", text:Trim(), true)
    table.remove(args, 1)
    NRACK.RunCommand(ply, table.remove(args, 1), args)
    return ""
end)

concommand.Add("nrack", function(ply, _, args)
    local a = table.Copy(args)
    NRACK.RunCommand(ply, table.remove(a, 1), a)
end)
