-- Catalogue: copied from design/app.js (the source of truth). Items = { name, value, watts, price }.
NRACK = NRACK or {}

NRACK.Parts = {
    cpu = { label = "CPU", unit = "cores", items = { c4 = { "4-core CPU", 4, 65, 800 }, c16 = { "16-core CPU", 16, 150, 3200 }, c32 = { "32-core CPU", 32, 225, 7500 }, c64 = { "64-core CPU", 64, 360, 16000 } } },
    ram = { label = "Memory", unit = "GB", items = { r16 = { "16 GB stick", 16, 5, 300 }, r64 = { "64 GB stick", 64, 8, 1100 }, r128 = { "128 GB stick", 128, 10, 2400 } } },
    gpu = { label = "GPU", unit = "GPU power", items = { g1 = { "Entry GPU", 1, 75, 2500 }, g2 = { "Render GPU", 4, 250, 9000 }, g3 = { "AI GPU", 12, 700, 30000 } } },
    disk = { label = "Disk", unit = "TB", items = { hdd8 = { "8 TB hard disk", 8, 8, 400 }, ssd2 = { "2 TB SSD", 2, 4, 600 }, nvme8 = { "8 TB NVMe", 8, 12, 2200 } } },
    nic = { label = "Network card", unit = "port speed", items = { n25 = { "2x 2.5G card", 2500, 6, 500 }, n10 = { "2x 10G card", 10000, 12, 1400 }, n25g = { "2x 25G card", 25000, 20, 3500 } } },
    psu = { label = "Power supply", unit = "W", items = { p500 = { "500 W supply", 500, 0, 300 }, p1000 = { "1000 W supply", 1000, 0, 700 }, p2000 = { "2000 W supply", 2000, 0, 1800 } } },
}
NRACK.PartOrder = { "cpu", "ram", "gpu", "disk", "nic", "psu" }

function NRACK.Part(t, k)
    local it = NRACK.Parts[t].items[k]
    return { name = it[1], v = it[2], w = it[3], price = it[4] }
end

