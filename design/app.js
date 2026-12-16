'use strict'
// Core of the draft: catalogue, sample rack, simulation prototype (becomes sh_sim.lua), app shell, rack and dashboard pages.
const sum = (a, f = x => x) => a.reduce((t, x) => t + f(x), 0)
const fmt = {
  money: n => (n < 0 ? '-$' : '$') + Math.round(Math.abs(n)).toLocaleString('en-US'),
  mbps: n => n >= 1000 ? +(n / 1000).toFixed(n % 1000 ? 1 : 0) + ' Gbps' : Math.round(n) + ' Mbps',
  w: n => n >= 1000 ? (n / 1000).toFixed(2) + ' kW' : Math.round(n) + ' W',
  pct: f => Math.round(f * 100) + '%',
  mins: m => m >= 60 ? Math.floor(m / 60) + ' h ' + Math.round(m % 60) + ' min' : Math.round(m) + ' min',
}
const PAGES = {}, A = {}
const addCSS = css => document.head.insertAdjacentHTML('beforeend', `<style>${css}</style>`)

/* ===== catalogue (sh_parts.lua / sh_devices.lua / sh_config.lua) ===== */
const PARTS = {
  cpu: { label: 'CPU', unit: 'cores', items: { c4: ['4-core CPU', 4, 65, 800], c16: ['16-core CPU', 16, 150, 3200], c32: ['32-core CPU', 32, 225, 7500], c64: ['64-core CPU', 64, 360, 16000] } },
  ram: { label: 'Memory', unit: 'GB', items: { r16: ['16 GB stick', 16, 5, 300], r64: ['64 GB stick', 64, 8, 1100], r128: ['128 GB stick', 128, 10, 2400] } },
  gpu: { label: 'GPU', unit: 'GPU power', items: { g1: ['Entry GPU', 1, 75, 2500], g2: ['Render GPU', 4, 250, 9000], g3: ['AI GPU', 12, 700, 30000] } },
  disk: { label: 'Disk', unit: 'TB', items: { hdd8: ['8 TB hard disk', 8, 8, 400], ssd2: ['2 TB SSD', 2, 4, 600], nvme8: ['8 TB NVMe', 8, 12, 2200] } },
  nic: { label: 'Network card', unit: 'port speed', items: { n25: ['2× 2.5G card', 2500, 6, 500], n10: ['2× 10G card', 10000, 12, 1400], n25g: ['2× 25G card', 25000, 20, 3500] } },
  psu: { label: 'Power supply', unit: 'W', items: { p500: ['500 W supply', 500, 0, 300], p1000: ['1000 W supply', 1000, 0, 700], p2000: ['2000 W supply', 2000, 0, 1800] } },
}
const P = (t, k) => { const [name, v, w, price] = PARTS[t].items[k]; return { name, v, w, price } }
const DEFS = {
  gw_lite: { name: 'Gateway Lite', kind: 'gateway', stp: true, u: 1, w: 15, price: 2000, route: [1000, 500], ports: [['wan', 1000, 2], ['lan', 1000, 4]], spec: '2× 1G WAN, 4× 1G' },
  gw_plus: { name: 'Gateway Plus', kind: 'gateway', stp: true, u: 1, w: 25, price: 5000, route: [5000, 2500], ports: [['wan', 2500, 2], ['lan', 2500, 8]], spec: '2× 2.5G WAN, 8× 2.5G' },
  gw_pro: { name: 'Gateway Pro', kind: 'gateway', stp: true, u: 1, w: 40, price: 9000, route: [10000, 5000], wanPorts: 4, ports: [['wan', 10000, 1], ['wan', 2500, 1], ['lan', 1000, 8], ['lan', 10000, 2]], spec: '10G + 2.5G WAN, 8× 1G, 2× 10G' },
  gw_ent: { name: 'Gateway Enterprise', kind: 'gateway', stp: true, u: 2, w: 120, price: 28000, route: [25000, 12000], wanPorts: 4, ports: [['wan', 25000, 2], ['lan', 25000, 4]], spec: '2× 25G WAN, 4× 25G' },
  gw_core: { name: 'Core Router', kind: 'gateway', stp: true, u: 2, w: 200, price: 60000, route: [50000, 25000], wanPorts: 6, ports: [['wan', 25000, 2], ['lan', 25000, 6], ['lan', 10000, 8]], spec: '2× 25G WAN, 6× 25G, 8× 10G; up to 6 WAN ports' },
  sw8: { name: 'Switch 8', kind: 'switch', u: 1, w: 10, price: 600, ports: [['lan', 1000, 8]], spec: '8× 1G' },
  sw16: { name: 'Switch 16', kind: 'switch', u: 1, w: 18, price: 1200, ports: [['lan', 1000, 16], ['lan', 10000, 2]], spec: '16× 1G, 2× 10G' },
  sw24: { name: 'Switch 24', kind: 'switch', u: 1, w: 30, price: 2200, ports: [['lan', 1000, 24], ['lan', 10000, 2]], spec: '24× 1G, 2× 10G' },
  sw48: { name: 'Switch 48', kind: 'switch', stp: true, u: 1, w: 55, price: 4200, ports: [['lan', 1000, 48], ['lan', 10000, 4]], spec: '48× 1G, 4× 10G' },
  sw24p: { name: 'Switch Pro 24', kind: 'switch', stp: true, u: 1, w: 60, price: 6500, ports: [['lan', 2500, 24], ['lan', 10000, 4]], spec: '24× 2.5G, 4× 10G' },
  sw48p: { name: 'Switch Pro 48', kind: 'switch', stp: true, u: 1, w: 95, price: 11000, ports: [['lan', 2500, 48], ['lan', 25000, 4]], spec: '48× 2.5G, 4× 25G' },
  agg: { name: 'Aggregation Switch', kind: 'switch', stp: true, u: 1, w: 110, price: 14000, ports: [['lan', 10000, 24], ['lan', 25000, 4]], spec: '24× 10G, 4× 25G' },
  agg_pro: { name: 'Aggregation Pro', kind: 'switch', stp: true, u: 1, w: 180, price: 26000, ports: [['lan', 25000, 32]], spec: '32× 25G' },
  fw: { name: 'Firewall Appliance', kind: 'firewall', stp: true, u: 1, w: 80, price: 12000, ports: [['lan', 10000, 2]], spec: 'Scans at 10 Gbps so the gateway keeps full speed' },
  ch_edge: { name: 'Edge server', kind: 'server', u: 1, w: 15, price: 900, slots: { cpu: 1, ram: 2, gpu: 0, disk: 2, nic: 1, psu: 1 }, ports: [['lan', 2500, 2]], spec: '1 CPU, 2 RAM, 2 disks, 2× 2.5G' },
  ch_compact: { name: 'Compact server', kind: 'server', u: 1, w: 20, price: 1500, slots: { cpu: 1, ram: 4, gpu: 0, disk: 4, nic: 1, psu: 1 }, ports: [['lan', 1000, 2]], spec: '1 CPU, 4 RAM, 4 disks, 1 card' },
  ch_std: { name: 'Standard server', kind: 'server', u: 2, w: 30, price: 3000, slots: { cpu: 2, ram: 8, gpu: 1, disk: 8, nic: 2, psu: 2 }, ports: [['lan', 1000, 2]], spec: '2 CPU, 8 RAM, 1 GPU, 8 disks' },
  ch_hd: { name: 'Dense server', kind: 'server', u: 2, w: 45, price: 7500, slots: { cpu: 4, ram: 16, gpu: 0, disk: 12, nic: 2, psu: 2 }, ports: [['lan', 10000, 2]], spec: '4 CPU, 16 RAM, 12 disks, 2× 10G' },
  ch_gpu: { name: 'GPU server', kind: 'server', u: 4, w: 40, price: 6000, slots: { cpu: 2, ram: 16, gpu: 4, disk: 4, nic: 2, psu: 2 }, ports: [['lan', 1000, 2]], spec: '2 CPU, 16 RAM, 4 GPU, 4 disks' },
  ch_ai: { name: 'AI server', kind: 'server', u: 6, w: 80, price: 18000, slots: { cpu: 2, ram: 32, gpu: 8, disk: 8, nic: 4, psu: 4 }, ports: [['lan', 10000, 2]], spec: '2 CPU, 32 RAM, 8 GPU, 8 disks, 2× 10G' },
  ch_store: { name: 'Storage server', kind: 'server', u: 4, w: 35, price: 5000, slots: { cpu: 1, ram: 8, gpu: 0, disk: 24, nic: 2, psu: 2 }, ports: [['lan', 1000, 2]], spec: '1 CPU, 8 RAM, 24 disks' },
  nas: { name: 'NAS', kind: 'nas', u: 2, w: 45, price: 3500, slots: { disk: 8 }, ports: [['lan', 1000, 2]], spec: '8 disk bays, 2× 1G' },
  nas_pro: { name: 'NAS Pro', kind: 'nas', u: 4, w: 70, price: 8000, slots: { disk: 16 }, ports: [['lan', 10000, 2]], spec: '16 disk bays, 2× 10G' },
  ups: { name: 'UPS', kind: 'ups', u: 2, w: 25, price: 4000, wh: 600, spec: '600 Wh battery' },
  ups_pro: { name: 'UPS Pro', kind: 'ups', u: 4, w: 40, price: 9000, wh: 2000, spec: '2,000 Wh battery' },
  batt: { name: 'Battery pack', kind: 'battery', u: 2, w: 0, price: 2500, wh: 1200, spec: '+1,200 Wh for the UPS' },
  pdu: { name: 'Smart PDU', kind: 'pdu', u: 1, w: 8, price: 1800, spec: 'Power per device; switches off low priority devices instead of tripping' },
  patch: { name: 'Patch panel', kind: 'patch', u: 1, w: 0, price: 300, spec: '24 ports, tidies cables' },
  display: { name: 'Status display', kind: 'display', u: 6, w: 45, price: 2500, spec: '6U screen: income, contracts, bandwidth and power at a glance' },
  cableman: { name: 'Cable manager', kind: 'blank', u: 1, w: 0, price: 150, spec: 'Cable tidy' },
  blank: { name: 'Blank panel', kind: 'blank', u: 1, w: 0, price: 40, spec: 'Covers an empty U' },
  wall: { name: 'ISP wall port', kind: 'wall', ext: true, u: 1, w: 0, price: 1200, ports: [['wan', 10000, 1]], spec: 'Broadband comes in here. 1× 10G SFP' },
  ant: { name: '5G antenna', kind: 'antenna', ext: true, u: 1, w: 0, price: 3500, ports: [['wan', 2500, 1]], spec: 'Backup internet. Speed depends on how much sky it sees' },
  rack12: { name: '12U rack', kind: 'rack', rackU: 12, w: 0, price: 3000, spec: 'Small wall-height rack' },
  rack24: { name: '24U rack', kind: 'rack', rackU: 24, w: 0, price: 7000, spec: 'Half-height rack' },
  rack42: { name: '42U rack', kind: 'rack', rackU: 42, w: 0, price: 12000, spec: 'Full-height rack' },
  cabletool: { name: 'Cable tool', kind: 'tool', w: 0, price: 500, spec: 'Plugs cables port to port. Cables are charged as you plug them' },
}
// Where a bought item ends up in the world: everything is a physical prop first, menus are the backup.
const PHYSICAL = { rack: 'Spawns in front of you. Push it into place with your hands or the physgun.', tool: 'Goes into your weapons.', wall: 'Hold it against a wall and let go: it sticks there.', antenna: 'Place it outdoors with a clear view of the sky.', default: 'Spawns in front of you. Carry it to a rack and let go in front of a free space.' }
const physicalNote = k => PHYSICAL[DEFS[k].kind] || PHYSICAL.default
// Admin overrides from the Server config page (in game: data/nrack/config.json).
const cfgSaved = k => S.cfgSaved?.[k]
const priceOf = (key, base) => Math.round(cfgSaved('price:' + key) ?? base * (cfgSaved('PriceMultiplier') ?? 1))
const canBuy = () => { const jobs = cfgSaved('AllowedJobs') ?? ['Network Engineer']; return jobs === false || jobs.includes(S.job) }
const SHOP_GROUPS = [['Racks', ['rack12', 'rack24', 'rack42', 'patch', 'cableman', 'display', 'blank']], ['Network', ['gw_lite', 'gw_plus', 'gw_pro', 'gw_ent', 'gw_core', 'sw8', 'sw16', 'sw24', 'sw48', 'sw24p', 'sw48p', 'agg', 'agg_pro', 'fw']], ['Servers and storage', ['ch_edge', 'ch_compact', 'ch_std', 'ch_hd', 'ch_gpu', 'ch_ai', 'ch_store', 'nas', 'nas_pro']], ['Power', ['ups', 'ups_pro', 'batt', 'pdu']], ['World items', ['wall', 'ant']], ['Tools', ['cabletool']]]
const CABLES = { cat5e: { name: 'Cat5e', max: 1000, conn: 'rj45', price: 5 }, cat6a: { name: 'Cat6A', max: 10000, conn: 'rj45', price: 15 }, dac: { name: 'DAC', max: 25000, conn: 'sfp', price: 60, short: true }, fibre: { name: 'Fibre', max: 25000, conn: 'sfp', price: 90 } }
const PLANS = { copper: { name: 'Copper', down: 80, up: 20, bill: 50, fault: 'High' }, cable: { name: 'Cable', down: 500, up: 50, bill: 150, fault: 'Medium' }, fibre: { name: 'Full fibre', down: 1000, up: 1000, bill: 600, fault: 'Low' }, leased: { name: 'Leased line', down: 10000, up: 10000, bill: 2000, fault: 'Very low' }, g5: { name: '5G', down: 300, up: 50, bill: 200, fault: 'Medium', wireless: true } }
const FEEDS = { 10: [2300, 0], 16: [3680, 8000], 32: [7360, 20000] }
const KWH = 1000

