# Neural Rack: build spec (contract between the parts)

Source of truth for data: `design/app.js` (PARTS, DEFS, CABLES, PLANS, FEEDS, KWH, `portBoxes`). Lua and the model tools copy it exactly.
Addon root: `masterFolder/neural-rack/` (linked into `servers/claude-test/garrysmod/addons/neural-rack`). Global table: `NRACK`.

## Gameplay decisions
- **Physical first.** Devices are real props: buy one, carry it (hands, gravity gun or physgun), hold it in front of a rack opening and let go: it snaps into the nearest free U. Press E on a mounted device to slide it out into your hands. Cables are plugged by hand with the cable tool on the real ports. Status shows on the hardware (power LED, port link LEDs, small screens). Fitting parts inside servers stays in the menu.
- **One default DarkRP job**, "Network Engineer", is the only job that can buy the items (configurable: any job list, or everyone).
- **Easy config** in one commented file, plus an **in-game config editor** for admins that saves overrides to `data/nrack/config.json`.

## Files
```
lua/autorun/nrack_autorun.lua       loads lua/nrack/ in a fixed order (see the comment at its top)
lua/nrack/nrack_config.lua                the settings file server owners edit, every line commented
lua/nrack/shared/                   runs on server and client
    catalogue.lua                   parts, devices, cables, plans, feeds, rack sizes, prices (from design/app.js)
    geometry.lua                    sizes in this spec, PortBoxes, CanTouch, model precache
    simulation.lua                  engine-free port of app.js sim(): bandwidth, power, contract state
    config_sync.lua                 GetConfig, overrides, net message nrack_config
    cables.lua                      port lookup, port positions, cable rules
    darkrp.lua                      Network Engineer job and F4 items
    spawnmenu.lua                   Q menu Entities entries
lua/nrack/server/
    config_storage.lua              data/nrack/config.json, permission checks, !rackconfig
    cables.lua                      cable list, plug/unplug, sync to clients
    resources.lua                   sends models and materials to players
lua/nrack/client/
    cables.lua                      draws hanging cables
    config_editor.lua               in-game config window
    uiparts/                        bundled copy of the Neural UI Kit (global NRUI)
lua/nrack/tests/                    sim_test.lua (self-test), spawn_demo.lua (dev spawner); never auto-loaded
lua/entities/nrack_rack, nrack_device, nrack_wallport, nrack_antenna     (GMod requires this location)
lua/weapons/nrack_cabletool.lua
tools/build_models.py  models/nrack/  materials/nrack/  modelsrc/ (build scratch, keep out of uploads)
```

## Units and orientation (Source: 1 unit = 1 inch, +X forward, +Y left, +Z up)
- `NRACK.U = 1.75`. Rack device width 19 (front panel incl. ears), body width 17.2, **device depth 22**.
- **Device model** origin = bottom centre of the front face. Front face is the plane x = 0, facing +X. Front panel: x -0.25..0, y -9.5..9.5, z 0.02..h-0.02 (h = u·1.75). Body: x -22..-0.25, y -8.6..8.6, z 0.1..h-0.1.
  Models: `models/nrack/dev_1u.mdl`, `dev_2u.mdl`, `dev_4u.mdl`. Two materials: one whose name contains `front` (only the +X face of the panel) and `body` (everything else). Lua swaps the front per device with `SetSubMaterial(index, "nrack/fronts/<defKey>")`, finding the index by searching `GetMaterials()` for "front".