NRACK.Defs = {
    gw_lite = { name = "Gateway Lite", kind = "gateway", stp = true, u = 1, w = 15, price = 2000, route = { 1000, 500 }, ports = { { "wan", 1000, 2 }, { "lan", 1000, 4 } }, spec = "2x 1G WAN, 4x 1G" },
    gw_plus = { name = "Gateway Plus", kind = "gateway", stp = true, u = 1, w = 25, price = 5000, route = { 5000, 2500 }, ports = { { "wan", 2500, 2 }, { "lan", 2500, 8 } }, spec = "2x 2.5G WAN, 8x 2.5G" },
    gw_pro = { name = "Gateway Pro", kind = "gateway", stp = true, u = 1, w = 40, price = 9000, route = { 10000, 5000 }, wanPorts = 4, ports = { { "wan", 10000, 1 }, { "wan", 2500, 1 }, { "lan", 1000, 8 }, { "lan", 10000, 2 } }, spec = "10G + 2.5G WAN, 8x 1G, 2x 10G" },
    gw_ent = { name = "Gateway Enterprise", kind = "gateway", stp = true, u = 2, w = 120, price = 28000, route = { 25000, 12000 }, wanPorts = 4, ports = { { "wan", 25000, 2 }, { "lan", 25000, 4 } }, spec = "2x 25G WAN, 4x 25G" },
    gw_core = { name = "Core Router", kind = "gateway", stp = true, u = 2, w = 200, price = 60000, route = { 50000, 25000 }, wanPorts = 6, ports = { { "wan", 25000, 2 }, { "lan", 25000, 6 }, { "lan", 10000, 8 } }, spec = "2x 25G WAN, 6x 25G, 8x 10G; up to 6 WAN ports" },
    sw8 = { name = "Switch 8", kind = "switch", u = 1, w = 10, price = 600, ports = { { "lan", 1000, 8 } }, spec = "8x 1G" },
    sw16 = { name = "Switch 16", kind = "switch", u = 1, w = 18, price = 1200, ports = { { "lan", 1000, 16 }, { "lan", 10000, 2 } }, spec = "16x 1G, 2x 10G" },
    sw24 = { name = "Switch 24", kind = "switch", u = 1, w = 30, price = 2200, ports = { { "lan", 1000, 24 }, { "lan", 10000, 2 } }, spec = "24x 1G, 2x 10G" },
    sw48 = { name = "Switch 48", kind = "switch", stp = true, u = 1, w = 55, price = 4200, ports = { { "lan", 1000, 48 }, { "lan", 10000, 4 } }, spec = "48x 1G, 4x 10G" },
    sw24p = { name = "Switch Pro 24", kind = "switch", stp = true, u = 1, w = 60, price = 6500, ports = { { "lan", 2500, 24 }, { "lan", 10000, 4 } }, spec = "24x 2.5G, 4x 10G" },
    sw48p = { name = "Switch Pro 48", kind = "switch", stp = true, u = 1, w = 95, price = 11000, ports = { { "lan", 2500, 48 }, { "lan", 25000, 4 } }, spec = "48x 2.5G, 4x 25G" },
    agg = { name = "Aggregation Switch", kind = "switch", stp = true, u = 1, w = 110, price = 14000, ports = { { "lan", 10000, 24 }, { "lan", 25000, 4 } }, spec = "24x 10G, 4x 25G" },
    agg_pro = { name = "Aggregation Pro", kind = "switch", stp = true, u = 1, w = 180, price = 26000, ports = { { "lan", 25000, 32 } }, spec = "32x 25G" },
    fw = { name = "Firewall Appliance", kind = "firewall", stp = true, u = 1, w = 80, price = 12000, ports = { { "lan", 10000, 2 } }, spec = "Scans at 10 Gbps so the gateway keeps full speed" },
    ch_edge = { name = "Edge server", kind = "server", u = 1, w = 15, price = 900, slots = { cpu = 1, ram = 2, gpu = 0, disk = 2, nic = 1, psu = 1 }, ports = { { "lan", 2500, 2 } }, spec = "1 CPU, 2 RAM, 2 disks, 2x 2.5G" },
    ch_compact = { name = "Compact server", kind = "server", u = 1, w = 20, price = 1500, slots = { cpu = 1, ram = 4, gpu = 0, disk = 4, nic = 1, psu = 1 }, ports = { { "lan", 1000, 2 } }, spec = "1 CPU, 4 RAM, 4 disks, 1 card" },
    ch_std = { name = "Standard server", kind = "server", u = 2, w = 30, price = 3000, slots = { cpu = 2, ram = 8, gpu = 1, disk = 8, nic = 2, psu = 2 }, ports = { { "lan", 1000, 2 } }, spec = "2 CPU, 8 RAM, 1 GPU, 8 disks" },
    ch_hd = { name = "Dense server", kind = "server", u = 2, w = 45, price = 7500, slots = { cpu = 4, ram = 16, gpu = 0, disk = 12, nic = 2, psu = 2 }, ports = { { "lan", 10000, 2 } }, spec = "4 CPU, 16 RAM, 12 disks, 2x 10G" },
    ch_gpu = { name = "GPU server", kind = "server", u = 4, w = 40, price = 6000, slots = { cpu = 2, ram = 16, gpu = 4, disk = 4, nic = 2, psu = 2 }, ports = { { "lan", 1000, 2 } }, spec = "2 CPU, 16 RAM, 4 GPU, 4 disks" },
    ch_ai = { name = "AI server", kind = "server", u = 6, w = 80, price = 18000, slots = { cpu = 2, ram = 32, gpu = 8, disk = 8, nic = 4, psu = 4 }, ports = { { "lan", 10000, 2 } }, spec = "2 CPU, 32 RAM, 8 GPU, 8 disks, 2x 10G" },
    ch_store = { name = "Storage server", kind = "server", u = 4, w = 35, price = 5000, slots = { cpu = 1, ram = 8, gpu = 0, disk = 24, nic = 2, psu = 2 }, ports = { { "lan", 1000, 2 } }, spec = "1 CPU, 8 RAM, 24 disks" },
    nas = { name = "NAS", kind = "nas", u = 2, w = 45, price = 3500, slots = { disk = 8 }, ports = { { "lan", 1000, 2 } }, spec = "8 disk bays, 2x 1G" },
    nas_pro = { name = "NAS Pro", kind = "nas", u = 4, w = 70, price = 8000, slots = { disk = 16 }, ports = { { "lan", 10000, 2 } }, spec = "16 disk bays, 2x 10G" },
    ups = { name = "UPS", kind = "ups", u = 2, w = 25, price = 4000, wh = 600, spec = "600 Wh battery" },
    ups_pro = { name = "UPS Pro", kind = "ups", u = 4, w = 40, price = 9000, wh = 2000, spec = "2,000 Wh battery" },
    batt = { name = "Battery pack", kind = "battery", u = 2, w = 0, price = 2500, wh = 1200, spec = "+1,200 Wh for the UPS" },
    pdu = { name = "Smart PDU", kind = "pdu", u = 1, w = 8, price = 1800, spec = "Power per device; switches off low priority devices instead of tripping" },
    patch = { name = "Patch panel", kind = "patch", u = 1, w = 0, price = 300, spec = "24 ports, tidies cables" },
    display = { name = "Status display", kind = "display", u = 6, w = 45, price = 2500, spec = "6U screen: income, contracts, bandwidth and power at a glance" },
    cableman = { name = "Cable manager", kind = "blank", u = 1, w = 0, price = 150, spec = "Cable tidy" },
    blank = { name = "Blank panel", kind = "blank", u = 1, w = 0, price = 40, spec = "Covers an empty U" },
    -- ISP hand-offs take copper or fibre ("any"), so every gateway can reach them; the cable sets the speed
    wall = { name = "ISP wall port", kind = "wall", ext = true, u = 1, w = 0, price = 500, ports = { { "wan", 10000, 1, "any" } } },
    -- placed by admins with the fiber point tool (server/points.lua); anyone may plug in, each player pays their own plan
    fiber = { name = "Fiber point", kind = "wall", ext = true, u = 1, w = 0, price = 0, ports = { { "wan", 10000, 4, "any" } } },
    ant = { name = "5G antenna", kind = "antenna", ext = true, u = 1, w = 0, price = 3000, ports = { { "wan", 2500, 1 } } },
}

