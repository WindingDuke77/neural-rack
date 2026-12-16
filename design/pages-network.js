// Ports (patch screen), Topology, Internet. Wrapped so helper names cannot clash with other page files.
;(() => {
'use strict'
const PASSIVE = new Set(['patch', 'blank', 'pdu', 'ups', 'battery', 'display'])
const isExt = d => !!def(d).ext
const speedTag = s => (s >= 1000 ? s / 1000 + 'G' : s + 'M')
const rate = (used, cap) => cap >= 10000
  ? `${+(used / 1000).toFixed(1)} / ${+(cap / 1000).toFixed(1)} Gbps`
  : `${Math.round(used)} / ${Math.round(cap)} Mbps`
const otherEnd = (c, id, i) => (c.a[0] === id && c.a[1] === i ? c.b : c.a)
const portOf = (id, i) => { const d = dev(id); return d && ports(d)[i - 1] }
const endText = ([id, i]) => {
  const d = dev(id), p = portOf(id, i)
  if (!d || !p) return 'Unknown'
  return isExt(d) ? name(d) : p.kind === 'wan' ? `${name(d)} ${plabel(d, p)}` : `${name(d)} port ${plabel(d, p)}`
}
const linkOf = c => (c && R.links[c.k]) || null
const useOf = c => { const L = linkOf(c); return { used: L?.used || 0, cap: L?.cap || c?.cap || 0, n: L?.n || 1 } }
function limitText(c) {
  const pa = portOf(...c.a), pb = portOf(...c.b), cab = CABLES[c.type]
  if (!pa || !pb) return 'Unknown'
  if (cab.max < Math.min(pa.speed, pb.speed)) return `${cab.name} cable`
  if (pa.speed === pb.speed) return 'Port speed at both ends'
  return endText(pa.speed < pb.speed ? c.a : c.b)
}
const allDevs = () => [...S.devs, ...S.ext].filter(d => ports(d).length)
// WAN ports take only the ISP line or 5G antenna, and those plug only into WAN ports.
const wanOK = (d, p, t, q) => isExt(d) ? q.kind === 'wan' && !isExt(t)
  : isExt(t) ? p.kind === 'wan'
  : p.kind !== 'wan' && q.kind !== 'wan'
const cableTypes = (d, t, conn) => Object.keys(CABLES).filter(k => CABLES[k].conn === conn && !(CABLES[k].short && (isExt(d) || isExt(t))))
const freeMatches = (d, p, t) => ports(t).filter(q => !cableAt(t.id, q.i) && q.conn === p.conn && wanOK(d, p, t, q) && cableTypes(d, t, p.conn).length)
const bestCable = (types, speed) => [...types].sort((a, b) => CABLES[a].price - CABLES[b].price).find(k => CABLES[k].max >= speed)
  || types.reduce((a, b) => (CABLES[b].max > CABLES[a].max ? b : a))
const keyActivate = host => { host.onkeydown = e => {
  const el = e.target.closest?.('[data-act]')
  if (el && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); el.dispatchEvent(new MouseEvent('click', { bubbles: true })) }
} }

addCSS(`
.pp-head{display:flex;align-items:center;gap:1.2rem;flex-wrap:wrap}
.pp-head label{display:flex;align-items:center;gap:.8rem}
.pp-face{display:block;width:100%}
.pp-split{display:grid;grid-template-columns:minmax(0,1fr) 40rem;gap:1.6rem;flex:1;min-height:0}
.pp-form{display:flex;flex-direction:column;gap:1.2rem;overflow:auto;min-height:0}
.pp-form label{display:flex;flex-direction:column;gap:.4rem}
.pp-form select{width:100%}
.pp-use{width:20rem}
.pp-use .row{gap:.8rem}
.topo-foot{padding:1rem 1.6rem;border-top:1px solid var(--divider)}
.net-cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(48rem,1fr));gap:1.6rem}
.net-cards .panel{display:flex;flex-direction:column;gap:1.2rem}
.net-modes p{margin-top:.4rem}
`)

/* ===== Ports ===== */
function curDev() {
  const list = allDevs(), d = list.find(x => x.id === S.sel.portDev) || list[0]
  if (d) S.sel.portDev = d.id
  return d
}
function curPort(d) {
  const ps = ports(d), p = ps.find(q => q.i === S.sel.port) || ps[0]
  if (p) S.sel.port = p.i
  return p
}
function patchState(d, p) {
  const key = d.id + ':' + p.i
  let st = S.tab.patch
  if (!st || st.key !== key) st = S.tab.patch = { key, to: null, toPort: null, type: null }
  // devices already cabled to this one first: a parallel cable is the usual fix for a full link
  const linked = new Set(S.cables.flatMap(c => c.a[0] === d.id ? [c.b[0]] : c.b[0] === d.id ? [c.a[0]] : []))
  const targets = allDevs().filter(t => t.id !== d.id && freeMatches(d, p, t).length).sort((a, b) => linked.has(b.id) - linked.has(a.id))
  const t = targets.find(x => x.id === st.to) || targets[0]
  st.to = t?.id
  const qs = t ? freeMatches(d, p, t) : []
  const q = qs.find(x => x.i === st.toPort) || qs[0]
  st.toPort = q?.i
  const types = t ? cableTypes(d, t, p.conn) : []
  st.type = types.includes(st.type) ? st.type : q ? bestCable(types, Math.min(p.speed, q.speed)) : null
  return { st, targets, t, qs, q, types }
}

function connectedForm(d, p, c) {
  const other = otherEnd(c, d.id, p.i), { used, cap, n } = useOf(c), f = cap ? used / cap : 0
  const ext = isExt(d) || isExt(dev(other[0]))
  const rows = [
    ['Connected to', esc(endText(other))],
    ['Cable', esc(CABLES[c.type].name)],
    ['Link speed', fmt.mbps(c.cap)],
    ['Limited by', esc(limitText(c))],
  ]
  if (n > 1) rows.push(['Cables on this link', `${n}, ${fmt.mbps(cap)} together`])
  if (ext && cap < c.cap) rows.push(['Internet plan', `${fmt.mbps(cap)} upload`])
  rows.push(['Traffic', `${rate(used, cap)} · ${fmt.pct(f)}`])
  const hint = f >= .8 && !ext
    ? UI.alert(UI.level(f) || 'warn', 'warn', `This link is ${fmt.pct(f)} full`, 'A second cable between the same two devices adds its speed to this one.')
    : ''
  return `<h2>${esc(endText([d.id, p.i]))}</h2>${UI.status('good', 'Connected')}${UI.kv(rows)}${hint}
    <div class="row">${UI.btn('Unplug', act('patchUnplug'), { kind: 'danger' })}</div>`
}

function freeForm(d, p) {
  const { st, targets, t, qs, q, types } = patchState(d, p)
  const head = `<h2>${esc(endText([d.id, p.i]))}</h2>${UI.status('', 'Free')}`
  if (!targets.length) return head + UI.empty('Nothing to plug in', p.kind === 'wan'
    ? 'WAN ports take the ISP wall port or the 5G antenna, and both are already plugged in.'
    : `No free ${p.conn === 'sfp' ? 'SFP' : 'RJ45'} port is left on any other device.`)
  const opt = (v, label, sel) => `<option value="${esc(v)}"${v === sel ? ' selected' : ''}>${esc(label)}</option>`
  const cab = st.type && CABLES[st.type], speed = q && cab ? Math.min(p.speed, q.speed, cab.max) : 0
  const why = !cab || !q ? '' : cab.max < Math.min(p.speed, q.speed) ? `limited by ${cab.name}`
    : p.speed === q.speed ? 'full port speed' : `limited by ${p.speed < q.speed ? 'this port' : 'the other port'}`
  const broke = cab && S.wallet < cab.price
  return `${head}
    <label><span class="dim small">Connect to</span><select class="entry" data-change="patchTo">${targets.map(x => opt(x.id, name(x), t.id)).join('')}</select></label>
    <label><span class="dim small">Port</span><select class="entry" data-change="patchPort">${qs.map(x => opt(String(x.i), `${plabel(t, x)} · ${speedTag(x.speed)} ${x.conn === 'sfp' ? 'SFP' : 'RJ45'}`, String(q.i))).join('')}</select></label>
    <label><span class="dim small">Cable</span><select class="entry" data-change="patchType">${types.map(k => opt(k, `${CABLES[k].name} · ${fmt.mbps(CABLES[k].max)} · ${fmt.money(CABLES[k].price)}`, st.type)).join('')}</select></label>
    <p>Link speed: <b>${fmt.mbps(speed)}</b> <span class="dim">(${why})</span></p>
    ${broke ? `<p class="bad">Not enough money: the cable costs ${fmt.money(cab.price)}.</p>` : ''}
    <div class="row">${UI.btn(`Connect · ${fmt.money(cab?.price || 0)}`, act('patchConnect'), { kind: 'primary', disabled: !cab || broke })}</div>`
}

PAGES.ports = {
  title: 'Ports', icon: 'ports', fit: true,
  render() {
    const d = curDev()
    if (!d) return UI.empty('No devices with ports', 'Install a gateway, switch or server first.')
    const p = curPort(d), ps = ports(d), inUse = ps.filter(x => cableAt(d.id, x.i)).length
    const opt = x => `<option value="${esc(x.id)}"${x.id === d.id ? ' selected' : ''}>${esc(name(x))}${isExt(x) ? '' : ' · U' + x.u}</option>`
    const inRack = allDevs().filter(x => !isExt(x)), outside = allDevs().filter(isExt)
    const rows = ps.map(q => {
      const c = cableAt(d.id, q.i), u = c ? useOf(c) : null
      return { q, c, u, f: u && u.cap ? u.used / u.cap : 0 }
    })
    const table = UI.table([
      ['Port', r => `<b>${esc(plabel(d, r.q))}</b>`],
      ['Speed', r => `<span class="nowrap">${speedTag(r.q.speed)} ${r.q.conn === 'sfp' ? 'SFP' : 'RJ45'}</span>`],
      ['Connected to', r => r.c ? `<span class="ell">${esc(endText(otherEnd(r.c, d.id, r.q.i)))}</span>` : '<span class="muted">Free</span>'],
      ['Cable', r => r.c ? esc(CABLES[r.c.type].name) : ''],
      ['Use', r => r.c ? `<div class="pp-use"><div class="row"><span class="grow">${UI.meter(r.u.used, r.u.cap, 'Port use')}</span><span class="num nowrap">${fmt.pct(r.f)}</span></div><div class="sub num">${rate(r.u.used, r.u.cap)}</div></div>` : ''],
    ], rows, { act: 'selPort', key: r => r.q.i, sel: S.sel.port })
    const c = cableAt(d.id, p.i)
    return `<div class="pp-head">
        <label><span class="dim">Device</span><select class="entry" data-change="portDev">
          <optgroup label="In the rack">${inRack.map(opt).join('')}</optgroup>
          ${outside.length ? `<optgroup label="Outside the rack">${outside.map(opt).join('')}</optgroup>` : ''}
        </select></label>
        <span class="dim">${ps.length} ports · ${inUse} in use · click a port to patch it</span>
      </div>
      <div class="panel"><div class="pp-face" data-face></div></div>
      <div class="pp-split">
        <div class="panel flush"><div class="phead"><h2>Ports on ${esc(name(d))}</h2></div><div class="scroll">${table}</div></div>
        <div class="panel pp-form">${c ? connectedForm(d, p, c) : freeForm(d, p)}</div>
      </div>`
  },
  mount(root) {
    const host = root.querySelector('[data-face]'), d = curDev()
    if (!host || !d) return
    const W = host.clientWidth, u = def(d).u || 1
    const k = Math.min(W / 19.4, 220 * Screen.s / (u * 1.75)), h = u * 1.75 * k
    host.style.height = h + 'px'
    host.innerHTML = `<svg width="${W}" height="${h}" role="group" aria-label="Front of ${esc(name(d))}">${face(d, (W - 19 * k) / 2, 0, k, { ports: true, selPort: S.sel.port })}</svg>`
    keyActivate(host)
  },
}

Object.assign(A, {
  portDev(v) { S.sel.portDev = v; S.sel.port = ports(dev(v))[0]?.i; render() },
  selPort(i) { S.sel.port = +i; render() },
  patchTo(v) { S.tab.patch.to = v; S.tab.patch.toPort = null; S.tab.patch.type = null; render() },
  patchPort(v) { S.tab.patch.toPort = +v; S.tab.patch.type = null; render() },
  patchType(v) { S.tab.patch.type = v; render() },
  patchConnect() {
    const d = curDev(), p = curPort(d), { st, t, q } = patchState(d, p), cab = CABLES[st.type]
    const fail = msg => toast('bad', 'Cannot connect', msg)
    if (cableAt(d.id, p.i)) return fail('This port already has a cable.')
    if (!t || !q || cableAt(t.id, q.i)) return fail('The other port is not free.')
    if (q.conn !== p.conn || !wanOK(d, p, t, q)) return fail('These two ports do not take the same plug.')
    if (!cab || !cableTypes(d, t, p.conn).includes(st.type)) return fail('That cable does not fit these ports.')
    if (S.wallet < cab.price) return fail(`The cable costs ${fmt.money(cab.price)}.`)
    S.wallet -= cab.price
    S.cables.push({ a: [d.id, p.i], b: [t.id, q.i], type: st.type })
    S.tab.patch = null
    toast('good', 'Cable connected', `${endText([d.id, p.i])} ↔ ${endText([t.id, q.i])}, ${cab.name}`)
    render()
  },
  patchUnplug() {
    const d = curDev(), p = curPort(d), c = cableAt(d.id, p.i)
    if (!c) return
    const other = otherEnd(c, d.id, p.i)
    confirmBox({
      title: `Unplug ${endText([d.id, p.i])}?`,
      body: `The ${esc(CABLES[c.type].name)} cable to ${esc(endText(other))} is removed. Anything that only reaches the network through it goes offline.`,
      ok: 'Unplug', okKind: 'danger',
      onOk() {
        S.cables = S.cables.filter(x => x !== c)
        toast('good', 'Cable unplugged', `${endText([d.id, p.i])} is free.`)
        render()
      },
    })
  },
})

/* ===== Topology ===== */
function topoGraph() {
  const nodes = [...S.devs, ...S.ext].filter(d => !PASSIVE.has(def(d).kind) && ports(d).length)
  const ids = new Set(nodes.map(d => d.id)), adj = {}
  for (const c of S.cables) {
    const [a, b] = [c.a[0], c.b[0]]
    if (ids.has(a) && ids.has(b) && a !== b) { (adj[a] ||= new Set()).add(b); (adj[b] ||= new Set()).add(a) }
  }
  const gw = S.devs.find(d => def(d).kind === 'gateway'), lvl = {}
  if (gw) {
    lvl[gw.id] = 2
    const q = [gw.id]
    while (q.length) {
      const x = q.shift()
      for (const y of adj[x] || []) if (!(y in lvl)) {
        const ext = isExt(dev(y))
        lvl[y] = ext ? 1 : lvl[x] + 1
        if (!ext) q.push(y)
      }
    }
  }
  return { nodes, gw, lvl, loose: nodes.filter(d => !(d.id in lvl)) }
}
function nodeStatus(d) {
  if (isExt(d)) {
    const w = R.wans.find(x => x.e.id === d.id)
    return !w?.c ? ['', 'Not plugged in'] : S.wanDown[d.id] ? ['bad', 'Down'] : R.active.includes(w) ? ['good', 'Active'] : ['', 'Standby']
  }
  if (S.restarting?.[d.id]) return ['warn', 'Restarting']
  if (S.breaker) return ['bad', 'No power']
  if (startProblem(d)) return ['bad', 'Will not start']
  return ['good', 'Running']
}
const DOT = { good: 'var(--success)', warn: 'var(--warn)', bad: 'var(--error)', '': 'var(--textMuted)' }
const LINE = { '': 'var(--series1)', warn: 'var(--warn)', bad: 'var(--error)' }

PAGES.topology = {
  title: 'Topology', icon: 'topology', fit: true,
  render() {
    const g = topoGraph()
    if (!g.gw) return `<div class="panel grow">${UI.empty('No gateway in this rack', 'Buy a gateway in the Shop and cable your switches to it.')}</div>`
    const legend = UI.legend([
      { name: 'Under 80% full', color: 'var(--series1)' }, { name: '80% or more', color: 'var(--warn)' },
      { name: 'Full', color: 'var(--error)' }, { name: 'Idle', color: 'var(--textMuted)' },
    ])
    const loose = g.loose.length
      ? `<div class="topo-foot small"><span class="warn">Not connected to the gateway:</span> ${g.loose.map(d => esc(name(d))).join(', ')}</div>` : ''
    return `<div class="panel flush grow">
      <div class="phead"><h2>Network map</h2>${legend}<span class="dim small nowrap">Thick line: 2 or more cables</span></div>
      <div class="topo" data-topo></div>${loose}</div>`
  },
  mount(root) {
    const host = root.querySelector('[data-topo]')
    if (!host) return
    const g = topoGraph(), s = Screen.s, W = host.clientWidth, H = host.clientHeight
    const fs = Math.max(12, 13 * s), fsT = Math.max(12, 12 * s), pad = 16 * s, gap = 12 * s
    const nodeH = Math.round(fs * 1.3 + fsT * 1.3 + 18 * s)
    const rows = []
    for (const d of g.nodes) if (d.id in g.lvl) (rows[g.lvl[d.id]] ||= []).push(d)
    const extUp = (rows[1] || []).filter(d => R.wans.find(w => w.e.id === d.id)?.c)
    rows[0] = extUp.length ? [{ id: 'net', net: true }] : []
    const maxL = rows.length - 1, step = (H - 2 * pad - nodeH) / Math.max(1, maxL), pos = {}
    for (let L = 0; L <= maxL; L++) {
      const row = rows[L] || []
      const bary = d => {
        const xs = S.cables.filter(c => c.a[0] === d.id || c.b[0] === d.id).map(c => pos[c.a[0] === d.id ? c.b[0] : c.a[0]]).filter(Boolean).map(p => p.x)
        return xs.length ? sum(xs) / xs.length : W / 2
      }
      row.sort((a, b) => bary(a) - bary(b) || (b.u || 0) - (a.u || 0))
      const n = row.length, w = Math.min(190 * s, (W - 2 * pad - (n - 1) * gap) / Math.max(1, n))
      row.forEach((d, i) => { pos[d.id] = { x: pad + (W - 2 * pad) * (i + .5) / n, y: pad + L * step, w } })
    }
    const fit = (t, w, f) => { const m = Math.floor((w - 20 * s) / (f * .56)); return t.length > m ? t.slice(0, Math.max(1, m - 1)) + '…' : t }
    let edges = '', chips = []
    const curve = (A, B, col, wid, dash, label) => {
      const [up, lo] = A.y <= B.y ? [A, B] : [B, A]
      const x1 = up.x, y1 = up.y + nodeH, x2 = lo.x, y2 = lo.y, ym = (y1 + y2) / 2
      edges += up.y === lo.y
        ? `<line x1="${x1}" y1="${up.y + nodeH / 2}" x2="${x2}" y2="${lo.y + nodeH / 2}" stroke="${col}" stroke-width="${wid}"${dash ? ' stroke-dasharray="5 4"' : ''}/>`
        : `<path d="M${x1} ${y1}C${x1} ${ym} ${x2} ${ym} ${x2} ${y2}" fill="none" stroke="${col}" stroke-width="${wid}"${dash ? ' stroke-dasharray="5 4"' : ''}/>`
      // label at t=.75 sits near the lower node, which spreads chips of one parent apart
      const cx = up.y === lo.y ? (x1 + x2) / 2 : x1 * .156 + x2 * .844, cy = up.y === lo.y ? up.y + nodeH / 2 : y1 + (y2 - y1) * .84
      chips.push({ x: cx, y: cy, text: label, w: label.length * fsT * .56 + 14 * s, h: fsT + 8 * s })
    }
    for (const L of Object.values(R.links)) {
      if (L.k === 'net' || !pos[L.a] || !pos[L.b]) continue
      const used = L.used || 0, f = L.cap ? used / L.cap : 0, lv = UI.level(f)
      const col = used > 0 ? LINE[lv] : 'var(--textMuted)'
      curve(pos[L.a], pos[L.b], col, (L.n > 1 ? 4 : 2) * Math.max(1, s), false,
        rate(used, L.cap) + (L.n > 1 ? ` · ${L.n} cables` : '') + (lv === 'bad' ? ' · full' : ''))
    }
    if (pos.net) for (const d of extUp) {
      const w = R.wans.find(x => x.e.id === d.id), down = S.wanDown[d.id], on = R.active.includes(w)
      curve(pos.net, pos[d.id], down ? 'var(--error)' : on ? 'var(--series1)' : 'var(--textMuted)', 2 * Math.max(1, s), !on,
        down ? 'Down' : on ? `Active · ${rate(w.used, w.up)}` : 'Standby')
    }
    chips.sort((a, b) => a.y - b.y || a.x - b.x)
    const placed = []
    for (const c of chips) {
      for (let tries = 0; tries < 6 && placed.some(o => Math.abs(o.x - c.x) < (o.w + c.w) / 2 + 4 * s && Math.abs(o.y - c.y) < (o.h + c.h) / 2 + 2 * s); tries++) c.y += c.h + 3 * s
      placed.push(c)
    }
    const chipSvg = placed.map(c => `<rect x="${c.x - c.w / 2}" y="${c.y - c.h / 2}" width="${c.w}" height="${c.h}" rx="${4 * s}" fill="var(--panel)" stroke="var(--divider)"/><text x="${c.x}" y="${c.y + fsT * .35}" text-anchor="middle">${esc(c.text)}</text>`).join('')
    let nodes = ''
    for (const [id, p] of Object.entries(pos)) {
      const x = p.x - p.w / 2, y = p.y
      if (id === 'net') {
        nodes += `<g class="n" data-act="nav" data-arg="internet" tabindex="0" role="button" aria-label="Internet, ${fmt.mbps(R.netCap)} upload. Open Internet page">
          <rect x="${x}" y="${y}" width="${p.w}" height="${nodeH}" rx="${6 * s}" fill="var(--panelAlt)" stroke="var(--border)"/>
          <text class="t" x="${x + 10 * s}" y="${y + 8 * s + fs}">Internet</text>
          <text x="${x + 10 * s}" y="${y + 12 * s + fs + fsT}">${esc(fit(`${fmt.mbps(R.netCap)} upload`, p.w, fsT))}</text></g>`
        continue
      }
      const d = dev(id), [k, word] = nodeStatus(d), model = def(d).name, sub = `${model === name(d) ? '' : model + ' · '}${word}`
      nodes += `<g class="n" data-act="topoOpen" data-arg="${esc(id)}" tabindex="0" role="button" aria-label="${esc(name(d))}, ${esc(model)}, ${word}. Open ports">
        <rect x="${x}" y="${y}" width="${p.w}" height="${nodeH}" rx="${6 * s}" fill="var(--panelAlt)" stroke="var(--border)"/>
        <text class="t" x="${x + 10 * s}" y="${y + 8 * s + fs}">${esc(fit(name(d), p.w, fs))}</text>
        <circle cx="${x + 10 * s + 4 * s}" cy="${y + 12 * s + fs + fsT * .65}" r="${4 * s}" fill="${DOT[k]}"/>
        <text x="${x + 22 * s}" y="${y + 12 * s + fs + fsT}">${esc(fit(sub, p.w - 12 * s, fsT))}</text></g>`
    }
    host.innerHTML = `<svg role="img" aria-label="Network map">${edges}${chipSvg}${nodes}</svg>`
    keyActivate(host)
  },
}
A.topoOpen = id => { S.sel.portDev = id; S.sel.port = ports(dev(id))[0]?.i; A.nav('ports') }

/* ===== Internet ===== */
PAGES.internet = {
  title: 'Internet', icon: 'internet',
  render() {
    const gw = R.gw
    let top = ''
    if (!gw) top = UI.alert('bad', 'warn', 'No gateway is running', 'Nothing in this rack can reach the internet. Fit a gateway and plug the WAN lines into it.', UI.btn('Shop', act('nav', 'shop'), { kind: 'sm' }))
    else if (R.route < R.netCap) top = UI.alert('warn', 'warn', 'The gateway is the bottleneck',
      `${esc(name(gw))} routes at most ${fmt.mbps(R.route)}${S.scan ? ' with threat scanning on' : ''}, but your lines give ${fmt.mbps(R.netCap)} of upload. `
      + (S.scan ? `Turning scanning off raises its limit to ${fmt.mbps(def(gw).route[0])}, or a firewall appliance can do the scanning instead.` : 'A faster gateway raises the limit.'),
      UI.btn('Security', act('nav', 'security'), { kind: 'sm' }))

    const cards = R.wans.map(w => {
      const e = w.e, p = w.plan, sig = p.wireless ? S.signal : 1, down = S.wanDown[e.id]
      const [sk, sw] = !w.c ? ['', 'Not plugged in'] : down ? ['bad', 'Down'] : R.active.includes(w) ? ['good', 'Active'] : ['', 'Standby']
      const gp = w.c && gw && ports(gw)[w.gwPort - 1]
      const rows = [
        ['Plan', esc(p.name)],
        ['Plan speed', `${fmt.mbps(p.down * sig)} down / ${fmt.mbps(p.up * sig)} up`],
        ['Bill', `${fmt.money(p.bill)} per 5 min`],
        ['Faults', esc(p.fault)],
        ['Gateway port', w.c && gp ? `${esc(plabel(gw, gp))} · ${esc(CABLES[w.c.type].name)}, ${fmt.mbps(w.c.cap)}` : 'Not plugged in'],
      ]
      const portCap = w.c && p.up * sig > w.c.cap
        ? `<p class="warn small">Limited by the ${fmt.mbps(w.c.cap)} gateway port. ${esc(p.name)} needs a faster WAN port for full speed.</p>` : ''
      const use = w.up
        ? `<div class="col"><div class="row"><span class="grow">${UI.meter(w.used, w.up, 'Upload use')}</span><span class="num nowrap">${fmt.pct(w.used / w.up)}</span></div><span class="dim small num">${rate(w.used, w.up)} upload</span></div>`
        : '<span class="dim small">No upload available</span>'
      const signal = p.wireless
        ? `<div class="col"><div class="row"><span class="nowrap">Signal ${fmt.pct(S.signal)}</span><span class="grow">${UI.meter(S.signal, 1, 'Signal strength', S.signal < .4 ? 'bad' : S.signal < .7 ? 'warn' : '')}</span></div>
           <span class="dim small">Speed follows how much open sky the antenna sees. Mount it higher or outdoors for more.</span></div>` : ''
      return `<div class="panel">
        <div class="phead" style="margin:0"><h2>WAN ${w.n} · ${esc(name(e))}</h2>${UI.status(sk, sw)}</div>
        ${UI.kv(rows)}${portCap}${signal}${use}
        <div class="row">${UI.btn(down ? 'Restore line' : 'Simulate outage', act('wanToggle', e.id), { kind: 'sm', disabled: !w.c })}</div></div>`
    }).join('')

    const modes = [['failover', 'Failover', 'Uses WAN 1 only. The next working line takes over when it goes down.'],
      ['balance', 'Load balance', 'Uses every working line at once, so their upload adds up.']]
    const modePanel = `<div class="panel net-modes"><div class="phead"><h2>How the lines are used</h2>${UI.seg(modes.map(m => [m[0], m[1]]), S.wanMode, 'wanMode')}</div>
      ${modes.map(m => `<p class="${m[0] === S.wanMode ? '' : 'dim'}"><b>${m[1]}${m[0] === S.wanMode ? ' (in use)' : ''}.</b> ${m[2]}</p>`).join('')}</div>`

    const planRows = Object.entries(PLANS).map(([key, p]) => ({ key, p }))
    const plans = UI.table([
      ['Plan', r => `${esc(r.p.name)}${r.p.wireless ? '<div class="sub">Wireless, speed follows signal</div>' : ''}`],
      ['Down', r => fmt.mbps(r.p.down), 'r'],
      ['Up', r => fmt.mbps(r.p.up), 'r'],
      ['Bill per 5 min', r => fmt.money(r.p.bill), 'r'],
      ['Faults', r => esc(r.p.fault)],
      ['', r => S.ext.map((e, i) => ({ e, n: i + 1 })).filter(x => (def(x.e).kind === 'antenna') === !!r.p.wireless)
        .map(x => S.plans[x.e.id] === r.key
          ? UI.btn(`On WAN ${x.n}`, null, { kind: 'sm', disabled: true })
          : UI.btn(`Use on WAN ${x.n}`, act('wanPlan', `${x.e.id}:${r.key}`), { kind: 'sm' })).join(' '), 'r'],
    ], planRows)

    return `${top}<div class="net-cards">${cards}</div>${modePanel}
      <div class="panel flush"><div class="phead"><h2>Broadband plans</h2><span class="dim small">Billed every 5 minutes. Hosting uses upload.</span></div>${plans}</div>`
  },
}

Object.assign(A, {
  wanMode(v) { S.wanMode = v; render() },
  wanToggle(id) {
    S.wanDown[id] = !S.wanDown[id]
    const n = S.ext.findIndex(e => e.id === id) + 1
    toast(S.wanDown[id] ? 'warn' : 'good', S.wanDown[id] ? `WAN ${n} is down` : `WAN ${n} is back`,
      S.wanDown[id] ? (S.wanMode === 'failover' ? 'Traffic moves to the next working line.' : 'Only the other lines carry traffic now.') : 'The line carries traffic again.')
    render()
  },
  wanPlan(arg) {
    const [id, key] = arg.split(':'), n = S.ext.findIndex(e => e.id === id) + 1
    if (!PLANS[key] || !dev(id)) return
    S.plans[id] = key
    toast('good', 'Plan changed', `WAN ${n} now uses ${PLANS[key].name}. ${fmt.money(PLANS[key].bill)} per 5 minutes from the next bill.`)
    render()
  },
})
})()