/* ===== sample rack ===== */
const S = {
  view: 'app', page: 'overview', theme: 'dark', accent: 'blue', scale: 100, res: '',
  rackName: 'Rack A', rackU: 42, wallet: 1482300, uncollected: 12840, rep: 2,
  feed: 10, breaker: false, over: 0, wanMode: 'failover', plans: { wall: 'fibre', ant: 'g5' }, wanDown: {}, signal: .72, scan: true,
  miner: true, minerOn: 'edge', minerFound: false,
  devs: [
    { id: 'patch', def: 'patch', u: 42 }, { id: 'gw', def: 'gw_pro', u: 41 }, { id: 'sw', def: 'sw24', u: 40 }, { id: 'cm', def: 'cableman', u: 39 },
    { id: 'web', def: 'ch_std', u: 37, name: 'web-01', psuMode: 'combined', parts: { cpu: ['c16'], ram: ['r64', 'r64'], gpu: [], disk: ['ssd2', 'ssd2'], nic: [], psu: ['p500'] } },
    { id: 'game', def: 'ch_std', u: 35, name: 'game-01', psuMode: 'redundant', parts: { cpu: ['c32'], ram: ['r64', 'r64', 'r64', 'r64'], gpu: [], disk: ['nvme8'], nic: [], psu: ['p1000', 'p1000'] } },
    { id: 'edge', def: 'ch_compact', u: 34, name: 'edge-01', psuMode: 'combined', parts: { cpu: ['c4'], ram: ['r16', 'r16'], gpu: [], disk: ['hdd8'], nic: [], psu: ['p500'] } },
    { id: 'gpu', def: 'ch_gpu', u: 29, name: 'gpu-01', psuMode: 'combined', parts: { cpu: ['c32', 'c32'], ram: ['r128', 'r128', 'r128', 'r128'], gpu: ['g2', 'g2'], disk: ['nvme8', 'nvme8'], nic: ['n10'], psu: ['p2000', 'p2000'] } },
    { id: 'store', def: 'ch_store', u: 24, name: 'store-01', psuMode: 'redundant', parts: { cpu: ['c16'], ram: ['r64'], gpu: [], disk: Array(16).fill('hdd8'), nic: [], psu: ['p500', 'p500'] } },
    { id: 'nas', def: 'nas', u: 21, name: 'nas-01', parts: { disk: Array(6).fill('hdd8') } },
    { id: 'disp', def: 'display', u: 6 }, { id: 'pdu', def: 'pdu', u: 3 }, { id: 'ups', def: 'ups', u: 1 },
  ],
  ext: [{ id: 'wall', def: 'wall' }, { id: 'ant', def: 'ant' }],
  cables: [
    { a: ['wall', 1], b: ['gw', 1], type: 'fibre' }, { a: ['ant', 1], b: ['gw', 2], type: 'cat6a' }, { a: ['sw', 24], b: ['gw', 3], type: 'cat5e' },
    { a: ['web', 1], b: ['sw', 1], type: 'cat6a' }, { a: ['game', 1], b: ['sw', 2], type: 'cat6a' }, { a: ['edge', 1], b: ['sw', 3], type: 'cat5e' },
    { a: ['gpu', 1], b: ['sw', 4], type: 'cat6a' }, { a: ['store', 1], b: ['sw', 5], type: 'cat6a' }, { a: ['nas', 1], b: ['sw', 7], type: 'cat6a' },
  ],
  contracts: [
    { id: 'c1', who: 'Pixel Forum', type: 'Web hosting', server: 'web', cores: 6, ram: 32, gu: 0, tb: 1, up: 350, nas: 0, pay: 38, target: 99, uptime: 99.6, left: 45 },
    { id: 'c2', who: 'Mapleshire SMP', type: 'Game server', server: 'game', cores: 16, ram: 64, gu: 0, tb: 2, up: 300, nas: 0, pay: 64, target: 98, uptime: 99.1, left: 80 },
    { id: 'c3', who: 'Driftwood Studios', type: 'Rendering', server: 'gpu', cores: 48, ram: 256, gu: 8, tb: 6, up: 40, nas: 950, pay: 210, target: 97, uptime: 97.8, left: 120 },
    { id: 'c4', who: 'Northgate Backup', type: 'Backup storage', server: 'store', cores: 4, ram: 16, gu: 0, tb: 100, up: 120, nas: 150, pay: 72, target: 99, uptime: 99.9, left: 200 },
    { id: 'c5', who: 'Tiny Paste', type: 'Web hosting', server: 'edge', cores: 2, ram: 8, gu: 0, tb: 1, up: 60, nas: 0, pay: 9, target: 95, uptime: 100, left: 30 },
  ],
  offers: [
    { id: 'o1', who: 'Lumen Video', type: 'Video streaming', cores: 8, ram: 32, gu: 0, tb: 2, up: 600, nas: 0, pay: 95, target: 99, len: 90 },
    { id: 'o2', who: 'Raidline Hosting', type: 'Game server', cores: 12, ram: 48, gu: 0, tb: 1, up: 100, nas: 0, pay: 52, target: 98, len: 60 },
    { id: 'o3', who: 'Corner Café', type: 'Web hosting', cores: 2, ram: 4, gu: 0, tb: 1, up: 30, nas: 0, pay: 7, target: 95, len: 45 },
    { id: 'o4', who: 'Vault Records', type: 'Backup storage', cores: 2, ram: 8, gu: 0, tb: 40, up: 60, nas: 300, pay: 34, target: 99, len: 120 },
    { id: 'o5', who: 'Atlas AI', type: 'AI training', cores: 64, ram: 512, gu: 24, tb: 8, up: 50, nas: 2000, pay: 480, target: 97, len: 180, lockRep: 3 },
  ],
  inv: [{ id: 'inv1', def: 'sw8' }, { id: 'inv2', def: 'blank' }],
  spare: { cpu: { c16: 1 }, ram: { r64: 2 } },
  firmware: { gw: { ver: '4.0.6', latest: '4.0.6', age: 3 }, sw: { ver: '7.1.2', latest: '7.2.0', age: 41 }, nas: { ver: '2.3.0', latest: '2.4.1', age: 66 }, ups: { ver: '1.9', latest: '1.9', age: 12 } },
  log: [{ t: '22:47', kind: 'good', text: 'Contract accepted: Northgate Backup' }, { t: '23:02', kind: 'good', text: 'Firmware updated on Gateway Pro' }, { t: '23:39', kind: 'warn', text: 'Attack started by Sol_Vex' }, { t: '23:41', kind: 'warn', text: 'Attack from Sol_Vex finished before it was blocked' }, { t: '23:52', kind: 'bad', text: 'Driftwood Studios is getting less bandwidth to the NAS than it pays for' }],  // oldest first
  miners: [{ rack: 'Basement Rack', owner: 'KiloWatt', server: 'cpu-02', pay: 11, since: 34 }],
  restarting: {}, sel: { dev: 'gpu', server: 'web', portDev: 'sw', port: 7, contract: 'c3' }, tab: {}, settings: { sounds: true, labels: true, warnPickup: true },
  place: null, modal: null,
  job: 'Network Engineer', isAdmin: true, cfgSaved: {}, cfgEdit: {},
}