NRACK.ShopGroups = {
    { "Network", { "gw_lite", "gw_plus", "gw_pro", "gw_ent", "gw_core", "sw8", "sw16", "sw24", "sw48", "sw24p", "sw48p", "agg", "agg_pro", "fw" } },
    { "Servers and storage", { "ch_edge", "ch_compact", "ch_std", "ch_hd", "ch_gpu", "ch_ai", "ch_store", "nas", "nas_pro" } },
    { "Power", { "ups", "ups_pro", "batt", "pdu" } },
    { "Other", { "patch", "display", "cableman", "blank" } },
}
NRACK.Cables = {
    cat5e = { name = "Cat5e", max = 1000, conn = "rj45", price = 5 },
    cat6a = { name = "Cat6A", max = 10000, conn = "rj45", price = 15 },
    dac = { name = "DAC", max = 25000, conn = "sfp", price = 60, short = true },
    fibre = { name = "Fibre", max = 25000, conn = "sfp", price = 90 },
}
NRACK.Plans = {
    copper = { name = "Copper", down = 80, up = 20, bill = 50, fault = "High" },
    cable = { name = "Cable", down = 500, up = 50, bill = 150, fault = "Medium" },
    fibre = { name = "Full fibre", down = 1000, up = 1000, bill = 600, fault = "Low" },
    leased = { name = "Leased line", down = 10000, up = 10000, bill = 2000, fault = "Very low" },
    g5 = { name = "5G", down = 300, up = 50, bill = 200, fault = "Medium", wireless = true },
}
NRACK.Feeds = { [10] = { 2300, 0 }, [16] = { 3680, 8000 }, [32] = { 7360, 20000 } }
NRACK.KWH = 1000
NRACK.RackSizes = { [12] = { price = 3000 }, [24] = { price = 7000 }, [42] = { price = 12000 } }
NRACK.CableToolPrice = 500

