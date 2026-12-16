-- Health: racks, devices, wall ports and antennas take damage and are destroyed at 0 (config Damage, *Health).
-- Hits on a rack land on the device in the U that was hit. Below 35 % an item sparks; at 0 a device bursts and is
-- removed (its cables drop, its contracts stop being served), a rack bursts and its devices fall out loose.
-- Health is a networked int "nrHP" (max: NRACK.MaxHealth), so the hover card and the app can show it.
NRACK = NRACK or {}
local function cfg(k, d) local v = NRACK.GetConfig(k) if v == nil then return d end return v end

function NRACK.SetHealth(e, hp) e:SetNW2Int("nrHP", math.Clamp(math.floor(hp), 0, NRACK.MaxHealth(e))) end

local function log(rack, kind, text) if IsValid(rack) and NRACK.Econ then NRACK.Econ.Log(NRACK.RackData(rack), kind, text) end end
local function nameOf(e) return e.DisplayName and e:DisplayName() or e.GetRackName and e:GetRackName() or e.PrintName or "item" end

local function burst(e, big)
    local ed = EffectData()
    ed:SetOrigin(e:WorldSpaceCenter())
    ed:SetMagnitude(big and 3 or 1)
    ed:SetScale(big and 2 or 1)
    util.Effect(big and "Explosion" or "cball_explode", ed, true, true)
    util.Effect("ManhackSparks", ed, true, true)
    e:EmitSound(big and "ambient/explosions/explode_" .. math.random(7, 9) .. ".wav" or "ambient/energy/zap" .. math.random(7, 9) .. ".wav", big and 90 or 80)
    e:EmitSound("physics/metal/metal_box_break" .. math.random(1, 2) .. ".wav", 80, big and 80 or 110)
end

local function reward(attacker, e)
    local owner = NRACK.RackOwner(e)
    local r = cfg("DestroyReward", 0)
    if r > 0 and IsValid(attacker) and attacker:IsPlayer() and attacker ~= owner and attacker.addMoney then
        attacker:addMoney(r)
        NRACK.Toast(attacker, "success", "Destroyed " .. nameOf(e), "+" .. NRACK.Fmt.money(r))
    end
end

local function unplugAll(e)
    for i = #NRACK.CableList, 1, -1 do local c = NRACK.CableList[i] if c.a == e or c.b == e then NRACK.Unplug(c) end end
end

function NRACK.Destroy(e, attacker)
    if not IsValid(e) or e.nrDestroyed then return end
    e.nrDestroyed = true
    local owner, who = NRACK.RackOwner(e), IsValid(attacker) and attacker:IsPlayer() and attacker:Nick() or nil
    reward(attacker, e)
    if e:GetClass() == "nrack_rack" then
        burst(e, true)
        for _, d in pairs(e:Devices()) do if IsValid(d) then d:Unmount() end end -- the hardware survives and falls out
        if IsValid(owner) then NRACK.Toast(owner, "error", e:GetRackName() .. " was destroyed", (who and (who .. " destroyed it. ") or "") .. "Its devices fell out; put them in a new rack.") end
        timer.Simple(0, function() if IsValid(e) then e:Remove() end end)
        return
    end
    burst(e, false)
    local rack = e.GetRack and e:GetRack()
    log(rack, "bad", nameOf(e) .. " was destroyed" .. (who and (" by " .. who) or ""))
    if IsValid(owner) then NRACK.Toast(owner, "error", nameOf(e) .. " was destroyed", who and ("By " .. who .. ".") or "It took too much damage.") end
    unplugAll(e)
    if IsValid(rack) then e:SetParent(nil) end
    e:Remove()
    if IsValid(rack) then timer.Simple(0, function() if IsValid(rack) then rack:DevicesChanged() hook.Run("NRACK.RackChanged", rack) end end) end
end

-- Called by every damageable entity's OnTakeDamage.
function NRACK.TakeDamage(e, dmg)
    if not cfg("Damage", true) or e.nrDestroyed then return end
    local target = e
    if e:GetClass() == "nrack_rack" then
        -- the device in the hit U takes it (traces hit the rack, not the parented devices)
        local pos = dmg:GetDamagePosition()
        for _, d in pairs(e:Devices()) do
            if IsValid(d) and pos ~= vector_origin then
                local l = d:WorldToLocal(pos)
                local h = d:DefT().u * NRACK.U
                if l.x > -24 and l.x < 2 and l.z > -0.5 and l.z < h + 0.5 and math.abs(l.y) < 10 then target = d break end
            end
        end
    end
    local amount = dmg:GetDamage()
    if amount <= 0 then return end
    local hp = NRACK.Health(target) - amount
    NRACK.SetHealth(target, hp)
    local max = NRACK.MaxHealth(target)
    if hp <= 0 then return NRACK.Destroy(target, dmg:GetAttacker()) end
    if hp < max * 0.35 and (target.nrSparkAt or 0) < CurTime() then
        target.nrSparkAt = CurTime() + 0.6
        local ed = EffectData() ed:SetOrigin(target:WorldSpaceCenter()) ed:SetMagnitude(1) ed:SetScale(0.5)
        util.Effect("ManhackSparks", ed, true, true)
        target:EmitSound("ambient/energy/spark" .. math.random(1, 6) .. ".wav", 70, 100, 0.7)
    end
    -- tell the owner once per minute that something is being hurt
    local owner = NRACK.RackOwner(target)
    if IsValid(owner) and (target.nrWarnAt or 0) < CurTime() then
        target.nrWarnAt = CurTime() + 60
        local att = dmg:GetAttacker()
        NRACK.Toast(owner, "warn", nameOf(target) .. " is being damaged", math.Round(hp / max * 100) .. "% health left" .. (IsValid(att) and att:IsPlayer() and att ~= owner and (", hit by " .. att:Nick()) or "") .. ".")
    end
    local rack = target:GetClass() == "nrack_rack" and target or target.GetRack and target:GetRack()
    if IsValid(rack) then hook.Run("NRACK.RackChanged", rack) end
end

-- Low-health items keep sparking now and then, so damage shows from across the room.
timer.Create("nrack_damage_sparks", 3, 0, function()
    if not cfg("Damage", true) then return end
    for _, cls in ipairs({ "nrack_device", "nrack_rack", "nrack_wallport", "nrack_antenna" }) do
        for _, e in ipairs(ents.FindByClass(cls)) do
            local max = NRACK.MaxHealth(e)
            local hp = e:GetNW2Int("nrHP", max)
            if hp < max * 0.35 and math.random() < 0.5 then
                local ed = EffectData() ed:SetOrigin(e:WorldSpaceCenter() + VectorRand() * 4) ed:SetMagnitude(1) ed:SetScale(0.4)
                util.Effect("ManhackSparks", ed, true, true)
                e:EmitSound("ambient/energy/spark" .. math.random(1, 6) .. ".wav", 60, 100, 0.5)
            end
        end
    end
end)