/* ===== device helpers ===== */
const dev = id => S.devs.find(d => d.id === id) || S.ext.find(d => d.id === id)
const def = d => DEFS[d.def]
const name = d => d.name || def(d).name
function ports(d) {
  const out = [], add = (kind, speed, n) => { for (let k = 0; k < n; k++) out.push({ i: out.length + 1, kind, speed, conn: speed >= 10000 ? 'sfp' : 'rj45' }) }
  for (const [k, s, n] of def(d).ports || []) add(k, s, n)
  for (const n of d.parts?.nic || []) add('lan', P('nic', n).v, 2)
  return out
}
const plabel = (d, p) => def(d).ext ? 'Line' : p.kind === 'wan' ? 'WAN ' + p.i : String(p.i - ports(d).filter(x => x.kind === 'wan').length)
const cableAt = (id, i) => S.cables.find(c => (c.a[0] === id && c.a[1] === i) || (c.b[0] === id && c.b[1] === i))
function fits(defKey, bottom, ignoreId) {
  const top = bottom + DEFS[defKey].u - 1
  return bottom >= 1 && top <= S.rackU && !S.devs.some(d => d.id !== ignoreId && bottom <= d.u + def(d).u - 1 && top >= d.u)
}
function capacity(d) { const c = { cpu: 0, ram: 0, gpu: 0, disk: 0 }; for (const t in c) for (const k of d.parts?.[t] || []) c[t] += P(t, k).v; return c }
function usedBy(d) { const u = { cpu: 0, ram: 0, gpu: 0, disk: 0 }; for (const c of S.contracts) if (c.server === d.id) { u.cpu += c.cores; u.ram += c.ram; u.gpu += c.gu; u.disk += c.tb } return u }
function fullW(d, parts = d.parts) { let w = def(d).w || 0; for (const t in parts || {}) if (t !== 'psu') for (const k of parts[t]) w += P(t, k).w; return w }
function psuW(d, parts = d.parts, mode = d.psuMode) { const p = (parts?.psu || []).map(k => P('psu', k).v); return mode === 'combined' ? sum(p) : Math.max(0, ...p) }
function cpuLoad(d) { const cap = capacity(d).cpu; return cap ? Math.min(1, usedBy(d).cpu / cap + (S.miner && d.id === S.minerOn ? .38 : 0)) : 0 }
function startProblem(d) {
  if (def(d).kind !== 'server') return ''
  if (!d.parts.cpu.length) return 'No CPU fitted'
  if (!d.parts.psu.length) return 'No power supply fitted'
  const need = fullW(d), have = psuW(d)
  return need > have ? `Needs ${fmt.w(need)} at full load, supplies give ${fmt.w(have)}${d.psuMode === 'redundant' && d.parts.psu.length > 1 ? ' (redundant)' : ''}` : ''
}
const running = d => !def(d).ext && !S.breaker && !startProblem(d) && !S.restarting[d.id]
function drawW(d) {
  if (!running(d)) return 0
  const base = def(d).w || 0, parts = fullW(d) - base
  return base + parts * (def(d).kind === 'server' ? .4 + .6 * cpuLoad(d) : .7)   // parts idle at 40 %
}

