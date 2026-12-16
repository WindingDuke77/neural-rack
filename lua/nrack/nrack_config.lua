-- Neural Rack config. Edit the values below, or change most of them in game
-- with !nrack config (admins). In-game changes are saved to data/nrack/config.json
-- and override this file; "Reset" in the editor goes back to the value here.
--
-- Commands (chat !nrack <command>, or console nrack <command>):
--   help                 list the commands you can use
--   info                 what the rack or device you look at is doing
--   name <new name>      rename the rack or device you look at
--   unplug               unplug every cable from the device you look at
--   mine                 list your racks and loose devices
--   cleanup [all]        remove your rack items (admins: all = everyone's)
--   config               open the in-game config editor            (admin)
--   give <item> [count]  spawn an item in front of you              (admin)
--   items                list the item names give accepts           (admin)
--   demo                 spawn a cabled demo rack                   (admin)
--   showcase [clear]     lay out every model in front of you to inspect (admin)
NRACK = NRACK or {}

NRACK.Config = {
    ------------------------------------------------------------------ Job
    Job = {
        enabled = true,                             -- create the "Network Engineer" job (false = use your own jobs; needs a map change)
        name = "Network Engineer",                  -- job name shown in the F4 menu
        command = "netengineer",                    -- chat command to take the job: /netengineer
        color = { 22, 104, 227 },                   -- job colour, red green blue
        model = "models/player/hostage/hostage_04.mdl", -- player model
        salary = 65,                                -- pay every payday
        max = 4,                                    -- how many players can have the job at once (0 = no limit)
        description = "Build server racks, cable them up and rent out hosting to customers.",
    },
    AllowedJobs = { "netengineer" },                -- job commands that can buy rack items; false = every job can

    ------------------------------------------------------------------ Admin
    AdminSystem = "auto",                           -- who counts as an admin: "auto" (SAM, then ULX, then any CAMI admin mod), "sam", "ulx", "cami", or "groups" (only AdminGroups)
                                                    -- privileges to grant in your admin mod: nrack_config (config editor), nrack_admin (admin commands)
    AdminGroups = { "superadmin" },                 -- user groups that always count as admin, whatever AdminSystem says

    ------------------------------------------------------------------ Prices and limits
    PriceMultiplier = 1,                            -- multiplies every price (2 = everything costs double)
    Prices = {},                                    -- exact price per item, e.g. { sw24 = 2500, c64 = 20000, rack42 = 15000, cabletool = 500 }
    MaxRacks = 2,                                   -- racks one player can own
    MaxDevices = 30,                                -- devices one player can own (mounted or loose)

    ------------------------------------------------------------------ Health and destruction
    Damage = true,                                  -- racks and their hardware can be shot, blown up and destroyed
    RackHealth = 800,                               -- the rack frame (when it is destroyed, its devices fall out)
    DeviceHealth = 250,                             -- each server, switch, gateway and other rack device
    WorldItemHealth = 150,                          -- wall ports and 5G antennas (admin fiber points cannot be destroyed)
    RepairCostPerHP = 8,                            -- repair price per point of health, on the rack app's Rack page
    DestroyReward = 0,                              -- money a player gets for destroying someone else's rack item (DarkRP), 0 = none

    ------------------------------------------------------------------ Upgrades (bought per rack on its Upgrades page)
    UpgradesEnabled = true,                         -- show the Upgrades page and let players buy upgrades
    UpgradePriceMultiplier = 1,                     -- multiplies every upgrade price
    -- Each upgrade: name, what one level does, max level, price of each level, and "per" = the effect of one level.
    --   slots  = extra contracts at once      pay   = extra pay from every contract (0.05 = +5 %)
    --   offers = extra offers on the board    bills = cheaper internet and power bills (0.05 = -5 %)
    Upgrades = {
        slots  = { name = "Extra contract slots", desc = "+1 contract at once", max = 5, per = 1,    prices = { 5000, 12000, 25000, 50000, 100000 } },
        pay    = { name = "Premium hosting",      desc = "+5% pay from every contract", max = 5, per = 0.05, prices = { 8000, 18000, 35000, 70000, 140000 } },
        offers = { name = "Sales team",           desc = "+1 offer on the contract board", max = 3, per = 1, prices = { 4000, 10000, 22000 } },
        bills  = { name = "Bulk deals",           desc = "-5% internet and power bills", max = 4, per = 0.05, prices = { 6000, 14000, 30000, 60000 } },
    },

    ------------------------------------------------------------------ VIP (by user group: SAM, ULX or any admin mod's ranks)
    VipEnabled = true,
    -- Tiers from lowest to highest; a player gets the highest tier any of their groups matches. Every field is optional:
    --   contractSlots  extra contracts at once on each of their racks    payMultiplier    1.1 = +10 % pay from contracts
    --   billDiscount   0.1 = -10 % bills                                 upgradeDiscount  0.2 = upgrades cost 20 % less
    --   extraRacks / extraDevices  added to MaxRacks / MaxDevices
    -- Other addons can pick a tier with the hook NRACK.VipTier(ply) -> tier name.
    VIP = {
        { name = "VIP",  groups = { "vip", "donator" },                 contractSlots = 1, payMultiplier = 1.10, billDiscount = 0.10, upgradeDiscount = 0.15, extraRacks = 1, extraDevices = 10 },
        { name = "VIP+", groups = { "vip+", "vipplus", "superdonator" }, contractSlots = 2, payMultiplier = 1.25, billDiscount = 0.20, upgradeDiscount = 0.30, extraRacks = 2, extraDevices = 25 },
    },

    ------------------------------------------------------------------ Money
    BillInterval = 300,                             -- seconds between internet and power bills
    KWhPrice = 1000,                                -- $ per kWh of electricity
    PayMultiplier = 1,                              -- multiplies what contracts pay
    UptimeFailBelow = 0,                            -- a contract ends when its uptime falls this many % below its target
    BillGrace = true,                               -- no bills until a rack takes its first contract (new players do not lose money while learning)
    CompletionBonus = 10,                           -- minutes of pay a contract adds when it finishes on time (50-100%, more for better uptime)
    FailPenalty = 5,                                -- minutes of pay taken from uncollected when a contract fails or is cancelled
    SpikeChance = 0.001,                            -- chance per 5 s that a running contract asks for 2x bandwidth for 3-5 minutes (0 = never)
    SpikePayMultiplier = 3,                         -- pay rate during a spike the rack carries (paid as a bonus when it ends)
    WearRate = 1,                                   -- disk and power supply wear speed (1 = disks last ~8 h, supplies ~12 h of running; 0 = no wear)

    ------------------------------------------------------------------ Hacking
    HackCooldown = 900,                             -- seconds before the same rack can be attacked again
    NewRackProtection = 1200,                       -- seconds a newly placed rack cannot be attacked
    StealFraction = 0.3,                            -- share of uncollected money a hacker can steal (0.3 = 30%)
    OutageSeconds = 180,                            -- how long a hack-caused outage lasts
    HackJobs = false,                               -- job commands allowed to hack (list), or false = anyone with a server
    HackBaseTime = 30,                              -- seconds every attack takes at least
    HackDefenceTime = 600,                          -- extra seconds per defence point, divided by attack power
    MinerPayBase = 6,                               -- $ per minute a planted miner pays the hacker
    MinerPayPerDefence = 2,                         -- extra $ per minute per defence point of the victim
    ScanSeconds = 10,                               -- how long a malware scan takes

    ------------------------------------------------------------------ Outages
    OutageRate = 1,                                 -- scales every random fault (0 = no random outages)
    PowerCutChance = 0.0003,                        -- chance of a mains power cut per rack every 5 seconds
    PsuFaultChance = 0.00005,                       -- chance a single-supply server's power supply fails every 5 seconds

    ------------------------------------------------------------------ World
    SnapDistance = 16,                              -- how close (inches) a carried device must be to a rack slot to snap in
    PullKey = "G",                                  -- key players hold while looking at a mounted device to pull it out of the rack
    PullHoldTime = 0.35,                            -- seconds the pull key must be held (stops accidental pulls)
    LightDistance = 600,                            -- how far away port lights and device screens are drawn

    ------------------------------------------------------------------ Spawn menu
    SpawnMenu = true,                               -- list racks, devices and world items in the Q menu Entities and Weapons tabs
    SpawnMenuAdminOnly = true,                      -- only admins can spawn them from the Q menu (everyone else buys them in F4)
    FiberPoints = "both",                           -- where internet comes from: "buy" (players buy ISP wall ports), "map" (only fiber points admins place
                                                    -- with the fiber point tool, !nrack pointtool), or "both"
    WorkshopContent = "3857334687",                 -- Steam Workshop ID of the Neural Rack content pack (models and materials); "" sends them from this server instead.
                                                    -- Set it and players download the pack from the Workshop; leave "" to send
                                                    -- the files from this server instead (needs sv_downloadurl / FastDL to be quick)
    SaveRacks = true,
    RestoreTo = "inventory",                        -- where saved racks go when their owner rejoins: "inventory" (ItemStore; the spot may have been built on meanwhile) or "world" (back where they stood)                               -- keep players' racks when they leave or the server restarts; they come back when the owner rejoins
    AutosaveMinutes = 5,
    StowWithKey = false,                            -- ItemStore's crouch+E also picks racks (and mounted devices) up; off: only the app's Pick up button, so crouching at a low U never stows the rack                            -- also save every this many minutes, so a crash loses little (0 = only on leave/shutdown)
}

-- Drives the in-game editor. type: number | bool | string | jobs | groups | price
NRACK.ConfigSchema = {
    { key = "Job.name", type = "string", label = "Job name", category = "Job", restart = true },
    { key = "Job.command", type = "string", label = "Job chat command", help = "Without the slash.", category = "Job", restart = true },
    { key = "Job.model", type = "string", label = "Player model", category = "Job", restart = true },
    { key = "Job.salary", type = "number", label = "Salary", category = "Job", min = 0, max = 100000, restart = true },
    { key = "Job.max", type = "number", label = "Max players in the job", help = "0 = no limit.", category = "Job", min = 0, max = 128, restart = true },
    { key = "Job.description", type = "string", label = "Job description", category = "Job", restart = true },
    { key = "AllowedJobs", type = "jobs", label = "Jobs that can buy rack items", help = "Comma-separated job commands. Empty = every job.", category = "Job" },
    { key = "AdminSystem", type = "string", options = { "auto", "sam", "ulx", "cami", "groups" }, label = "Admin system", help = "auto, sam, ulx, cami or groups. Grant nrack_config and nrack_admin in your admin mod.", category = "Admin" },
    { key = "AdminGroups", type = "groups", label = "Groups that can edit this config", help = "Comma-separated user groups.", category = "Admin" },
    { key = "PriceMultiplier", type = "number", label = "Price multiplier", help = "Multiplies every price.", category = "Prices and limits", min = 0, max = 100 },
    { key = "MaxRacks", type = "number", label = "Racks per player", category = "Prices and limits", min = 0, max = 50 },
    { key = "MaxDevices", type = "number", label = "Devices per player", category = "Prices and limits", min = 0, max = 500 },
    { key = "BillInterval", type = "number", label = "Seconds between bills", category = "Money", min = 30, max = 3600 },
    { key = "KWhPrice", type = "number", label = "Electricity price per kWh", category = "Money", min = 0, max = 1000000 },
    { key = "PayMultiplier", type = "number", label = "Contract pay multiplier", category = "Money", min = 0, max = 100 },
    { key = "UptimeFailBelow", type = "number", label = "Uptime grace (%)", help = "A contract ends this far below its uptime target.", category = "Money", min = 0, max = 100 },
    { key = "BillGrace", type = "bool", label = "No bills before the first contract", category = "Money" },
    { key = "CompletionBonus", type = "number", label = "Completion bonus (minutes of pay)", category = "Money", min = 0, max = 600 },
    { key = "FailPenalty", type = "number", label = "Fail / cancel penalty (minutes of pay)", category = "Money", min = 0, max = 600 },
    { key = "SpikeChance", type = "number", label = "Demand spike chance per 5 s", help = "Per running contract; 0 turns spikes off.", category = "Money", min = 0, max = 1 },
    { key = "Damage", type = "bool", label = "Racks can be damaged and destroyed", category = "Health" },
    { key = "RackHealth", type = "number", label = "Rack health", category = "Health", min = 1, max = 100000 },
    { key = "DeviceHealth", type = "number", label = "Device health", category = "Health", min = 1, max = 100000 },
    { key = "WorldItemHealth", type = "number", label = "Wall port / antenna health", category = "Health", min = 1, max = 100000 },
    { key = "RepairCostPerHP", type = "number", label = "Repair cost per health point", category = "Health", min = 0, max = 10000 },
    { key = "DestroyReward", type = "number", label = "Reward for destroying someone else's item", help = "DarkRP money for the player who destroys it. 0 = none.", category = "Health", min = 0, max = 1000000 },
    { key = "UpgradesEnabled", type = "bool", label = "Rack upgrades", help = "Players buy upgrades on each rack's Upgrades page. Levels and prices: Upgrades in nrack_config.lua.", category = "Money" },
    { key = "UpgradePriceMultiplier", type = "number", label = "Upgrade price multiplier", category = "Money", min = 0, max = 100 },
    { key = "VipEnabled", type = "bool", label = "VIP perks", help = "Tiers and their perks: VIP in nrack_config.lua (by user group).", category = "Money" },
    { key = "SpikePayMultiplier", type = "number", label = "Pay rate during a spike", category = "Money", min = 1, max = 20 },
    { key = "WearRate", type = "number", label = "Part wear speed", help = "1 = disks last about 8 h of running, 0 = no wear.", category = "Money", min = 0, max = 20 },
    { key = "HackCooldown", type = "number", label = "Seconds between attacks on one rack", category = "Hacking", min = 0, max = 86400 },
    { key = "NewRackProtection", type = "number", label = "New rack protection (seconds)", category = "Hacking", min = 0, max = 86400 },
    { key = "StealFraction", type = "number", label = "Share a hacker can steal", help = "0.3 = 30% of uncollected money.", category = "Hacking", min = 0, max = 1 },
    { key = "OutageSeconds", type = "number", label = "Outage length (seconds)", category = "Hacking", min = 0, max = 3600 },
    { key = "HackBaseTime", type = "number", label = "Minimum attack time (s)", category = "Hacking", min = 5, max = 3600 },
    { key = "HackDefenceTime", type = "number", label = "Seconds per defence point", help = "Divided by the attacker's power.", category = "Hacking", min = 0, max = 36000 },
    { key = "MinerPayBase", type = "number", label = "Miner pay per minute", category = "Hacking", min = 0, max = 100000 },
    { key = "MinerPayPerDefence", type = "number", label = "Extra miner pay per defence point", category = "Hacking", min = 0, max = 100000 },
    { key = "ScanSeconds", type = "number", label = "Malware scan time (s)", category = "Hacking", min = 1, max = 600 },
    { key = "OutageRate", type = "number", label = "Random outage rate", help = "0 turns random faults off, 2 doubles them.", category = "Outages", min = 0, max = 20 },
    { key = "PowerCutChance", type = "number", label = "Power cut chance per 5 s", category = "Outages", min = 0, max = 1 },
    { key = "PsuFaultChance", type = "number", label = "Power supply fault chance per 5 s", category = "Outages", min = 0, max = 1 },
    { key = "PullKey", type = "string", label = "Pull-out key", help = "A letter or key name, e.g. G, R, MOUSE3.", category = "World" },
    { key = "PullHoldTime", type = "number", label = "Pull-out hold time (s)", category = "World", min = 0, max = 3 },
    { key = "SnapDistance", type = "number", label = "Snap distance (inches)", category = "World", min = 2, max = 64 },
    { key = "LightDistance", type = "number", label = "Light draw distance", category = "World", min = 100, max = 5000 },
    { key = "SpawnMenu", type = "bool", label = "Show items in the Q menu", help = "Entities and Weapons tabs, category Neural Rack.", category = "World", restart = true },
    { key = "SpawnMenuAdminOnly", type = "bool", label = "Q menu items are admin only", category = "World", restart = true },
    { key = "FiberPoints", type = "string", options = { "both", "buy", "map" }, label = "Internet access", help = "buy: players buy wall ports. map: only the fiber points admins place. both.", category = "World", restart = true },
    { key = "WorkshopContent", type = "string", label = "Workshop content pack ID", help = "Players download the models from this Workshop item. Empty: sent from the server.", category = "World", restart = true },
    { key = "RestoreTo", type = "string", options = { "inventory", "world" }, label = "Saved racks come back to", help = "inventory: the owner's ItemStore inventory, to place again (wall ports and antennas are refunded). world: where they stood. Without ItemStore always world.", category = "World" },
    { key = "SaveRacks", type = "bool", label = "Keep racks over restarts and when owners leave", help = "Saved racks come back when their owner rejoins.", category = "World" },
    { key = "StowWithKey", type = "bool", label = "Crouch+E picks racks up (ItemStore)", help = "Off: racks only go into the inventory with the Pick up button in the rack app (Settings page).", category = "World" },
    { key = "AutosaveMinutes", type = "number", label = "Autosave every (minutes)", help = "0 = only when a player leaves or the server shuts down.", category = "World", min = 0, max = 120 },
    { key = "Prices", type = "price", label = "Item prices", category = "Prices" },
}