- **Front texture mapping:** u = 0 at y = -9.5 … u = 1 at y = +9.5 (the viewer's left to right; viewer stands at +X looking -X, their right is +Y). v = 0 at top (z = h). Face coordinates used everywhere: `fx` inches from the left edge, `fy` inches down from the top.
  World point of face coords: `dev:LocalToWorld(Vector(0.03, fx - 9.5, h - fy))`.
- **Front textures** `materials/nrack/fronts/<defKey>.vtf/.vmt` for every DEFS key with `u` (not wall/ant). Sizes: 1U 1024×128, 2U 1024×256, 4U 1024×512 (non-square texels are fine). Content = the faceplate from `face()` in app.js **without** dynamic lights: body colour, port holes (from `portBoxes`), drive bays (empty bays, no disks), vents, LCD windows dark, power-LED socket dark, a small model name in the top-left corner. Built-in ports only (NIC ports are drawn by Lua).
- **Rack models** `models/nrack/rack_12u.mdl`, `rack_24u.mdl`, `rack_42u.mdl`. Origin = floor, centred left/right, at the front mounting plane (x = 0). Outer: y -12..12, x -37.5..1.5 (600 × 1000 mm), height `NRACK.RackBase + U·1.75 + 3` with `NRACK.RackBase = 4` (42U = 80.5 in, about 2045 mm).
  Parts: plinth with casters z 0..4, roof with a brushed cable entry, side panels y ±(11.3..11.9), perforated back panel, four chamfered corner posts, grounding bar. **Front rails at y ±(8.875..10.25)**, x -0.4..0: a 17.75 in opening (EIA-310), hole centres at ±9.156, so the 19 in device ears overlap the rails and cover the holes; U numbers sit on the outer edge of each rail (textures `rails_<n>u_l` / `rails_<n>u_r`). Rear rails at x -24.4..-24. Bodygroup `door`: 0 = open front (default), 1 = perforated door. Collision: concave, from boxes (plinth, roof, two sides, back) so props can go in from the front.
  U n (1 = bottom) occupies rack-local z from `4 + (n-1)·1.75` to `4 + n·1.75`. A device mounted with bottom U n sits at rack-local `Vector(0.3, 0, 4 + (n-1)*1.75)`, same angles as the rack.
- **ISP wall port** `models/nrack/wallport.mdl`: box 6 wide × 8 tall × 2 deep, origin = centre of its back (the wall side), front faces +X. One SFP port on its front; attachment `port1` at the port mouth.
- **5G antenna** `models/nrack/antenna_5g.mdl`: weighted floor base + 60-unit pole + flat panel antenna on top, origin = floor centre. Attachment `port1` at the RJ45 socket on the base.
- Model budget: under 1,500 triangles each, one lightmapped-generic VMT per material, `$surfaceprop metal`. Phys mass: device 1U 12, 2U 20, 4U 35, rack 200, wallport 3, antenna 25.

## Config shape (lua/nrack/nrack_config.lua)
`NRACK.Config` = plain values only (numbers, strings, booleans, tables of those), every line commented. Must include:
`Job` (create default job: name, command, colour, model, salary, max, description), `AllowedJobs` (list of job commands, or `false` = everyone),
`AdminGroups` (who can open the in-game config, default {"superadmin"}), `PriceMultiplier`, `Prices` (per DEFS key and part key, nil = catalogue price),
`MaxRacks`, `MaxDevices`, `BillInterval` (300), `KWhPrice`, `PayMultiplier`, `UptimeFailBelow`, hacking limits (`HackCooldown`, `NewRackProtection`, `StealFraction` 0.3, `OutageSeconds` 180),
`SnapDistance` (how close a held device must be to snap), `LightDistance` (LED/screen draw distance).
`NRACK.ConfigSchema` = ordered list of `{key, type = "number"|"bool"|"string"|"jobs"|"groups"|"price", label, help, category, min, max}` driving the in-game editor.
`NRACK.GetConfig(key)` reads override → default. Overrides live in `data/nrack/config.json`, are sent to clients on join and on change (net message `nrack_config`), and editing needs `NRACK.CanConfigure(ply)` (AdminGroups, or SAM permission `nrack_config`).
Open the editor with chat `!rackconfig` or console `nrack_config`.

## DarkRP (lua/nrack/shared/darkrp.lua)
Inside `hook.Add("loadCustomDarkRPItems", ...)`: create the job from `Config.Job` when `Config.Job.enabled`, category "Neural Rack" for entities, one F4 entity per rack size (`nrack_rack` with `size`), per DEFS device (`nrack_device` with `defKey`), wall port, antenna, and the cable tool as a weapon. Prices = catalogue × multiplier (or `Prices` override). `allowed` = the job team(s) from `AllowedJobs`. Use DarkRP's `spawn = function(ply, tr, tblEnt)` to create our entity and set its def/size before Spawn.

## Entity API (core)
- `nrack_device`: `NW String "def"`, `Entity "Rack"`, `Int "U"` (0 = loose). Server: `ENT:MountTo(rack, u)`, `ENT:Unmount(ply)`. Holds `ent.parts`, `ent.psuMode` (server Lua table).
- `nrack_rack`: `Int "Size"`. Server: `rack:FreeAt(defKey, u, ignore)`, `rack:Devices()`, `rack:Snap(dev)` picks nearest free U to the device height.
- Simulation reads racks through `NRACK.Snapshot(rack)` → the same plain tables as app.js `S.devs`/`S.cables` (ids are entity indexes as strings), so `shared/simulation.lua` stays engine-free.