/* ===== simulation: links, max-min fair bandwidth, power ===== */
let R
const lkey = (a, b) => a < b ? a + '|' + b : b + '|' + a
function sim() {
  const links = {}, adj = {}
  for (const c of S.cables) {
    const A = dev(c.a[0]), B = dev(c.b[0]); if (!A || !B) continue
    const pa = ports(A)[c.a[1] - 1], pb = ports(B)[c.b[1] - 1]; if (!pa || !pb) continue
    c.cap = Math.min(pa.speed, pb.speed, CABLES[c.type].max); c.k = lkey(A.id, B.id)
    const L = links[c.k] ||= { k: c.k, a: A.id, b: B.id, cap: 0, load: 0, used: 0, n: 0 }
    L.cap += c.cap; L.n++
    if (running(A) && running(B)) { (adj[A.id] ||= []).push([B.id, c.k]); (adj[B.id] ||= []).push([A.id, c.k]) }
  }
  const gw = S.devs.find(d => def(d).kind === 'gateway' && running(d))
  const wans = S.ext.map((e, i) => {
    const plan = PLANS[S.plans[e.id]], c = gw && S.cables.find(c => c.k === lkey(e.id, gw.id)), sig = plan.wireless ? S.signal : 1
    return { e, n: i + 1, plan, c, gwPort: c && (c.a[0] === gw.id ? c.a[1] : c.b[1]), up: Math.min(plan.up * sig, c?.cap ?? 0), down: Math.min(plan.down * sig, c?.cap ?? 0), ok: !!c && !S.wanDown[e.id], used: 0 }
  })
  const active = S.wanMode === 'failover' ? wans.filter(w => w.ok).slice(0, 1) : wans.filter(w => w.ok)
  const netCap = sum(active, w => w.up), route = gw ? def(gw).route[S.scan ? 1 : 0] : 0
  if (gw) links.net = { k: 'net', a: gw.id, b: 'net', cap: Math.min(netCap, route), load: 0, used: 0, n: 1 }
  const bfs = (from, to) => {
    if (from === to) return []
    const prev = { [from]: null }, q = [from]
    while (q.length) { const x = q.shift(); for (const [y, k] of adj[x] || []) if (!(y in prev)) { prev[y] = [x, k]; if (y === to) { const p = []; for (let z = to; prev[z]; z = prev[z][0]) p.unshift(prev[z][1]); return p } q.push(y) } }
    return null
  }
  const nas = S.devs.find(d => def(d).kind === 'nas' && running(d)), flows = []
  for (const c of S.contracts) {
    const srv = dev(c.server), on = srv && running(srv)
    for (const [need, to] of [[c.up, 'net'], [c.nas, 'nas']]) if (need) {
      let path = null
      if (on && to === 'net' && gw && links.net.cap > 0) { const p = bfs(srv.id, gw.id); if (p) path = [...p, 'net'] }
      if (on && to === 'nas' && nas) path = bfs(srv.id, nas.id)
      flows.push({ c, need, to, path, got: 0, neck: null })
    }
  }
  // progressive filling: everyone grows together until their need is met or a link on their path is full
  const left = {}; for (const k in links) left[k] = links[k].cap
  let act = flows.filter(f => f.path)
  for (const f of act) for (const k of f.path) links[k].load += f.need
  while (act.length) {
    const cnt = {}; for (const f of act) for (const k of f.path) cnt[k] = (cnt[k] || 0) + 1
    let inc = Infinity
    for (const k in cnt) inc = Math.min(inc, left[k] / cnt[k])
    for (const f of act) inc = Math.min(inc, f.need - f.got)
    for (const f of act) f.got += inc
    for (const k in cnt) left[k] -= inc * cnt[k]
    act = act.filter(f => { if (f.need - f.got < 1e-6) return false; const full = f.path.find(k => left[k] < 1e-6); if (full) { f.neck = full; return false } return true })
  }
  for (const f of flows) for (const k of f.path || []) links[k].used += f.got
  for (const c of S.contracts) { c.flows = flows.filter(f => f.c === c); c.state = c.flows.some(f => !f.path) ? 'offline' : c.flows.every(f => f.got >= f.need * .95) ? 'ok' : 'slow' }
  const netUsed = links.net?.used || 0
  for (const w of wans) { w.used = active.includes(w) && netCap ? netUsed * w.up / netCap : 0; if (w.c) Object.assign(links[w.c.k], { used: w.used, load: w.used, cap: w.up || links[w.c.k].cap }) }
  const pw = S.devs.map(d => ({ d, now: drawW(d), full: fullW(d) }))
  const ups = S.devs.some(d => def(d).kind === 'ups') ? sum(S.devs, d => def(d).wh || 0) : 0
  return { links, wans, active, netCap, route, gw, nas, flows, pw, total: sum(pw, x => x.now), feedW: FEEDS[S.feed][0], ups }
}
function neckText(k) {
  const L = R.links[k]; if (!L) return ''
  if (k === 'net') return R.route < R.netCap ? `${name(R.gw)} routing limit (${fmt.mbps(L.cap)} with threat scanning on)` : `Internet upload (${fmt.mbps(L.cap)})`
  return `${name(dev(L.a))} ↔ ${name(dev(L.b))} (${L.n} cable${L.n > 1 ? 's' : ''}, ${fmt.mbps(L.cap)})`
}
const income = () => sum(S.contracts.filter(c => c.state === 'ok'), c => c.pay)
const bills = () => ({ internet: sum(S.ext, e => PLANS[S.plans[e.id]].bill) * 12, power: R.total / 1000 * KWH })
function issues() {
  const out = []
  if (S.breaker) out.push(['bad', 'Breaker tripped: the rack has no power', 'Draw went over the feed limit for 10 seconds. Reduce load or upgrade the feed, then reset it.', UI.btn('Power', { 'data-act': 'nav', 'data-arg': 'power' }, { kind: 'sm' })])
  for (const d of S.devs) { const p = startProblem(d); if (p) out.push(['bad', `${name(d)} cannot start`, esc(p) + '.', UI.btn('Fix build', { 'data-act': 'openServer', 'data-arg': d.id }, { kind: 'sm' })]) }
  for (const w of R.wans) if (S.wanDown[w.e.id]) out.push(['bad', `WAN ${w.n} (${w.plan.name}) is down`, R.active.length ? `Running on ${R.active.map(a => a.plan.name).join(' and ')} at ${fmt.mbps(R.netCap)} upload.` : 'No internet: every contract that needs upload is offline.', UI.btn('Internet', { 'data-act': 'nav', 'data-arg': 'internet' }, { kind: 'sm' })])
  for (const c of S.contracts) if (c.state !== 'ok') {
    const f = c.flows.find(f => f.neck || !f.path)
    out.push(['bad', `${c.who} is not being paid`, c.state === 'offline' ? `${esc(name(dev(c.server)))} has no route ${f?.to === 'nas' ? 'to the NAS' : 'to the internet'}.` : `Getting ${fmt.mbps(f.got)} of ${fmt.mbps(f.need)} ${f.to === 'nas' ? 'to the NAS' : 'upload'}. Limited by ${esc(neckText(f.neck))}. Add a second cable or a faster card.`, UI.btn('Ports', { 'data-act': 'openPorts', 'data-arg': f?.neck && f.neck !== 'net' ? R.links[f.neck].b : c.server }, { kind: 'sm' })])
  }
  if (R.links.net && R.links.net.used / R.links.net.cap >= .8) out.push(['warn', `Upload is at ${fmt.pct(R.links.net.used / R.links.net.cap)} of ${fmt.mbps(R.links.net.cap)}`, 'One more streaming contract will not fit. Upgrade the plan or turn on load balancing.', UI.btn('Internet', { 'data-act': 'nav', 'data-arg': 'internet' }, { kind: 'sm' })])
  const pf = R.total / R.feedW
  if (pf >= .8) out.push([pf > 1 ? 'bad' : 'warn', `Rack power at ${fmt.pct(pf)} of the ${S.feed} A feed`, pf > 1 ? `Breaker trips in ${10 - S.over} s.` : 'Over 100% for 10 seconds trips the breaker.', UI.btn('Power', { 'data-act': 'nav', 'data-arg': 'power' }, { kind: 'sm' })])
  if (S.miner && !S.minerFound) out.push(['warn', `${name(dev(S.minerOn))} uses 38% more CPU than its contracts need`, 'This can be a miner installed by an attacker. Run a security scan.', UI.btn('Security', { 'data-act': 'nav', 'data-arg': 'security' }, { kind: 'sm' })])
  return out
}

