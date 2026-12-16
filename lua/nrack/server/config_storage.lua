-- In-game config: validates edits, saves overrides to data/nrack/config.json and syncs them to clients.
local PATH = "nrack/config.json"

local function validate(f, v)
    if f.type == "number" then
        v = tonumber(v)
        if not v or v ~= v then return false, "must be a number" end
        if (f.min and v < f.min) or (f.max and v > f.max) then return false, ("must be between %s and %s"):format(f.min, f.max) end
        return true, v
    elseif f.type == "bool" then
        if type(v) ~= "boolean" then return false, "must be on or off" end
        return true, v
    elseif f.type == "string" then
        if type(v) ~= "string" or #v > 300 then return false, "must be text under 300 characters" end
        return true, v
    elseif f.type == "jobs" or f.type == "groups" then
        if v == false and f.type == "jobs" then return true, false end
        if type(v) ~= "table" or #v > 64 then return false, "must be a list" end
        local out = {}
        for _, s in ipairs(v) do
            if type(s) ~= "string" or #s > 64 or s == "" then return false, "has an invalid entry" end
            out[#out + 1] = s
        end
        if f.type == "jobs" and #out == 0 then return true, false end -- empty = every job
        return true, out
    end
    return false, "cannot be set"
end

local function validPrice(item, n)
    if not NRACK.PriceBase[item] then return false, "unknown item" end
    n = tonumber(n)
    if not n or n ~= n or n < 0 or n > 1e9 then return false, "price must be 0 to 1,000,000,000" end
    return true, math.floor(n)
end

local function save()
    file.CreateDir("nrack")
    file.Write(PATH, util.TableToJSON(NRACK.Overrides, true))
end

local function sync(target)
    local data = util.Compress(util.TableToJSON({ o = NRACK.Overrides, job = NRACK.JobApplied }))
    net.Start("nrack_config")
    net.WriteString("sync")
    net.WriteUInt(#data, 16)
    net.WriteData(data, #data)
    if target then net.Send(target) else net.Broadcast() end
end

function NRACK.SetConfig(key, value, reset, ply)
    local item = key:match("^Prices%.(.+)$")
    if item then
        local p = NRACK.Overrides.Prices or {}
        if reset then p[item] = nil else
            local ok, n = validPrice(item, value)
            if not ok then return false, n end
            p[item] = n
        end
        NRACK.Overrides.Prices = next(p) and p or nil
    else
        local f = NRACK.SchemaByKey[key]
        if not f or f.type == "price" then return false, "unknown setting" end
        if reset then NRACK.Overrides[key] = nil else
            local ok, v = validate(f, value)
            if not ok then return false, v end
            NRACK.Overrides[key] = v
        end
    end
    save()
    sync()
    local msg = ("[NRACK] %s %s %s"):format(IsValid(ply) and (ply:Nick() .. " (" .. ply:SteamID() .. ")") or "Console", reset and "reset" or "set", key .. (reset and "" or (" = " .. util.TableToJSON({ value }):sub(2, -2))))
    MsgN(msg)
    if ServerLog then ServerLog(msg .. "\n") end
    hook.Run("NRACK.ConfigChanged", key)
    return true
end

-- Load saved overrides, dropping anything that no longer validates (e.g. a removed setting).
do
    local raw = util.JSONToTable(file.Read(PATH, "DATA") or "") or {}
    local clean = {}
    for k, v in pairs(raw) do
        if k == "Prices" and type(v) == "table" then
            for item, n in pairs(v) do
                local ok, p = validPrice(item, n)
                if ok then clean.Prices = clean.Prices or {}; clean.Prices[item] = p end
            end
        elseif NRACK.SchemaByKey[k] then
            local ok, val = validate(NRACK.SchemaByKey[k], v)
            if ok then clean[k] = val else MsgN("[NRACK] Ignored saved setting " .. k .. ": " .. val) end
        end
    end
    NRACK.Overrides = clean
end

net.Receive("nrack_config", function(_, ply)
    local kind = net.ReadString()
    if kind == "get" then return sync(ply) end
    if kind ~= "set" or (ply.nrackCfgNext or 0) > CurTime() then return end
    ply.nrackCfgNext = CurTime() + 0.05
    if not NRACK.CanConfigure(ply) then return end
    local key, reset = net.ReadString(), net.ReadBool()
    local value
    if not reset then value = (util.JSONToTable(net.ReadString()) or {}).v end
    local ok, err = NRACK.SetConfig(key, value, reset, ply)
    if not ok then ply:ChatPrint("[Neural Rack] " .. key .. " " .. err) end
end)

-- Chat and console commands (!nrack config, !rackconfig) live in server/commands.lua.

