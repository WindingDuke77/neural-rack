# Draft core API (contract between app.js and the page files)

Load order in index.html: kit.js → app.js (core) → pages-*.js → hud.js → boot (in app.js, on DOMContentLoaded).
Everything is a plain global. No modules, no build step. Each page file only adds to `PAGES` and `A`, and may call `addCSS()`.

## Registering a page
```js
PAGES.ports = {
  title: 'Ports', icon: 'ports',       // icon key from kit.js ICONS
  fit: false,                          // true = page fills height, no page scroll (use .grow / .scroll inside)
  render() { return '<div class="panel">…</div>' },   // returns HTML string for the .page element
  mount(root) {},                      // optional: after insert + layout; draw px-based SVG here (sizes are final)
}
Object.assign(A, { myAction(arg, el, ev) { …; render() } })   // click: data-act="myAction" data-arg="…"
// change events: data-change="myAction" calls A.myAction(value, el)
addCSS(`.myclass{…}`)                  // page-only CSS; use only kit tokens (var(--panel) etc.), rem for sizes
```
Nav order (already in core): overview, rack, servers, ports, topology, internet, power, contracts, security, pentest, shop, settings (settings sits at the bottom).
`A.nav(page)` switches page. To jump with a selection: set `S.sel.portDev = 'nas'` then `A.nav('ports')`.

## Globals the core provides
- `S` state (below), `R` = result of the latest `sim()` (recomputed on every `render()`).
- `render()` full re-render (keeps page scroll + focus). `toast(kind, title, body)` → UI.toast. `confirmBox({title, body, ok, okKind:'danger'|'primary', onOk})` modal.
- `dev(id)` device or external by id. `name(d)`. `def(d)` = DEFS[d.def]. `ports(d)` → `[{i, kind:'wan'|'lan', speed, conn:'rj45'|'sfp'}]` (i is 1-based, NIC ports appended after built-in). `plabel(d, p)` → 'WAN 1' / '7' / 'Line'.
- `cableAt(devId, portI)` → cable or undefined. `fits(defKey, bottomU, ignoreId)` → bool.
- `capacity(d)` → `{cpu, ram, gpu, disk}` (cores, GB, GPU power, TB). `usedBy(d)` same shape from contracts. `fullW(d, parts?)`, `psuW(d, parts?, mode?)`, `drawW(d)`, `cpuLoad(d)`, `running(d)`, `startProblem(d)` → '' or reason text.
- `neckText(linkKey)` → plain words like "Switch 24 ↔ nas-01 (1 cable, 1 Gbps)".
- `income()` → paid $/min now. `bills()` → `{internet, power}` $/hour.
- `face(d, x, y, k, o)` → SVG string of a device front in px; k = px per inch, width 19k, height u·1.75k.
  `o.ports = true` makes ports clickable (`data-act="selPort" data-arg=i`), `o.selPort = i` outlines one.
- `portBoxes(d)` → `[{p, x, y, w, h}]` in inches relative to the face origin.
- `fmt.money(n)`, `fmt.mbps(n)` ('870 Mbps', '2.5 Gbps'), `fmt.w(n)` ('950 W', '1.83 kW'), `fmt.pct(f)`, `fmt.mins(m)`.
- `sum(arr, fn)`, `esc`, `UI.*` and `Chart` from kit.js, `Screen.s` = current UI scale (1 at 1080p).

## Catalogue (constants)
- `PARTS[type].items[key] = [name, value, watts, price]`; `P(type, key)` → `{name, v, w, price}`. Types: cpu (cores), ram (GB), gpu (GPU power), disk (TB), nic (port speed Mbps, 2 ports), psu (W).
- `DEFS[key] = {name, kind, u, w, price, spec, ports:[[kind, speed, count]], slots?:{cpu,ram,gpu,disk,nic,psu}, route?:[full, withScan], wh?, ext?}`.
  kinds: gateway switch firewall server nas ups battery pdu patch display blank wall antenna. Shop groups: `SHOP_GROUPS = [[label, [defKeys]]]`.
- `CABLES[key] = {name, max, conn, price, short?}`: cat5e 1000 rj45, cat6a 10000 rj45, dac 25000 sfp (inside one rack only), fibre 25000 sfp.
- `PLANS[key] = {name, down, up, bill, fault, wireless?}`: copper cable fibre leased g5. bill is $ per 5 minutes.
- `FEEDS = {10:[2300, 0], 16:[3680, 8000], 32:[7360, 20000]}` (watts, upgrade price). `KWH` = $ per kWh.

## State `S` (fields pages may read and change)
```
S.devs = [{id, def, u /*bottom U*/, name?, parts?:{cpu:[k],ram:[k],gpu:[k],disk:[k],nic:[k],psu:[k]}, psuMode?:'combined'|'redundant', prio?:'high'|'normal'|'low'}]
S.ext  = [{id:'wall', def:'wall'}, {id:'ant', def:'ant'}]          // WAN sources, not in the rack
S.cables = [{a:[devId, portI], b:[devId, portI], type}]            // sim adds c.cap and c.k (link key)
S.contracts = [{id, who, type, server, cores, ram, gu, tb, up, nas, pay /*$ per min*/, target, uptime, left /*min*/}]
           // sim adds c.state 'ok'|'slow'|'offline' and c.flows [{need, got, to:'net'|'nas', path, neck /*link key or null*/}]
S.offers = same shape without server/uptime, plus lockRep? (reputation needed), len (min)
S.rep (0-5), S.wallet, S.uncollected, S.feed (10|16|32), S.breaker, S.wanMode ('failover'|'balance'),
S.plans = {wall:'fibre', ant:'g5'}, S.wanDown = {wall:false}, S.signal (0-1), S.scan (threat scanning bool),
S.miner (bool), S.minerOn ('edge'), S.minerFound, S.firmware = {devId: {ver, latest, age /*days*/}},
S.log = [{t:'23:41', kind:'good'|'warn'|'bad', text}], S.spare = {type:{key:count}}, S.inv = [{id, def}],
S.miners = [{rack, owner, server, pay, since}], S.restarting = {devId:true},
S.sel = {dev, server, portDev, port, contract}, S.tab = {} (free for pages), S.settings = {}
```
## Result `R` from sim()
```
R.links[k] = {k, a, b, cap, load /*demand*/, used /*carried*/, n /*cables*/}; R.links.net = gateway→internet (cap = min(active WAN upload, gateway route limit))
R.wans = [{e, n, plan, c /*cable*/, gwPort, up, down, ok, used}]  R.active = active wans  R.netCap  R.route
R.gw, R.nas (devices or undefined)  R.flows  R.pw = [{d, now, full}]  R.total (W)  R.feedW  R.ups (Wh)
```
## Rules for page code
- Use kit components (`UI.table`, `UI.meter`, `UI.btn`, `UI.seg`, `UI.tabs`, `UI.toggle`, `UI.stat`, `UI.kv`, `UI.alert`, `UI.status`, `UI.chart`) before writing new markup.
- Sizes in rem (1rem = 10 design px at 1080p). Text never below `var(--f-tiny)`. Buttons never wrap.
- Every page must work from 114rem to 152rem content width and 79rem height without sideways scroll.
- Problems are said in words, colour only supports them. Thresholds: `UI.level(fraction)` (80% warn, 98% bad).
- Must work in both themes; colours only from tokens.