/* ===== device fronts (Faceplate component) ===== */
const BODY = { gateway: '#dfe3e8', switch: '#dfe3e8', firewall: '#dfe3e8', wall: '#e9ecef', antenna: '#e9ecef', server: '#30353d', nas: '#30353d', ups: '#262a30', battery: '#262a30', pdu: '#20242a', patch: '#2a2e35', display: '#20242a', blank: '#1b1e23' }
function portBoxes(d) {
  const f = def(d), H = f.u * 1.75, ps = ports(d), rj = ps.filter(p => p.conn === 'rj45'), sf = ps.filter(p => p.conn === 'sfp')
  const start = f.ext ? 7 : 1.2, end = /server|nas/.test(f.kind) ? 6.4 : 15.2   // ports on the left; branding/status on the right
  const pw = .52, ph = .42, sw = .7, gap = .1, rjCols = Math.ceil(rj.length / 2), sfCols = Math.ceil(sf.length / 2)
  const need = rjCols * (pw + gap) + (sfCols ? .35 + sfCols * (sw + gap) : 0), sc = Math.min(1, (end - start) / need)
  const y0 = H / 2 - ph - .06, out = []
  rj.forEach((p, n) => out.push({ p, x: start + Math.floor(n / 2) * (pw + gap) * sc, y: y0 + (n % 2) * (ph + .12), w: pw * sc, h: ph }))
  const sx = start + (rjCols * (pw + gap) + (rjCols ? .35 : 0)) * sc
  sf.forEach((p, n) => out.push({ p, x: sx + Math.floor(n / 2) * (sw + gap) * sc, y: y0 + .05 + (n % 2) * (ph + .12), w: sw * sc, h: .32 }))
  return out
}
function face(d, x, y, k, o = {}) {
  const f = def(d), w = 19 * k, h = f.u * 1.75 * k, on = running(d) || f.ext, light = BODY[f.kind][1] > 'a'
  const ink = light ? '#56606d' : '#8a94a2', r = n => n.toFixed(1)
  let s = `<rect x="${r(x)}" y="${r(y + .04 * k)}" width="${r(w)}" height="${r(h - .08 * k)}" rx="${r(.1 * k)}" fill="${BODY[f.kind]}"/>`
  if (!/blank|patch/.test(f.kind)) s += `<circle cx="${r(x + .55 * k)}" cy="${r(y + h / 2)}" r="${r(.13 * k)}" fill="${on ? '#3fbf74' : S.breaker ? '#4a4f57' : '#f0605c'}"/>`
  if (/gateway|switch|firewall/.test(f.kind)) s += `<rect x="${r(x + 1.1 * k)}" y="${r(y + h / 2 - .06 * k)}" width="${r(2.4 * k)}" height="${r(.12 * k)}" rx="${r(.06 * k)}" fill="${ink}"/>`
  if (/server|nas/.test(f.kind)) {
    const n = f.slots.disk, cols = n > 8 ? 6 : 4, rows = Math.ceil(n / cols), bx = x + 10.2 * k, bw = 8.4 * k / cols, bh = Math.min(.9 * k, (h - .4 * k) / rows)
    const by = y + (h - rows * bh) / 2, disks = d.parts?.disk?.length || 0
    for (let i = 0; i < n; i++) {
      const X = bx + (i % cols) * bw, Y = by + Math.floor(i / cols) * bh
      s += `<rect x="${r(X + .05 * k)}" y="${r(Y + .05 * k)}" width="${r(bw - .1 * k)}" height="${r(bh - .1 * k)}" rx="${r(.05 * k)}" fill="${i < disks ? '#1b1f25' : '#262b32'}"/>`
      if (i < disks && on) s += `<rect x="${r(X + .2 * k)}" y="${r(Y + bh / 2 - .04 * k)}" width="${r(.2 * k)}" height="${r(.08 * k)}" fill="#3fbf74"/>`
    }
    if (f.kind === 'server' && f.slots.gpu > 1) for (let i = 0; i < 9; i++) s += `<rect x="${r(x + 3.6 * k + i * .62 * k)}" y="${r(y + 1.9 * k)}" width="${r(.3 * k)}" height="${r(h - 2.5 * k)}" rx="${r(.1 * k)}" fill="#24282e"/>`
  }
  if (f.kind === 'ups' || f.kind === 'battery') {
    if (f.kind === 'ups') s += `<rect x="${r(x + 2 * k)}" y="${r(y + h / 2 - .55 * k)}" width="${r(3.4 * k)}" height="${r(1.1 * k)}" rx="${r(.08 * k)}" fill="#0c1a13"/>`
    for (let i = 0; i < 14; i++) s += `<rect x="${r(x + 7 * k + i * .8 * k)}" y="${r(y + .5 * k)}" width="${r(.35 * k)}" height="${r(h - 1 * k)}" rx="${r(.1 * k)}" fill="#1c1f24"/>`
  }
  if (f.kind === 'pdu') for (let i = 0; i < 12; i++) s += `<rect x="${r(x + 3 * k + i * 1.25 * k)}" y="${r(y + .45 * k)}" width="${r(.8 * k)}" height="${r(.85 * k)}" rx="${r(.12 * k)}" fill="#0f1114"/>`
  if (f.kind === 'patch') for (let i = 0; i < 24; i++) s += `<rect x="${r(x + 1.6 * k + i * .66 * k)}" y="${r(y + .65 * k)}" width="${r(.48 * k)}" height="${r(.42 * k)}" rx="${r(.04 * k)}" fill="#0b0d10"/>`
  if (f.kind === 'blank') for (let i = 0; i < (d.def === 'cableman' ? 5 : 0); i++) s += `<rect x="${r(x + 2 * k + i * 3.5 * k)}" y="${r(y + .35 * k)}" width="${r(1.6 * k)}" height="${r(1.05 * k)}" rx="${r(.3 * k)}" fill="none" stroke="#3a3f47" stroke-width="${r(.12 * k)}"/>`
  if (f.kind === 'display') {
    s += `<rect x="${r(x + 2 * k)}" y="${r(y + .3 * k)}" width="${r(15 * k)}" height="${r(1.15 * k)}" rx="${r(.08 * k)}" fill="#081120"/>`
    const fs = .7 * k
    if (fs >= 12 && R) s += `<text x="${r(x + 2.4 * k)}" y="${r(y + .87 * k + fs * .35)}" font-size="${r(fs)}" fill="#7fb8ff">${fmt.money(income())}/min · ${S.contracts.filter(c => c.state === 'ok').length} of ${S.contracts.length} paying</text>`
  }
  for (const b of portBoxes(d)) {
    const c = cableAt(d.id, b.p.i), L = c && R?.links[c.k], fr = L && L.cap ? L.used / L.cap : 0, lv = UI.level(fr)
    const led = !c ? '' : !on ? '#4a4f57' : lv === 'bad' ? 'var(--error)' : lv === 'warn' ? 'var(--warn)' : '#3fbf74'
    const X = x + b.x * k, Y = y + b.y * k, PW = b.w * k, PH = b.h * k, sel = o.selPort === b.p.i
    const tip = `${plabel(d, b.p)}: ${fmt.mbps(b.p.speed)} ${b.p.conn === 'sfp' ? 'SFP' : 'RJ45'}, ${c ? `linked ${fmt.pct(fr)}` : 'free'}`
    s += `<g class="port"${o.ports ? attrs({ 'data-act': 'selPort', 'data-arg': b.p.i, tabindex: 0, role: 'button', 'aria-label': tip }) : ''}><title>${esc(tip)}</title>`
    s += `<rect x="${r(X)}" y="${r(Y)}" width="${r(PW)}" height="${r(PH)}" rx="${r(.05 * k)}" fill="#0b0d10"${sel ? ` stroke="var(--primaryText)" stroke-width="2"` : ''}/>`
    if (led) s += `<rect x="${r(X)}" y="${r(Y + PH + .03 * k)}" width="${r(PW)}" height="${r(.08 * k)}" fill="${led}"/>`
    const fs = PH * .55
    if (o.ports && fs >= 11) s += `<text x="${r(X + PW / 2)}" y="${r(Y + PH / 2 + fs * .36)}" font-size="${r(fs)}" text-anchor="middle" fill="#c9d1dc">${esc(plabel(d, b.p).replace('WAN ', 'W'))}</text>`
    s += '</g>'
  }
  return s
}

