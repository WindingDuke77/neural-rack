![Neural Rack](docs/banner.png)

# Neural Rack

## Intro
Build real server racks in Garry's Mod: carry servers, switches and gateways into any rack unit, cable them up by hand,
pick broadband plans and host contracts for money. Throughput, power and reputation are real limits, outages happen,
and other players can hack you. Made for DarkRP, also runs in Sandbox.

## Features
- 🗄️ **Physical racks:** 12U, 24U and 42U racks. Carry devices in by hand and they snap into the U you aim at. Hold G to pull one out.
- 🔌 **Real cabling:** a cable tool with Cat5e, Cat6A, DAC and fibre, and 3D plugs in every port. Port and link lights show traffic.
- 🖥️ **Build your servers:** CPUs, RAM, GPUs, disks, network cards and power supplies in every chassis, each with real limits.
- 📈 **Throughput is a limit:** every port, cable, gateway and broadband line has a speed. The app tells you what holds a contract back.
- ⚡ **Power:** draw follows load. There are feeds of 10, 16 and 32 A, breakers, UPS runtime, a smart PDU with priorities, and power bills.
- 🌐 **Internet:** ISP wall ports, shared **fiber points** placed by admins, five broadband plans, a 5G antenna whose signal depends on the sky, and failover or load balancing.
- 💼 **Contracts:** web hosting, game servers, streaming, backups, rendering and AI training, each with an uptime target. Reputation tiers unlock more.
- ⬆️ **Upgrades:** buy more contract slots, better pay, more offers and cheaper bills for each rack.
- 💎 **VIP perks:** extra slots, pay, discounts and limits by user group, all in the config.
- 🔁 **Broadcast loops:** cable a switch into itself and the network storms. Spanning Tree on managed switches blocks the loop.
- 🕵️ **Hacking:** attack another rack from a server with spare CPU, then steal, cause an outage or install a miner. Victims get an alert and can block.
- 💥 **Health and destruction:** racks and hardware can be shot and blown up. Hits land on the device in that U, damaged gear sparks, and destroyed racks drop their devices. Repairs cost money, and you can give a reward for destroying someone else's item.
- 🔊 **Sounds:** server-room hum that follows the load, alarms for storms, attacks and UPS, breaker clunks, sparks, explosions, and chimes for contracts and collecting.
- 💾 **Racks survive:** racks are kept when the owner leaves or the server restarts, and come back when they rejoin. ItemStore pickup is supported.
- 🧰 **Admin tools:** in-game config editor, `!nrack` commands, a fiber point placing tool, and a demo street with bot players.
- 🛡️ **Admin mods:** SAM, ULX and any CAMI admin mod, through the `nrack_config` and `nrack_admin` permissions.

---

# Installation / Config

