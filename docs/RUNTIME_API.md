# Runtime contract (server state ↔ client app ↔ world visuals)

Read SPEC.md first. Lua lives in `lua/nrack/` (loader `lua/autorun/nrack_autorun.lua`: `nrack_config.lua`, then `shared/`, `server/`, `client/`; files not in LOAD_FIRST load alphabetically, sub-folders included — so new files need no loader change).
The draft UI in `design/` (index.html + pages-*.js + app.js) is the visual and behavioural reference for every page. Same wording, same numbers.

## 1. Per-rack state (server, owner: runtime agent) — `server/runtime.lua`, `server/economy.lua`, `server/actions.lua`
- `rack.nr` = persistent rack data: `{ contracts = {}, offers = {}, rep = 0, uncollected = 0, plans = { [extEntIndex] = planKey }, wanMode = "failover", scan = true, feed = 10, breaker = false, over = 0, wanDown = {}, prio = {}, firmware = {}, log = {}, miner = nil, minerOn = nil, restarting = {}, spare = {}, hist = { up = {}, nas = {}, pw = {} } }`.
  Created on first tick. `NRACK.RackData(rack)` returns it.
- `NRACK.Snapshot(rack)` → state table shaped like design/app.js `S` for that rack: `devs` (mounted devices, `id = tostring(ent:EntIndex())`, `def`, `u`, `name`, `parts`, `psuMode`, `prio`), `ext` (wall ports / antennas cabled to this rack's devices, id = EntIndex string, def "wall"/"ant"), `cables` (from NRACK.CableList touching this rack, `{a={id,port}, b={id,port}, type}`), plus every rack.nr field the sim reads.
- Tick every `NRACK.TICK = 5` s per rack: `R = NRACK.Sim(snapshot)`; store `rack.nrR`; set `dev:SetPowered(running)`; pay `income()*TICK/60*PayMultiplier` into `nr.uncollected`; uptime drift (ok +, slow/offline −); contract time left; end contracts below target − UptimeFailBelow (rep −1); every `BillInterval` charge owner (DarkRP `addMoney(-x)`, never below 0: unpaid internet bill → that WAN goes down until paid, unpaid power → breaker); breaker trips after 10 s over `feedW`; offers refresh (3–6 random offers, scaled by rep, `lockRep` on big ones); history arrays (31 points) for charts.
- Hooks fired: `NRACK.Tick(rack, nr, R)`, `NRACK.ContractEnded(rack, c, reason)`, `NRACK.Billed(rack, amounts)`.

## 2. Network messages
- `nrack_open` (S→C): rack entity. Sent on `hook NRACK.OpenRack(ply, rack)` (rack Use) after the first state.
- `nrack_state` (S→C): `net.WriteEntity(rack)` + `util.Compress(util.TableToJSON(payload))` with length. Payload `{ S = clientSafeSnapshot, R = summary, nr = { uncollected, rep, offers, log, hist, wanMode, scan, feed, breaker, plans, prio, firmware, spare, miners? } }`. R summary: `links[k] = {a,b,cap,used,load,n}`, `flows` per contract id `{ {need,got,to,neck} }`, `wans`, `active`, `netCap`, `route`, `pw = { [id] = {now, full} }`, `total`, `feedW`, `ups`, contract `state`s. Sent every tick to subscribers (players with the app open: subscribe on open, unsubscribe via action `close` or distance > 400).
  Client stores `NRACK.ClientState[rackEntIndex] = payload` and runs `hook NRACK.StateUpdated(rack, payload)`.
- `nrack_leds` (S→C, broadcast to players within LightDistance of the rack, every tick): `rack`, then per cable `{ portEntA, portA, portEntB, portB, level }` with level 0 idle, 1 ok, 2 warn ≥80 %, 3 full ≥98 %, plus per-device `{ ent, powered, cpuLoad }`. Client keeps `NRACK.Leds[entIndex][port] = level`, `NRACK.DevLoad[entIndex]`.
- `nrack_action` (C→S): `net.WriteEntity(rack)`, `net.WriteString(name)`, `net.WriteTable(args)`. Client helper `NRACK.SendAction(rack, name, args)`.
  Server: `NRACK.Actions[name] = function(ply, rack, nr, args) return ok, message end`. Framework (runtime agent) checks: rack valid, `NRACK.CanTouch(ply, rack)` (except actions flagged `public = true`), distance ≤ 400, max 10 actions/s per player, args is a table. Reply `nrack_toast` (S→C: kind, title, body) and resend state.
  Actions owned by runtime agent: `close, collect, acceptOffer{offer, server}, cancelContract{id}, moveContract{id, server}, setPlan{ext, plan}, setWanMode{mode}, setScan{on}, setFeed{amps}, resetBreaker, setPrio{dev, level}, rename{name}, applyBuild{dev, parts, psuMode}` (charges missing parts, removed parts → `nr.spare`), `buyPart{type, key}`, `patch{a, ap, b, bp, type}` (→ NRACK.Connect, charges cable), `unplug{ent, port}`, `simulateOutage{ext, down}`, `firmwareUpdate{dev}`.
  Actions owned by trouble agent: `scan`, `removeMiner`, `attack{target, from}`, `block`, `attackOutcome{choice}`.

## 3. Client app (owner: shell agent) — `client/app/shell.lua`, `client/uiparts/*`
- Opens on `nrack_open`. `NRACK.App.RegisterPage(id, { title, icon, order, build = function(parent, ctx) end })`. `ctx = { rack, S, R, nr, send = function(name, args) end, refresh = function() end, kit = NRUI, S = NRUI.S }`. On `NRACK.StateUpdated` the shell rebuilds the current page (keep scroll + selection in `ctx.page` table that persists per page).
- Nav order: overview 10, rack 20, servers 30, ports 40, topology 50, internet 60, power 70, contracts 80, security 90, pentest 100, settings 200 (bottom). No shop page: items are bought in F4; the app links there (`DarkRP.openF4Menu()`).
- Scaling: `NRUI.S(px)` = px × clamp(min(ScrW/1920, ScrH/1080), 0.8, 3) × user setting (`nrack_ui_scale` client convar 80–130). Fonts rebuilt on `OnScreenSizeChanged` and scale change. Window `min(ScrW*0.94, S(1720)) × min(ScrH*0.93, S(980))`, nav collapses to icons when the window is under S(1360) wide.
- Theme: `unifi` dark/light palettes from design/kit.css tokens (same hex values), accent choice, Roboto. Stored in client convars `nrack_ui_theme`, `nrack_ui_accent`.
- New components in `client/uiparts/components.lua` (shell agent implements, page agents only call). All take `(parent, opts)` and return the panel, support `opts.dock/margin/tall/wide` like the kit's `applyCommon`:
  `NRUI.StatStrip{items={{value, label, level}}}` · `NRUI.Table{columns={{label, field|fn, align, width}}, rows, onSelect(row), selectedKey, key(row)}` · `NRUI.Meter{value, max, label}` (level colours at 80/98 %) · `NRUI.LineChart{series={{name, color, data}}, max, fmt, limit, limitLabel, span}` (hover crosshair + tooltip) · `NRUI.Legend{items}` · `NRUI.Segmented{options={{value,label}}, value, onChange}` · `NRUI.Tabs{options, value, onChange}` · `NRUI.Toggle{value, onChange}` · `NRUI.Slider{min, max, value, onChange}` · `NRUI.Alert{kind, title, body, action={text, onClick}}` · `NRUI.Status{kind, text}` · `NRUI.KV{rows={{k, v}}}` · `NRUI.Empty{title, body}` · `NRUI.SectionPanel{title, right=fn(panel)}` (the `.panel` + `.phead`) · `NRUI.Faceplate{dev (entity or snapshot dev), ports=true, selPort, onPort(i)}` (draws the baked front material `nrack/fronts/<def>` + port overlays) · `NRUI.Confirm` / `NRUI.Toast` already exist.
  Level colours: `NRUI.LevelColor(fraction)`.

## 4. Pages (owners)
- shell agent: overview (dashboard), rack (elevation drawn from S.devs with the front materials; click selects; buttons Edit parts / Ports / Remove-to-floor; "How to install" hint), servers (builder exactly like design pages-build.js, sends applyBuild), settings (theme, accent, scale, rename rack).
- network pages agent: ports (patch screen = backup to the cable tool; sends patch/unplug), topology, internet, power, contracts.
- trouble agent: security, pentest.

## 5. World visuals (owner: visuals agent) — entity `cl_init.lua` files, `client/world.lua`
Port LEDs coloured from `NRACK.Leds` (green ok, amber warn, red full, dim when unpowered), activity blink by load; power LED; status display device shows rack income/min and paying contracts from `NRACK.ClientState` or a small `nrack_leds` extra; UPS LCD shows runtime; gateway small screen shows WAN status; rack name plate on top; device hover card (already in rack cl_init) gets live info. Everything distance-culled by LightDistance, no per-frame allocations.

## Rules for every agent
- Only edit files you own (listed in your brief). Need something from another owner? Write it in your final reply instead.
- No `net.Receive` without validation. Never trust client args (types, ranges, ownership, distance).
- Do NOT restart srcds, change map, or disconnect the user's game: the user is playing on claude-test right now. Check Lua compiles with gmod-mcp `lua_exec` in the client realm (`CompileString(src, name, false)`), and test pure logic in the client realm with standalone files. The lead integrates and restarts the server at the end.
- Comments only for why. Words, not just colours, for problems.