/* ===== shell ===== */
const NAV = ['overview', 'rack', 'servers', 'ports', 'topology', 'internet', 'power', 'contracts', 'security', 'pentest', 'shop', 'admin', 'settings']
function toast(kind, title, body) { UI.toast(kind, title, body) }
function confirmBox(m) { S.modal = m; render() }
function app() {
  if (S.page === 'admin' && !S.isAdmin) S.page = 'settings'
  const pg = PAGES[S.page] || PAGES.overview, iss = issues(), bad = iss.filter(i => i[0] === 'bad').length
  const showAdmin = S.isAdmin && PAGES.admin
  const nav = NAV.filter(p => PAGES[p] && (p !== 'admin' || showAdmin)).map(p => `<button${attrs({ 'data-act': 'nav', 'data-arg': p, 'aria-current': S.page === p ? 'page' : null, title: PAGES[p].title, class: p === (showAdmin ? 'admin' : 'settings') ? 'end' : null })}>${UI.icon(PAGES[p].icon)}<span>${PAGES[p].title}</span>${p === 'overview' && iss.length ? `<b class="count" aria-label="${iss.length} issues">${iss.length}</b>` : ''}</button>`).join('')
  const m = S.modal
  return `<div class="app"><header class="top">${UI.icon('rack')}<span class="name">${esc(S.rackName)}</span>${UI.badge(S.rackU + 'U')}
    ${UI.status(bad ? 'bad' : iss.length ? 'warn' : 'good', [bad && `${bad} problem${bad > 1 ? 's' : ''}`, iss.length - bad && `${iss.length - bad} warning${iss.length - bad > 1 ? 's' : ''}`].filter(Boolean).join(', ') || 'All good')}
    <span class="sp"></span><span class="money">Uncollected <b data-live="unc">${fmt.money(S.uncollected)}</b></span>${UI.btn('Collect', { 'data-act': 'collect' }, { kind: 'primary sm' })}
    <span class="money dim">Wallet <b data-live="wallet">${fmt.money(S.wallet)}</b></span>${UI.btn('', { 'data-act': 'closeApp' }, { kind: 'icon', icon: 'close', title: 'Close' })}</header>
    <nav class="nav" aria-label="Rack app">${nav}</nav><main class="page${pg.fit ? ' fit' : ''}">${pg.render()}</main>
    ${m ? `<div class="overlay" data-act="modalCancel"><div class="modal" role="dialog" aria-modal="true" aria-labelledby="mt" data-stop="1"><h2 id="mt">${esc(m.title)}</h2><div class="dim">${m.body}</div>
      <div class="acts">${UI.btn('Cancel', { 'data-act': 'modalCancel' })}${UI.btn(m.ok || 'OK', { 'data-act': 'modalOk' }, { kind: m.okKind || 'primary' })}</div></div></div>` : ''}
    <div class="toasts" aria-live="polite"></div></div>`
}
function render() {
  R = sim()
  const root = document.documentElement, scr = document.querySelector('.screen'), pageEl = document.querySelector('.page')
  const keep = pageEl && [pageEl.scrollTop, document.activeElement?.dataset?.act, document.activeElement?.dataset?.arg], toasts = document.querySelector('.toasts')
  root.dataset.theme = S.theme; root.dataset.accent = S.accent; Screen.user = S.scale / 100; Screen.res = S.res
  scr.innerHTML = S.view === 'hud' && typeof HUD !== 'undefined' ? HUD.render() : app()
  if (toasts && document.querySelector('.toasts')) document.querySelector('.toasts').replaceWith(toasts)
  Screen.layout(); mount()
  const p = document.querySelector('.page')
  if (keep && p) { p.scrollTop = keep[0]; if (keep[1]) document.querySelector(`[data-act="${keep[1]}"]${keep[2] != null ? `[data-arg="${CSS.escape(keep[2])}"]` : ''}`)?.focus({ preventScroll: true }) }
}
function mount() {
  if (S.view === 'hud' && typeof HUD !== 'undefined') return HUD.mount?.(document.querySelector('.screen'))
  const p = document.querySelector('.page'); if (!p) return
  Chart.mount(p); PAGES[S.page]?.mount?.(p)
}

Object.assign(A, {
  nav(p) { S.page = p; S.place = null; render(); document.querySelector('.page')?.scrollTo(0, 0) },
  openPorts(id) { S.sel.portDev = id; S.sel.port = null; A.nav('ports') },
  openServer(id) { S.sel.server = id; S.tab.servers = id; A.nav('servers') },
  collect() { if (!S.uncollected) return; const n = S.uncollected; S.wallet += n; S.uncollected = 0; render(); toast('good', `Collected ${fmt.money(n)}`, 'Added to your wallet.') },
  closeApp() { toast('good', 'In game this closes the rack app', 'The draft keeps it open.') },
  modalCancel(_, el, e) { if (e.target.closest('[data-stop]') && el.classList.contains('overlay')) return; S.modal = null; render() },
  modalOk() { const m = S.modal; S.modal = null; m.onOk?.(); render() },
})

/* ===== Dashboard ===== */
const hist = { up: [], nas: [] }
PAGES.overview = {
  title: 'Dashboard', icon: 'overview',
  render() {
    const iss = issues(), net = R.links.net, nasL = R.nas && Object.values(R.links).filter(L => L.a === R.nas.id || L.b === R.nas.id)
    const pay = income(), b = bills(), net60 = pay * 60 - b.internet - b.power, paying = S.contracts.filter(c => c.state === 'ok').length
    const stats = `<div class="panel stats">${UI.stat(fmt.money(net60), 'Profit per hour after bills', net60 < 0 ? 'bad' : '')}${UI.stat(`<span data-live="unc2">${fmt.money(S.uncollected)}</span>`, 'Uncollected')}
      ${UI.stat(`${paying} of ${S.contracts.length}`, 'Contracts paying', paying < S.contracts.length ? 'warn' : '')}${UI.stat(net ? `${fmt.mbps(net.used)} / ${fmt.mbps(net.cap)}` : 'Offline', 'Upload used', net ? UI.level(net.used / net.cap) : 'bad')}
      ${UI.stat(`${fmt.w(R.total)} / ${fmt.w(R.feedW)}`, 'Power draw', UI.level(R.total / R.feedW))}${UI.stat(R.ups ? fmt.mins(R.ups / Math.max(R.total, 1) * 60) : 'No UPS', 'Battery runtime')}</div>`
    const chart = UI.chart('ovbw', { series: [{ name: 'Upload', color: 'var(--series1)', data: hist.up }, { name: 'NAS traffic', color: 'var(--series2)', data: hist.nas }], max: Math.max(1000, net?.cap || 0) * 1.25, fmt: fmt.mbps, limit: net?.cap, limitLabel: 'Upload limit', span: 30, h: 24 })
    const rows = S.contracts.map(c => c)
    const tbl = UI.table([['Customer', c => `<div>${esc(c.who)}</div><div class="sub">${esc(c.type)} on ${esc(name(dev(c.server)))}</div>`], ['Status', c => c.state === 'ok' ? UI.status('good', 'Paying') : c.state === 'slow' ? UI.status('bad', 'Too slow, not paid') : UI.status('bad', 'Offline')], ['Uptime', c => `<span class="${c.uptime < c.target ? 'bad' : ''}">${c.uptime.toFixed(1)}%</span> <span class="muted">of ${c.target}%</span>`, 'r'], ['Pay', c => fmt.money(c.pay) + '/min', 'r']], rows, { act: 'openContract', key: c => c.id })
    const al = iss.length ? iss.map(i => UI.alert(i[0], i[0] === 'good' ? 'check' : 'warn', i[1], i[2], i[3])).join('') : UI.empty('Nothing needs attention', 'Every contract is paid and nothing is near a limit.')
    const used = sum(S.devs, d => def(d).u)
    return `${stats}<div class="split ovsplit"><div class="col"><div class="panel"><div class="phead"><h2>Traffic, last 30 minutes</h2>${UI.legend([{ name: 'Upload', color: 'var(--series1)' }, { name: 'NAS traffic', color: 'var(--series2)' }])}</div>${chart}</div>
      <div class="panel flush"><div class="phead"><h2>Contracts</h2>${UI.btn('All contracts', { 'data-act': 'nav', 'data-arg': 'contracts' }, { kind: 'sm' })}</div>${tbl}</div></div>
      <div class="col"><div class="panel"><div class="phead"><h2>Needs attention</h2>${iss.length ? UI.badge(iss.length) : ''}</div><div class="col">${al}</div></div>
      <div class="panel"><div class="phead"><h2>Rack</h2>${UI.btn('Open rack', { 'data-act': 'nav', 'data-arg': 'rack' }, { kind: 'sm' })}</div>${UI.kv([['Space used', `${used} of ${S.rackU} U`], ['Devices', S.devs.length], ['Bills per hour', fmt.money(b.internet + b.power)], ['Income per hour', fmt.money(pay * 60)], ['Reputation', `${S.rep} of 5`]])}</div></div></div>`
  },
  tick() {
    const net = R.links.net, nasL = R.nas ? sum(Object.values(R.links).filter(L => L.a === R.nas.id || L.b === R.nas.id), L => L.used) : 0
    hist.up.push((net?.used || 0) * (.96 + Math.random() * .04)); hist.nas.push(nasL * (.95 + Math.random() * .05))
    if (hist.up.length > 31) { hist.up.shift(); hist.nas.shift() }
  },
}
Object.assign(A, { openContract(id) { S.sel.contract = id; S.tab.contracts = 'active'; A.nav('contracts') } })