## How to Install
1. 🗄️ Download the zip, or clone this repo.
2. 📁 Drop the `neural-rack` folder into `garrysmod/addons`.
3. 🎨 Add the **[Neural Rack - Content](https://steamcommunity.com/sharedfiles/filedetails/?id=3857334687)** Workshop item (`3857334687`) to your server's collection.
4. 🔢 `WorkshopContent` already points at that item, so players download the models from the Workshop. Set it to `""` to send them from your server instead.
   If you leave it empty, the server sends the files itself, which needs FastDL to be quick.
5. 🔄 Restart the server.

The Lua runs from this folder on your server, and the Workshop item only carries the models, materials and icons.

## How to Config
1. ➡️ Go to `garrysmod/addons/neural-rack/lua/nrack`
2. 📂 Open `nrack_config.lua`. Every setting has a comment.
3. 🎮 Or type `!nrack config` in game, as an admin with the `nrack_config` permission. Most settings apply at once.

**Upgrades** and **VIP tiers** are tables in `nrack_config.lua`:

```lua
Upgrades = {
    slots = { name = "Extra contract slots", desc = "+1 contract at once", max = 5, per = 1, prices = { 5000, 12000, 25000, 50000, 100000 } },
    -- pay, offers, bills ...
},
VIP = {
    { name = "VIP",  groups = { "vip", "donator" }, contractSlots = 1, payMultiplier = 1.10, billDiscount = 0.10, upgradeDiscount = 0.15, extraRacks = 1, extraDevices = 10 },
    { name = "VIP+", groups = { "vip+", "superdonator" }, contractSlots = 2, payMultiplier = 1.25, billDiscount = 0.20, upgradeDiscount = 0.30, extraRacks = 2, extraDevices = 25 },
},
```

**Health** (`Damage`, `RackHealth`, `DeviceHealth`, `WorldItemHealth`, `RepairCostPerHP`, `DestroyReward`) is on the **Health** tab of `!nrack config`. Admin fiber points cannot be destroyed.

**Saved racks** (`SaveRacks`, `RestoreTo`, `AutosaveMinutes`): racks are saved when their owner leaves and when the server stops. With `RestoreTo = "inventory"` (the default) they come back in the owner's ItemStore inventory, because the spot may have been built on meanwhile; `"world"` puts them back where they stood. `StowWithKey = true` lets ItemStore's crouch+E pick racks up; by default only the **Pick up** button on the rack app's Settings page does.

**Internet access** (`FiberPoints`) sets where players get their internet:

| Value | Where internet comes from |
|---|---|
| `"buy"` | Players buy ISP wall ports in F4. |
| `"map"` | Only the fiber points admins place, so wall ports are not for sale. |
| `"both"` | Both. This is the default. |

## Commands
Type them in chat as `!nrack <command>`, or in the console as `nrack <command>`.

| Command | Who | Does |
|---|---|---|
| `help` | everyone | Lists the commands you can use. |
| `info` | everyone | Shows what the rack or device you look at is doing. |
| `name <name>` | owner | Renames the rack or device you look at. |
| `unplug` | owner | Unplugs every cable from the device you look at. |
| `mine` | everyone | Lists your racks and loose devices. |
| `block` | everyone | Blocks the attack on your rack (F6 does the same). |
| `cleanup [all]` | owner / admin | Removes your items; with `all`, an admin removes everyone's. |
| `config` | `nrack_config` | Opens the config editor (`!rackconfig` also works). |
| `pointtool` | `nrack_config` | Gives you the fiber point tool. |
| `items`, `give <item> [n]` | admin | Spawns items. Parts go into the storage of the rack you look at. |
| `demo [multi]` | admin | Spawns a cabled rack. `multi` builds a test street with bot owners. |
| `showcase [clear]` | admin | Lays out every model in a row, to look at them. |

## How to Play
1. 💼 Take the **Network Engineer** job. Buy a rack, a gateway, a switch and a server in F4.
2. 📦 Carry each device to the rack and let go where you want it. **E** opens the rack app.
3. 🔌 Buy the cable tool. Plug the internet (a wall port, fiber point or 5G antenna) into the gateway's WAN port, then gateway → switch → server.
4. 🧩 Fit a CPU and a power supply on the **Servers** page, then accept a contract on **Contracts**.
5. 💰 Collect the money, then grow: better plans, more servers, upgrades and reputation.

## For Developers
Hooks you can use:

| Hook | Arguments | When |
|---|---|---|
| `NRACK.ContractEnded` | rack, contract, reason | A contract ends: `done`, `uptime`, `cancelled` or `stowed`. |
| `NRACK.Billed` | rack, bills | Every billing interval. |
| `NRACK.RackChanged` | rack | Devices, parts or cables in a rack change. |
| `NRACK.CableChanged` | cable, plugged | A cable is plugged in or pulled. |
| `NRACK.DeviceMounted` | device, rack, u | A device is mounted in a rack. |
| `NRACK.OpenRack` | ply, rack | A player opens a rack's app. |
| `NRACK.VipTier` | ply → tier name | Return a VIP tier name to give perks from your own system. |

Models and textures are generated by `tools/build_models.py`, which needs Python, Pillow and the Garry's Mod
`studiomdl`/`vtex`. `tools/build_content.py` packs the Workshop content `.gma`.

## 🛠️ Any issue, feel free to create an issue

---

# Preview

| | |
|---|---|
| ![Topology](docs/screenshots/topology.jpg) | ![Upgrades](docs/screenshots/upgrades.jpg) |
| ![Internet failover](docs/screenshots/internet-failover.jpg) | ![Server builder](docs/screenshots/server-builder.jpg) |
| ![Pentest](docs/screenshots/pentest.jpg) | ![Fiber point](docs/screenshots/fiber-point.jpg) |

# Workshop
**[Neural Rack - Content](https://steamcommunity.com/sharedfiles/filedetails/?id=3857334687)** (models and materials), Workshop ID `3857334687`.