-- Every buyable thing with its catalogue price, for NRACK.Price and the config editor.
NRACK.PriceItems = {}
do
    local function add(key, name, group, price) NRACK.PriceItems[#NRACK.PriceItems + 1] = { key = key, name = name, group = group, base = price } end
    for _, size in ipairs({ 12, 24, 42 }) do add("rack" .. size, size .. "U rack", "Racks", NRACK.RackSizes[size].price) end
    for _, g in ipairs(NRACK.ShopGroups) do for _, k in ipairs(g[2]) do add(k, NRACK.Defs[k].name, g[1], NRACK.Defs[k].price) end end
    add("wall", NRACK.Defs.wall.name, "World", NRACK.Defs.wall.price)
    add("ant", NRACK.Defs.ant.name, "World", NRACK.Defs.ant.price)
    add("cabletool", "Cable tool", "World", NRACK.CableToolPrice)
    for _, t in ipairs(NRACK.PartOrder) do
        local keys = table.GetKeys(NRACK.Parts[t].items)
        table.sort(keys, function(a, b) return NRACK.Parts[t].items[a][4] < NRACK.Parts[t].items[b][4] end)
        for _, k in ipairs(keys) do local it = NRACK.Parts[t].items[k]; add(k, it[1], "Parts: " .. NRACK.Parts[t].label, it[4]) end
    end
    for _, k in ipairs({ "cat5e", "cat6a", "dac", "fibre" }) do add(k, NRACK.Cables[k].name .. " cable", "Cables", NRACK.Cables[k].price) end
    NRACK.PriceBase = {}
    for _, it in ipairs(NRACK.PriceItems) do NRACK.PriceBase[it.key] = it.base end
end

-- Short label of a port on the port grid: "W1" for WAN. A gateway with assignable WAN ports keeps physical numbers
-- (port 5 stays 5 whatever its role); other devices number their LAN ports after the WAN ones.
function NRACK.PortLabel(defKey, ports, p)
    local def = NRACK.Defs[defKey]
    if def and def.wanPorts then return (p.kind == "wan" and "W" or "") .. p.i end
    if p.kind == "wan" then return "W" .. p.i end
    local wan = 0
    for _, q in ipairs(ports) do if q.kind == "wan" then wan = wan + 1 end end
    return tostring(p.i - wan)
end

function NRACK.Price(key)
    local over = (NRACK.GetConfig and NRACK.GetConfig("Prices") or NRACK.Config.Prices)[key]
    if over then return over end
    local base = NRACK.PriceBase[key]
    if not base then return nil end
    return math.Round(base * (NRACK.GetConfig and NRACK.GetConfig("PriceMultiplier") or NRACK.Config.PriceMultiplier))
end

-- Same as app.js ports(): built-in ports, then 2 per network card.
-- wans: gateways with wanPorts let the owner pick which built-in ports are WAN, as a list like "1,4,5" (device NW var
-- "Wans"; "" or nil keeps the catalogue's ports).
function NRACK.Ports(defKey, nicList, wans)
    local out = {}
    -- conn: "rj45", "sfp", or "any" (takes either plug); by default 10G and faster ports are SFP cages
    local function add(kind, speed, n, conn)
        for _ = 1, n do out[#out + 1] = { i = #out + 1, kind = kind, speed = speed, conn = conn or (speed >= 10000 and "sfp" or "rj45") } end
    end
    for _, p in ipairs(NRACK.Defs[defKey].ports or {}) do add(p[1], p[2], p[3], p[4]) end
    if NRACK.Defs[defKey].wanPorts and wans and wans ~= "" then
        local set = {}
        for n in string.gmatch(wans, "%d+") do set[tonumber(n)] = true end
        for i, p in ipairs(out) do p.kind = set[i] and "wan" or "lan" end
    end
    for _, n in ipairs(nicList or {}) do add("lan", NRACK.Part("nic", n).v, 2) end
    return out
end