/* ===== Rack (RackElevation component) ===== */
PAGES.rack = {
  title: 'Rack', icon: 'rack', fit: true,
  render() {
    const d = dev(S.sel.dev), used = sum(S.devs, x => def(x).u)
    let side = UI.empty('Nothing selected', 'Click a device in the rack.')
    if (d && !def(d).ext) {
      const f = def(d), srv = f.kind === 'server', cs = S.contracts.filter(c => c.server === d.id), prob = startProblem(d)
      side = `<div class="phead"><h2>${esc(name(d))}</h2>${UI.badge(f.u + 'U')}</div><div class="col">
        ${UI.kv([['Model', esc(f.name)], ['Position', `U${d.u}${f.u > 1 ? '–' + (d.u + f.u - 1) : ''}`], ['Status', !running(d) ? `<span class="bad">${S.breaker ? 'No power' : S.restarting[d.id] ? 'Restarting' : 'Off'}</span>` : '<span class="good">Running</span>'], ['Power now', fmt.w(drawW(d))], ...(srv ? [['CPU load', fmt.pct(cpuLoad(d))], ['Contracts', cs.length]] : []), ...(f.ports ? [['Ports in use', `${ports(d).filter(p => cableAt(d.id, p.i)).length} of ${ports(d).length}`]] : [])])}
        ${prob ? UI.alert('bad', 'warn', 'Cannot start', esc(prob)) : ''}
        <div class="row wrap">${srv ? UI.btn('Edit parts', { 'data-act': 'openServer', 'data-arg': d.id }, { kind: 'primary' }) : ''}${f.ports ? UI.btn('Ports', { 'data-act': 'openPorts', 'data-arg': d.id }) : ''}
        ${UI.btn('', { 'data-act': 'moveDev', 'data-arg': '1' }, { kind: 'icon', icon: 'up', title: 'Move up 1U' })}${UI.btn('', { 'data-act': 'moveDev', 'data-arg': '-1' }, { kind: 'icon', icon: 'down', title: 'Move down 1U' })}
        ${UI.btn('Remove', { 'data-act': 'removeDev', 'data-arg': d.id })}</div><div class="muted small">Drag it in the rack to move it to any free U.</div></div>`
    }
    const inv = S.inv.length ? S.inv.map(i => `<div class="row invrow"><div class="grow"><div class="ell">${esc(DEFS[i.def].name)}</div><div class="small muted">${DEFS[i.def].u}U · ${esc(DEFS[i.def].spec)}</div></div>${UI.btn(S.place === i.id ? 'Cancel' : 'Place', { 'data-act': 'placeStart', 'data-arg': i.id }, { kind: S.place === i.id ? 'sm' : 'sm primary' })}</div>`).join('') : `<div class="muted">Nothing stored. Devices you buy spawn in front of you; carry them into the rack. Devices you take out with Remove wait here.</div>`
    return `<div class="split racksplit"><div class="panel flush"><div class="phead"><h2>${esc(S.rackName)} · ${S.rackU}U</h2><span class="dim nowrap">${used} of ${S.rackU} U used</span>
        ${S.place ? `<span class="badge">Click a green space to place ${esc(DEFS[S.inv.find(i => i.id === S.place).def].name)}</span>` : ''}</div><div class="rackhost grow"></div></div>
      <div class="col scroll"><div class="panel">${side}</div><div class="panel"><div class="phead"><h2>How to install</h2></div><div class="dim small">Carry a device to the rack, hold it in front of a free U and let go: it snaps in. Press ${UI.badge('E')} on a device to slide it out.</div></div>
      <div class="panel"><div class="phead"><h2>Stored items</h2>${UI.badge(S.inv.length)}</div><div class="col">${inv}</div></div>
      <div class="panel"><div class="phead"><h2>Pick up rack</h2></div><div class="dim small">Puts the rack and everything in it into your inventory. Contracts end and outside cables unplug.</div><div class="row" style="margin-top:1.2rem">${UI.btn('Pick up', { 'data-act': 'pickupRack' })}</div></div></div></div>`
  },
  mount(root) { drawRack(root.querySelector('.rackhost')) },
}
addCSS(`.racksplit{flex:1;grid-template-columns:minmax(0,1fr) 38rem}.rackhost{position:relative}.invrow{padding:.4rem 0}
.ovsplit{grid-template-columns:minmax(0,1.55fr) minmax(0,1fr);align-items:start}
.overlay{position:absolute;inset:0;background:hsl(216 30% 3%/.6);display:grid;place-items:center;z-index:8}
.modal{width:min(56rem,90%);background:var(--panel);border-radius:var(--r-lg);padding:2.4rem;display:grid;gap:1.4rem;box-shadow:0 2rem 6rem var(--shadow)}
.modal .acts{display:flex;justify-content:flex-end;gap:1rem;flex-wrap:wrap}.modal ul{margin:.4rem 0 0 2rem;display:grid;gap:.4rem}
.rackview .dev:focus-visible{outline:none}.rackview .dev:focus-visible .selbox{stroke:var(--primaryText);stroke-width:3}`)

function drawRack(host) {
  if (!host) return
  const s = Screen.s, W = host.clientWidth, H = host.clientHeight, U = S.rackU, fs = Math.max(12, 12 * s), pad = 12 * s
  const k = Math.min((H - pad * 2) / (U * 1.75 + .8), W * .5 / 22), row = 1.75 * k, numW = fs * 2.2, x0 = numW + 6 * s, rw = 22 * k, ix = x0 + 1.5 * k, top = pad + .4 * k
  const yOf = u => top + (U - u) * row, r = n => n.toFixed(1)
  const placing = S.place && S.inv.find(i => i.id === S.place)
  let g = `<rect x="${r(x0)}" y="${r(pad)}" width="${r(rw)}" height="${r(U * row + .8 * k)}" rx="${r(.3 * k)}" fill="var(--rackBody)"/>`
  for (const rx of [x0 + .15 * k, x0 + rw - 1.35 * k]) {
    g += `<rect x="${r(rx)}" y="${r(pad + .2 * k)}" width="${r(1.2 * k)}" height="${r(U * row + .4 * k)}" fill="var(--rail)"/>`
    for (let u = 1; u <= U; u++) g += `<rect x="${r(rx + .45 * k)}" y="${r(yOf(u) + row / 2 - .15 * k)}" width="${r(.3 * k)}" height="${r(.3 * k)}" fill="var(--rackBody)"/>`
  }
  for (let u = 1; u <= U; u++) if (row >= fs + 3 || u % 2) g += `<text x="${r(numW)}" y="${r(yOf(u) + row / 2 + fs * .35)}" text-anchor="end" font-size="${fs}" fill="var(--textMuted)">${u}</text>`
  const taken = u => S.devs.some(d => u >= d.u && u < d.u + def(d).u)
  for (let u = 1; u <= U; u++) if (!taken(u)) {
    const ok = placing && fits(placing.def, u)
    g += `<rect x="${r(ix)}" y="${r(yOf(u) + 1)}" width="${r(19 * k)}" height="${r(row - 2)}" fill="${ok ? 'color-mix(in srgb, var(--success) 22%, transparent)' : 'transparent'}" stroke="${ok ? 'var(--success)' : 'var(--divider)'}" stroke-dasharray="${ok ? '' : '3 3'}"${ok ? attrs({ 'data-act': 'placeAt', 'data-arg': u, style: 'cursor:pointer' }) : ''}><title>U${u}${ok ? ': place here' : ': empty'}</title></rect>`
  }
  const labels = []
  for (const d of S.devs) {
    const f = def(d), y = yOf(d.u + f.u - 1), h = f.u * row, sel = S.sel.dev === d.id
    g += `<g class="dev" data-dev="${d.id}" tabindex="0" role="button" aria-label="${esc(name(d))}, U${d.u}, ${running(d) ? 'running' : 'off'}. Arrow keys move it.">${face(d, ix, y, k)}<rect class="selbox" x="${r(ix - 1)}" y="${r(y)}" width="${r(19 * k + 2)}" height="${r(h)}" rx="3" fill="none" stroke="${sel ? 'var(--primaryText)' : 'none'}" stroke-width="2"/></g>`
    labels.push({ d, y: y + h / 2 })
  }
  const lx = x0 + rw + 16 * s, gap = fs + 5
  labels.sort((a, b) => a.y - b.y).forEach((l, i, a) => { l.ty = Math.max(l.y, i ? a[i - 1].ty + gap : -1e9) })
  for (const l of labels) {
    const st = startProblem(l.d) || !running(l.d) ? 'var(--error)' : 'var(--success)', f = def(l.d)
    g += `<path d="M${r(x0 + rw + 2)} ${r(l.y)} L${r(lx - 6 * s)} ${r(l.ty)}" stroke="var(--border)" fill="none"/><circle cx="${r(lx + 4 * s)}" cy="${r(l.ty)}" r="${r(4 * s)}" fill="${st}"/>`
    g += `<text x="${r(lx + 14 * s)}" y="${r(l.ty + fs * .36)}" font-size="${fs}" fill="var(--text)" data-act="selDev" data-arg="${l.d.id}" style="cursor:pointer">${esc(name(l.d))}<tspan fill="var(--textMuted)"> · U${l.d.u}${f.u > 1 ? '–' + (l.d.u + f.u - 1) : ''}</tspan></text>`
  }
  host.innerHTML = `<svg class="rackview" width="${W}" height="${H}" role="group" aria-label="Rack elevation">${g}<rect class="ghost" visibility="hidden" rx="3" stroke-width="2"/></svg>`
  const svg = host.firstChild, ghost = svg.querySelector('.ghost'); let drag = null
  const uAt = (py, grab) => U - Math.floor((py - top) / row) - grab
  svg.onpointerdown = e => { const g = e.target.closest('.dev'); if (!g || e.button) return; const d = dev(g.dataset.dev), py = e.clientY - svg.getBoundingClientRect().top; drag = { d, y: e.clientY, grab: (d.u + def(d).u - 1) - (U - Math.floor((py - top) / row)), moved: false, to: d.u }; svg.setPointerCapture(e.pointerId) }
  svg.onpointermove = e => {
    if (!drag) return; if (Math.abs(e.clientY - drag.y) > 4) drag.moved = true; if (!drag.moved) return
    const f = def(drag.d), topU = uAt(e.clientY - svg.getBoundingClientRect().top, 0) + drag.grab; drag.to = topU - f.u + 1
    const ok = fits(drag.d.def, drag.to, drag.d.id), clr = ok ? 'var(--success)' : 'var(--error)'
    Object.entries({ x: ix, y: yOf(drag.to + f.u - 1), width: 19 * k, height: f.u * row, stroke: clr, fill: `color-mix(in srgb, ${clr} 25%, transparent)`, visibility: 'visible' }).forEach(([a, v]) => ghost.setAttribute(a, v))
  }
  svg.onpointerup = () => {
    if (!drag) return; const { d, to, moved } = drag; drag = null; ghost.setAttribute('visibility', 'hidden')
    if (!moved) { S.sel.dev = d.id; return render() }
    if (to === d.u) return
    if (fits(d.def, to, d.id)) { d.u = to; S.sel.dev = d.id; render(); toast('good', `Moved ${name(d)}`, `Now at U${to}${def(d).u > 1 ? '–' + (to + def(d).u - 1) : ''}.`) }
    else toast('bad', 'That space is not free', `${name(d)} needs ${def(d).u}U of empty space.`)
  }
  svg.onkeydown = e => { const g = e.target.closest('.dev'); if (!g) return; if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); S.sel.dev = g.dataset.dev; render() } if (e.key === 'ArrowUp' || e.key === 'ArrowDown') { e.preventDefault(); S.sel.dev = g.dataset.dev; A.moveDev(e.key === 'ArrowUp' ? '1' : '-1') } }
}
Object.assign(A, {
  selDev(id) { S.sel.dev = id; render() },
  moveDev(dir) {
    const d = dev(S.sel.dev); if (!d) return
    let to = d.u + +dir; while (to >= 1 && to <= S.rackU && !fits(d.def, to, d.id)) to += +dir   // hop over neighbours to the next free gap
    if (to < 1 || to + def(d).u - 1 > S.rackU) return toast('bad', 'No free space that way', `${name(d)} needs ${def(d).u}U.`)
    d.u = to; render()
  },
  removeDev(id) {
    const d = dev(id), cs = S.contracts.filter(c => c.server === id), cab = S.cables.filter(c => c.a[0] === id || c.b[0] === id)
    confirmBox({ title: `Remove ${name(d)}?`, okKind: 'danger', ok: 'Remove', body: `It goes to Stored items with its parts.<ul>${cab.length ? `<li>${cab.length} cable${cab.length > 1 ? 's' : ''} unplug</li>` : ''}${cs.length ? `<li>${cs.length} contract${cs.length > 1 ? 's end' : ' ends'} and reputation drops</li>` : ''}</ul>`,
      onOk() { S.devs = S.devs.filter(x => x !== d); S.cables = S.cables.filter(c => !cab.includes(c)); S.contracts = S.contracts.filter(c => !cs.includes(c)); if (cs.length) S.rep = Math.max(0, S.rep - 1); S.inv.push({ id: 'inv' + Date.now(), def: d.def, keep: d }); S.sel.dev = null; toast('good', `${name(d)} removed`, 'It is in Stored items.') } })
  },
  placeStart(id) { S.place = S.place === id ? null : id; render() },
  placeAt(u) {
    const it = S.inv.find(i => i.id === S.place); if (!it || !fits(it.def, +u)) return
    const d = it.keep || { id: 'd' + Date.now(), def: it.def, ...(DEFS[it.def].slots ? { psuMode: 'combined', parts: Object.fromEntries(Object.keys(DEFS[it.def].slots).map(t => [t, []])) } : {}) }
    d.u = +u; S.devs.push(d); S.inv = S.inv.filter(i => i !== it); S.place = null; S.sel.dev = d.id; render(); toast('good', `${name(d)} placed at U${u}`, def(d).kind === 'server' ? 'Fit a CPU and power supply before it can start.' : 'Cable it on the Ports page.')
  },
  pickupRack() {
    const out = S.cables.filter(c => dev(c.a[0])?.def in { wall: 1, ant: 1 } || dev(c.b[0])?.def in { wall: 1, ant: 1 }).length
    confirmBox({ title: 'Pick up the whole rack?', okKind: 'danger', ok: 'Pick up', body: `<ul><li>${S.contracts.length} active contracts end</li><li>${out} outside cables unplug</li><li>${fmt.money(S.uncollected)} uncollected is paid to you first</li><li>If you leave it out when you disconnect, the rack is lost</li></ul>`, onOk() { toast('good', 'Rack picked up', 'In game it goes into your ItemStore inventory.') } })
  },
})

/* ===== boot ===== */
function tick() {
  for (const p of Object.values(PAGES)) p.tick?.()
  const pay = income() / 60
  S.uncollected += pay; S.wallet += sum(S.miners, m => m.pay) / 60
  for (const c of S.contracts) c.uptime = Math.max(0, Math.min(100, c.uptime + (c.state === 'ok' ? .004 : -.03)))
  const was = S.breaker
  S.over = !S.breaker && R.total > R.feedW ? S.over + 1 : 0
  if (S.over >= 10) { S.breaker = true; S.over = 0; S.log.push({ t: new Date().toTimeString().slice(0, 5), kind: 'bad', text: 'Breaker tripped: draw went over the feed limit' }) }
  for (const el of document.querySelectorAll('[data-live]')) el.textContent = fmt.money(el.dataset.live === 'wallet' ? S.wallet : S.uncollected)
  if (S.breaker !== was || S.over) render()
  else if (Date.now() % 5000 < 1000) document.querySelectorAll('[data-chart]').forEach(el => !el.matches(':hover') && Chart.cfg[el.dataset.chart] && Chart.draw(el, Chart.cfg[el.dataset.chart]))
}
document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]'); if (!el) return
  if (el.dataset.act === 'modalCancel' && e.target.closest('.modal') && el.classList.contains('overlay')) return
  A[el.dataset.act]?.(el.dataset.arg, el, e)
})
document.addEventListener('change', e => { const el = e.target.closest('[data-change]'); if (el) A[el.dataset.change]?.(el.value, el, e) })
document.addEventListener('input', e => { const el = e.target.closest('[data-input]'); if (el) A[el.dataset.input]?.(el.value, el, e) })
document.addEventListener('keydown', e => {
  if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('tr[data-act], g[data-act]')) { e.preventDefault(); e.target.dispatchEvent(new MouseEvent('click', { bubbles: true })) }
  if (e.key === 'Escape' && S.modal) { S.modal = null; render() }
})
addEventListener('resize', () => { Screen.layout(); mount() })
addEventListener('DOMContentLoaded', () => {
  const bar = document.querySelector('.draftbar')
  bar.addEventListener('change', e => { const t = e.target; if (t.name === 'scale') return; S[t.name] = t.value; render() })
  bar.addEventListener('input', e => { if (e.target.name === 'scale') { S.scale = +e.target.value; e.target.nextElementSibling.textContent = S.scale + '%'; render() } })
  R = sim(); PAGES.overview.tick && (() => { for (let i = 0; i < 31; i++) PAGES.overview.tick() })()
  render(); setInterval(tick, 1000)
})
