// Power, Contracts, Security and Pentest pages. Built only on the CORE_API.md contract.
// IIFE: helpers below stay private so they cannot clash with app.js or other page files.
;(() => {
'use strict'

addCSS(`
.opsgrid { display: grid; gap: 1.6rem; grid-template-columns: minmax(0, 1.7fr) minmax(0, 1fr); align-items: start; }
.outcomes { display: grid; gap: 1.6rem; grid-template-columns: repeat(3, minmax(0, 1fr)); }
.outcomes .panel { display: flex; flex-direction: column; gap: 1rem; box-shadow: inset 0 0 0 1px var(--border); }
.outcomes .panel .btn { margin-top: auto; align-self: flex-start; }
.flow { display: grid; grid-template-columns: 12rem minmax(0, 1fr) 16rem; gap: 1.2rem; align-items: center; padding: 1rem 0; border-bottom: 1px solid var(--divider); }
.flow:last-child { border: 0; }
td .seg button { height: 2.6rem; padding: 0 .9rem; font-size: var(--f-small); }
td select.entry { height: 3rem; max-width: 16rem; }
`)

const clock = () => new Date().toTimeString().slice(0, 5)
const log = (kind, text) => S.log.push({ t: clock(), kind, text })
const isServer = d => def(d).kind === 'server'
const uRange = d => def(d).u > 1 ? `U${d.u}–${d.u + def(d).u - 1}` : `U${d.u}`
const room = d => { const c = capacity(d), u = usedBy(d); return { cpu: c.cpu - u.cpu, ram: c.ram - u.ram, gpu: c.gpu - u.gpu, disk: c.disk - u.disk } }
const fitsOn = (c, d) => { const r = room(d); return running(d) && r.cpu >= c.cores && r.ram >= c.ram && r.gpu >= c.gu && r.disk >= c.tb }
const NEEDS = [['gu', 'gpu', 'GPU power'], ['cores', 'cpu', 'cores'], ['ram', 'ram', 'GB RAM'], ['tb', 'disk', 'TB']]
const mmss = s => { s = Math.round(s); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}` }

function devStatus(d) {
  if (S.breaker) return ['bad', 'Off: breaker tripped']
  if (S.restarting?.[d.id]) return ['warn', 'Restarting']
  const why = startProblem(d)
  return why ? ['bad', 'Will not start: ' + why] : ['good', 'On']
}

/* ================= Power ================= */
PAGES.power = {
  title: 'Power', icon: 'power', hist: [],
  seed() { if (!this.hist.length) for (let i = 0; i < 31; i++) this.hist.push(R.total * (.94 + .05 * Math.sin(i / 2.5))) },
  // draft: one tick stands in for one minute, so the 30-point history reads as "30 min"
  tick() {
    if (!R) return
    this.seed(); this.hist.push(R.total); this.hist.shift()
    const el = document.querySelector('[data-chart=power]')
    if (el && !el.matches(':hover')) { Object.assign(Chart.cfg.power, this.scale()); Chart.draw(el, Chart.cfg.power) }
  },
  scale() { return { max: Math.ceil(Math.max(R.feedW, ...this.hist) * 1.1 / 500) * 500, limit: R.feedW, limitLabel: `Feed limit ${fmt.w(R.feedW)}` } },
  render() {
    this.seed()
    const f = R.total / R.feedW, head = R.feedW - R.total
    const ups = !R.ups ? 'No UPS' : R.total ? fmt.mins(R.ups / R.total * 60) : '—'
    const hasPdu = S.devs.some(d => def(d).kind === 'pdu')
    const rows = [...R.pw].sort((a, b) => b.d.u - a.d.u)
    const alert = S.breaker
      ? UI.alert('bad', 'warn', 'Breaker tripped: every device is off', `The rack drew more than ${fmt.w(R.feedW)} for 10 seconds. Remove load or upgrade the feed, then reset.`, UI.btn('Reset breaker', act('resetBreaker'), { kind: 'danger' }))
      : f >= .8 ? UI.alert(f >= .98 ? 'bad' : 'warn', 'warn', `Rack power at ${fmt.pct(f)} of the ${S.feed} A feed`, `Only ${fmt.w(Math.max(0, head))} left. Going over 100% for 10 seconds trips the breaker.`) : ''
    const feedOpts = Object.keys(FEEDS).map(Number).map(a => [a, `${a} A`])
    return `
      ${alert}
      <div class="panel"><div class="stats">
        ${UI.stat(fmt.w(R.total), 'Draw now')}
        ${UI.stat(`${S.feed} A`, `Feed limit, ${fmt.w(R.feedW)}`)}
        ${UI.stat(fmt.w(Math.max(0, head)), 'Headroom', UI.level(f) && (f >= .98 ? 'bad' : 'warn'))}
        ${UI.stat(ups, 'UPS runtime at this draw')}
        ${UI.stat(fmt.money(bills().power), 'Power cost per hour')}
      </div></div>
      <div class="opsgrid">
        <div class="panel"><div class="phead"><h2>Power draw</h2>${UI.legend([{ name: 'Rack draw', color: 'var(--series1)' }])}</div>
          ${UI.chart('power', { series: [{ name: 'Rack draw', color: 'var(--series1)', data: this.hist }], fmt: fmt.w, span: 30, ...this.scale() })}</div>
        <div class="panel col"><div class="phead"><h2>Rack feed</h2></div>
          ${UI.seg(feedOpts, S.feed, 'setFeed')}
          ${UI.kv(feedOpts.map(([a]) => [`${a} A, ${fmt.w(FEEDS[a][0])}`, a === S.feed ? 'Current' : FEEDS[a][1] > FEEDS[S.feed][1] ? fmt.money(FEEDS[a][1] - FEEDS[S.feed][1]) : 'Free']))}
          <p class="dim small">Going over 100% of the feed for 10 seconds trips the breaker and turns off every device. A UPS keeps the rack running through mains cuts, not through a tripped breaker.</p>
        </div>
      </div>
      <div class="panel flush">
        <div class="phead"><h2>Devices</h2><span class="dim small">${hasPdu ? 'When near the limit, the Smart PDU switches off Low priority devices first.' : 'Priority only takes effect with a Smart PDU fitted.'}</span></div>
        <div class="scroll">${UI.table([
          ['U', x => `<span class="code nowrap">${uRange(x.d)}</span>`],
          ['Device', x => `<div class="ell">${esc(name(x.d))}</div><div class="sub">${esc(def(x.d).name)}</div>`],
          ['Status', x => UI.status(...devStatus(x.d))],
          ['Priority', x => x.full ? UI.seg([['high', 'High'], ['normal', 'Normal'], ['low', 'Low']].map(([v, l]) => [`${x.d.id}:${v}`, l]), `${x.d.id}:${x.d.prio || 'normal'}`, 'setPrio') : '<span class="muted">No draw</span>'],
          ['Draw now', x => fmt.w(x.now), 'r'],
          ['Full load', x => fmt.w(x.full), 'r'],
          ['Supplies', x => isServer(x.d) ? `${fmt.w(psuW(x.d))} <span class="dim">${(x.d.parts?.psu?.length || 0) > 1 ? x.d.psuMode : 'single'}</span>` : '<span class="muted">—</span>'],
          ['Share', x => `<div class="row">${UI.meter(x.now, R.total, 'Share of rack draw', '')}<span class="num small dim">${fmt.pct(R.total ? x.now / R.total : 0)}</span></div>`],
        ], rows)}</div>
      </div>`
  },
  mount(root) { Chart.mount(root) },
}

Object.assign(A, {
  resetBreaker() { S.breaker = false; log('good', 'Breaker reset'); toast('good', 'Breaker reset', 'Devices are starting again.'); render() },
  setPrio(arg) { const [id, p] = arg.split(':'); dev(id).prio = p; render() },
  setFeed(arg) {
    const to = Number(arg), cost = FEEDS[to][1] - FEEDS[S.feed][1]
    if (to === S.feed) return
    if (cost <= 0) {
      const trips = R.total > FEEDS[to][0]
      return confirmBox({ title: `Change to a ${to} A feed?`, body: trips ? `Your rack draws ${fmt.w(R.total)} but a ${to} A feed gives ${fmt.w(FEEDS[to][0])}. The breaker will trip within 10 seconds.` : `The limit drops to ${fmt.w(FEEDS[to][0])}. No refund.`,
        ok: 'Change feed', okKind: trips ? 'danger' : 'primary', onOk: () => { S.feed = to; log('warn', `Feed changed to ${to} A`); render() } })
    }
    if (S.wallet < cost) return toast('bad', 'Not enough money', `A ${to} A feed costs ${fmt.money(cost)}.`)
    confirmBox({ title: `Upgrade to a ${to} A feed?`, body: `Costs ${fmt.money(cost)}. The limit rises to ${fmt.w(FEEDS[to][0])}.`, ok: `Pay ${fmt.money(cost)}`, okKind: 'primary',
      onOk: () => { S.wallet -= cost; S.feed = to; log('good', `Feed upgraded to ${to} A`); toast('good', `Feed upgraded to ${to} A`); render() } })
  },
})

/* ================= Contracts ================= */
function contractStatus(c) {
  if (c.state === 'ok') return ['good', 'Paying']
  if (c.state === 'slow') return ['warn', `Slow: ${fmt.pct(Math.min(...c.flows.map(f => f.got / f.need)))} of bandwidth`]
  const srv = dev(c.server)
  const why = !srv ? 'server removed' : !running(srv) ? (S.breaker ? 'breaker tripped' : S.restarting?.[srv.id] ? 'server restarting' : startProblem(srv) || 'server off')
    : (c.flows || []).find(f => !f.path)?.to === 'nas' ? 'no route to the NAS' : 'no route to the internet'
  return ['bad', 'Offline: ' + why]
}
const needsText = c => `<div class="nowrap">${c.cores} cores · ${c.ram} GB${c.gu ? ` · ${c.gu} GPU` : ''}</div><div class="sub nowrap">${c.tb} TB · up ${fmt.mbps(c.up)}${c.nas ? ` · NAS ${fmt.mbps(c.nas)}` : ''}</div>`
const who = c => `<div class="ell">${esc(c.who)}</div><div class="sub">${esc(c.type)}</div>`

function offerFit(o) {
  if (o.lockRep > S.rep) return { reason: `Needs reputation ${o.lockRep}` }
  const srvs = S.devs.filter(d => isServer(d) && running(d))
  const ok = srvs.filter(d => fitsOn(o, d))
  if (ok.length) return { ok }
  for (const [need, cap, unit] of NEEDS) {
    const best = Math.max(0, ...srvs.map(d => room(d)[cap]))
    if (best < o[need]) return { reason: `Needs ${o[need]} ${unit}, best server has ${best} free` }
  }
  return { reason: 'No server fits all needs at once' }
}

PAGES.contracts = {
  title: 'Contracts', icon: 'contracts',
  render() {
    S.tab.contracts ||= 'active'; S.tab.offerSrv ||= {}
    const paying = S.contracts.filter(c => c.state === 'ok').length, tab = S.tab.contracts
    const head = `<div class="panel"><div class="stats">
      ${UI.stat(`${S.rep} of 5`, 'Reputation')}
      ${UI.stat(`${paying} of ${S.contracts.length}`, 'Contracts paying', paying < S.contracts.length ? 'warn' : '')}
      ${UI.stat(fmt.money(income()), 'Income per minute')}
      ${UI.stat(fmt.money(income() * 60), 'Income per hour')}
    </div></div>
    ${UI.tabs([['active', `Active (${S.contracts.length})`], ['offers', `Offers (${S.offers.length})`]], tab, 'contractTab')}`
    return head + (tab === 'active' ? this.active() : this.offers())
  },
  active() {
    if (!S.contracts.length) return `<div class="panel">${UI.empty('No active contracts', 'Accept an offer to start earning.')}</div>`
    const c = S.contracts.find(x => x.id === S.sel.contract)
    return `<div class="panel flush"><div class="scroll">${UI.table([
      ['Customer', who],
      ['Server', x => esc(dev(x.server) ? name(dev(x.server)) : '—')],
      ['Needs', needsText],
      ['Status', x => UI.status(...contractStatus(x))],
      ['Uptime', x => `<span class="num ${x.uptime < x.target ? 'bad' : ''}">${x.uptime.toFixed(1)}%</span><div class="sub">target ${x.target}%</div>`, 'r'],
      ['Time left', x => fmt.mins(x.left), 'r'],
      ['Pay', x => `${fmt.money(x.pay)}/min`, 'r'],
    ], S.contracts, { act: 'selContract', key: x => x.id, sel: S.sel.contract })}</div></div>
    ${c ? this.detail(c) : `<div class="panel">${UI.empty('Select a contract', 'Its bandwidth, bottleneck and options show here.')}</div>`}`
  },
  detail(c) {
    const moves = S.devs.filter(d => isServer(d) && d.id !== c.server && fitsOn(c, d))
    const flows = (c.flows || []).map(f => {
      const ok = f.got >= f.need * .95
      return `<div class="flow"><span>${f.to === 'net' ? 'Internet upload' : 'Traffic to NAS'}</span>
        <div class="col" style="gap:.4rem">${UI.meter(f.got, f.need, 'Bandwidth received', ok ? '' : 'bad')}
          <span class="small ${ok ? 'dim' : 'bad'}">${!f.path ? 'No route' : f.neck ? 'Limited by ' + esc(neckText(f.neck)) : 'Full speed'}</span></div>
        <span class="num right">${fmt.mbps(f.got)} of ${fmt.mbps(f.need)}</span></div>`
    }).join('')
    return `<div class="opsgrid">
      <div class="panel"><div class="phead"><h2>${esc(c.who)}</h2>${UI.status(...contractStatus(c))}</div>
        ${flows || '<p class="dim">This contract needs no bandwidth.</p>'}
        <p class="dim small" style="margin-top:1rem">Under 95% of its bandwidth counts as down: it stops paying and its uptime falls.</p></div>
      <div class="panel col"><div class="phead"><h2>Options</h2></div>
        ${UI.kv([['Type', esc(c.type)], ['Server', dev(c.server) ? esc(name(dev(c.server))) : '—'], ['Pay', `${fmt.money(c.pay)}/min`], ['Uptime', `${c.uptime.toFixed(1)}% of ${c.target}%`], ['Time left', fmt.mins(c.left)]])}
        ${moves.length ? `<select class="entry" data-change="moveContract" aria-label="Move to server"><option value="">Move to another server…</option>${moves.map(d => `<option value="${d.id}">${esc(name(d))}</option>`).join('')}</select>`
          : '<p class="dim small">No other server has room for it.</p>'}
        ${UI.btn('Cancel contract', act('cancelContract', c.id), { kind: 'danger' })}
      </div></div>`
  },
  offers() {
    if (!S.offers.length) return `<div class="panel">${UI.empty('No offers right now', 'New customers arrive every few minutes.')}</div>`
    const netLoad = R.links.net?.load || 0
    return `<div class="panel flush"><div class="scroll">${UI.table([
      ['Customer', who],
      ['Needs', needsText],
      ['Pay', o => `${fmt.money(o.pay)}/min`, 'r'],
      ['Length', o => fmt.mins(o.len), 'r'],
      ['Server', o => {
        const f = offerFit(o)
        if (!f.ok) return `<span class="dim">${esc(f.reason)}</span>`
        const after = netLoad + o.up
        const warn = !R.netCap ? 'No internet connection' : after > R.netCap ? `Upload would be ${fmt.pct(after / R.netCap)} of your internet (${fmt.mbps(R.netCap)})` : ''
        return `<div class="row">
          <select class="entry" data-change="pickOfferSrv" data-offer="${o.id}" aria-label="Server for ${esc(o.who)}">${f.ok.map(d => `<option value="${d.id}"${S.tab.offerSrv[o.id] === d.id ? ' selected' : ''}>${esc(name(d))}</option>`).join('')}</select>
          ${UI.btn('Accept', act('acceptOffer', o.id), { kind: 'primary sm' })}</div>${warn ? `<div class="small warn" style="margin-top:.4rem">${warn}</div>` : ''}`
      }],
    ], S.offers)}</div></div>`
  },
}

Object.assign(A, {
  contractTab(t) { S.tab.contracts = t; render() },
  selContract(id) { S.sel.contract = id; render() },
  moveContract(to) {
    const c = S.contracts.find(x => x.id === S.sel.contract)
    if (!c || !to) return
    const from = name(dev(c.server)); c.server = to
    log('good', `${c.who} moved from ${from} to ${name(dev(to))}`); toast('good', `Moved ${c.who}`, `Now on ${name(dev(to))}.`); render()
  },
  cancelContract(id) {
    const c = S.contracts.find(x => x.id === id)
    confirmBox({ title: `Cancel ${c.who}?`, body: `The contract ends now and stops paying. Reputation drops from ${S.rep} to ${Math.max(0, S.rep - 1)}.`, ok: 'Cancel contract', okKind: 'danger',
      onOk: () => { S.contracts = S.contracts.filter(x => x !== c); S.rep = Math.max(0, S.rep - 1); S.sel.contract = null; log('warn', `Cancelled ${c.who}`); render() } })
  },
  pickOfferSrv(v, el) { S.tab.offerSrv[el.dataset.offer] = v },
  acceptOffer(id) {
    const o = S.offers.find(x => x.id === id), f = offerFit(o)
    if (!f.ok) return toast('bad', 'No server fits', f.reason)
    // re-check: the chosen server may have filled up since the page drew
    const srv = f.ok.find(d => d.id === S.tab.offerSrv[id]) || f.ok[0]
    const { len, lockRep, ...rest } = o
    S.contracts.push({ ...rest, server: srv.id, uptime: 100, left: len })
    S.offers = S.offers.filter(x => x !== o)
    log('good', `Accepted ${o.who} on ${name(srv)}`); toast('good', `Accepted ${o.who}`, `Running on ${name(srv)}.`); render()
  },
})

/* ================= Security ================= */
function defence() {
  const fw = Object.entries(S.firmware), fresh = fw.filter(([, f]) => f.ver === f.latest).length
  const hasFw = S.devs.some(d => def(d).kind === 'firewall')
  const scanned = !!S.tab.lastScan
  const parts = [S.scan ? 3 : 0, hasFw ? 3 : 0, fw.length ? Math.round(2 * fresh / fw.length) : 2, scanned ? 2 : 0]
  return { score: sum(parts), parts, fresh, total: fw.length, hasFw, scanned }
}

PAGES.security = {
  title: 'Security', icon: 'security',
  render() {
    const D = defence(), withScan = R.gw ? DEFS[R.gw.def].route[1] : 0, noScan = R.gw ? DEFS[R.gw.def].route[0] : 0
    const st = S.tab.scan
    const scanBox = st === 'running'
      ? `<div class="col"><span class="dim">Scanning ${S.devs.length} devices…</span><span data-live="scan">${UI.meter(0, 1, 'Scan progress', '')}</span></div>`
      : st === 'done' && S.minerFound && S.miner
        ? UI.alert('bad', 'warn', `Miner found on ${name(dev(S.minerOn))}`, 'Unknown process using 38% CPU, installed during an attack at 23:41. It pays the attacker and raises your power bill.', UI.btn('Remove miner', act('removeMiner'), { kind: 'danger' }))
        : st === 'done' ? UI.alert('good', 'check', 'No problems found', `Scanned ${S.devs.length} devices at ${S.tab.lastScan}.`) : ''
    return `
      <div class="opsgrid">
        <div class="panel"><div class="phead"><h2>Defence ${D.score} of 10</h2><span style="width:16rem">${UI.meter(D.score, 10, 'Defence rating', D.score < 4 ? 'bad' : D.score < 7 ? 'warn' : '')}</span></div>
          ${UI.setting(`Threat scanning (${D.parts[0]} of 3)`, R.gw ? `Blocks most attacks at the gateway, but lowers its routing limit from ${fmt.mbps(noScan)} to ${fmt.mbps(withScan)}.` : 'No gateway fitted.', UI.toggle(S.scan, 'toggleScan', 'Threat scanning'))}
          ${UI.setting(`Firewall appliance (${D.parts[1]} of 3)`, D.hasFw ? 'Installed. Scans at 10 Gbps, so the gateway keeps its full speed.' : 'Not installed. Adds defence and scans without slowing the gateway.', D.hasFw ? UI.status('good', 'Installed') : UI.btn('Shop', act('nav', 'shop'), { kind: 'sm' }))}
          ${UI.setting(`Firmware (${D.parts[2]} of 2)`, `${D.fresh} of ${D.total} devices up to date. Old firmware makes attacks faster.`, UI.btn('Update all', act('updateAll'), { kind: 'sm', disabled: D.fresh === D.total }))}
          ${UI.setting(`Malware scan (${D.parts[3]} of 2)`, D.scanned ? `Last scan at ${S.tab.lastScan}.` : 'Never scanned. Finds miners left by attackers.', UI.btn('Run scan', act('runScan'), { kind: 'sm', disabled: st === 'running' }))}
        </div>
        <div class="panel col"><div class="phead"><h2>Malware scan</h2></div>
          ${scanBox || '<p class="dim">A scan checks every device for processes that no contract explains.</p>'}
        </div>
      </div>
      <div class="panel flush"><div class="phead"><h2>Firmware</h2><span class="dim small">Updating restarts the device: it is offline for about 5 seconds.</span></div>
        <div class="scroll">${UI.table([
          ['Device', ([id]) => esc(name(dev(id)))],
          ['Version', ([, f]) => `<span class="code">${esc(f.ver)}</span>`],
          ['Latest', ([, f]) => `<span class="code">${esc(f.latest)}</span>`],
          ['Status', ([id, f]) => S.restarting?.[id] ? UI.status('warn', 'Restarting') : f.ver === f.latest ? UI.status('good', 'Up to date') : UI.status('warn', `${f.age} days old`)],
          ['', ([id, f]) => UI.btn(S.restarting?.[id] ? 'Restarting…' : 'Update', act('updateFw', id), { kind: 'sm', disabled: f.ver === f.latest || S.restarting?.[id] }), 'r'],
        ], Object.entries(S.firmware))}</div></div>
      <div class="panel flush"><div class="phead"><h2>Events</h2></div>
        <div class="scroll">${S.log.length ? UI.table([
          ['Time', e => `<span class="code">${esc(e.t)}</span>`],
          ['Event', e => UI.status(e.kind, e.text)],
        ], [...S.log].reverse()) : UI.empty('No events yet', '')}</div></div>`
  },
}

function updateFw(id) {
  S.restarting[id] = true; render()
  setTimeout(() => { delete S.restarting[id]; const f = S.firmware[id]; f.ver = f.latest; f.age = 0; log('good', `${name(dev(id))} updated to ${f.latest}`); render() }, 5000)
}

Object.assign(A, {
  toggleScan() { S.scan = !S.scan; log(S.scan ? 'good' : 'warn', `Threat scanning turned ${S.scan ? 'on' : 'off'}`); render() },
  updateFw(id) {
    confirmBox({ title: `Update ${name(dev(id))}?`, body: `${name(dev(id))} restarts and goes offline for about 5 seconds. Contracts that need it stop paying while it is off.`, ok: 'Update', okKind: 'primary', onOk: () => updateFw(id) })
  },
  updateAll() {
    const old = Object.keys(S.firmware).filter(id => S.firmware[id].ver !== S.firmware[id].latest)
    confirmBox({ title: `Update ${old.length} devices?`, body: 'Each device restarts and goes offline for about 5 seconds. Contracts that need them stop paying while they are off.', ok: 'Update all', okKind: 'primary', onOk: () => old.forEach(updateFw) })
  },
  runScan() {
    S.tab.scan = 'running'; render()
    let p = 0
    const t = setInterval(() => {
      p += 250 / 3000
      const bar = document.querySelector('[data-live=scan] i')
      if (bar) bar.style.transform = `scaleX(${Math.min(1, p)})`
      if (p < 1) return
      clearInterval(t)
      S.tab.scan = 'done'; S.tab.lastScan = clock(); S.minerFound = S.miner
      log(S.miner ? 'bad' : 'good', S.miner ? `Scan found a miner on ${name(dev(S.minerOn))}` : 'Scan found no problems')
      render()
    }, 250)
  },
  removeMiner() {
    S.miner = false; S.minerFound = false
    log('good', `Removed miner from ${name(dev(S.minerOn))}`); toast('good', 'Miner removed', `${name(dev(S.minerOn))} is back to normal load.`); render()
  },
})

/* ================= Pentest ================= */
const DRAFT_SPEED = 8 // draft only: attacks run 8x faster so they can be watched
PAGES.pentest = {
  title: 'Pentest', icon: 'pentest',
  targets: [
    { id: 'b', rack: 'Rack B', owner: 'Sol_Vex', dist: 14, def: 2, defText: 'No firewall, firmware 31 days old', unc: 8200, srv: 'node-2' },
    { id: 'c', rack: 'Basement Rack', owner: 'KiloWatt', dist: 52, def: 7, defText: 'Firewall appliance, scanning on', unc: 21500, srv: 'core-1' },
    { id: 'd', rack: 'Starter Rack', owner: 'newbie_jay', dist: 30, def: 1, defText: 'New rack', unc: 900, block: 'New rack protection: 14 min left' },
    { id: 'e', rack: 'Corner Rack', owner: 'Marlow', dist: 21, def: 4, defText: 'Scanning on', unc: 5600, block: 'You attacked this rack recently. Try again in 9 min' },
  ],
  sources() { return S.devs.filter(d => isServer(d) && running(d) && room(d).cpu > 0) },
  power() { const d = dev(S.tab.atkFrom) || this.sources()[0]; if (!d) return 0; const r = room(d); return r.cpu + 4 * Math.max(0, r.gpu) },
  est(t) { return 30 + t.def * 600 / Math.max(1, this.power()) }, // seconds
  render() {
    const src = this.sources(), atk = S.tab.atk
    if (!src.length) return `<div class="panel">${UI.empty('No server can attack', 'An attack needs a running server with spare CPU. Free some cores or fit a bigger CPU.')}</div>`
    S.tab.atkFrom = src.some(d => d.id === S.tab.atkFrom) ? S.tab.atkFrom : src[0].id
    const t = atk && this.targets.find(x => x.id === atk.id)
    const active = !atk ? '' : atk.phase === 'run'
      ? `<div class="panel col"><div class="phead"><h2>Attacking ${esc(t.rack)}</h2>${UI.btn('Stop', act('stopAttack'), { kind: 'sm' })}</div>
          <span data-live="atk">${UI.meter(atk.p, 1, 'Attack progress', '')}</span>
          <div class="row"><span class="dim grow">The owner gets an alert and can block it at any time.</span><span class="num" data-live="atkLeft">${mmss(atk.est * (1 - atk.p))} left</span></div></div>`
      : atk.phase === 'blocked'
        ? UI.alert('bad', 'warn', `${t.owner} blocked the attack`, `${esc(t.rack)} is on cooldown for 15 minutes. Nothing was taken.`, UI.btn('Close', act('closeAttack'), { kind: 'sm' }))
        : `<div class="panel col"><div class="phead"><h2>You are in ${esc(t.rack)}. Choose one:</h2></div><div class="outcomes">
            <div class="panel"><h3>Steal income</h3><p class="dim">Take ${fmt.money(Math.round(t.unc * .3))}, 30% of their uncollected money.</p>${UI.btn('Steal', act('outcome', 'steal'), { kind: 'primary' })}</div>
            <div class="panel"><h3>Cause an outage</h3><p class="dim">Knock ${esc(t.rack)} offline for 3 minutes. Their contracts stop paying.</p>${UI.btn('Cause outage', act('outcome', 'outage'), { kind: 'primary' })}</div>
            <div class="panel"><h3>Install a miner</h3><p class="dim">Pays you about ${fmt.money(this.minerPay(t))}/min until their owner runs a security scan.</p>${UI.btn('Install miner', act('outcome', 'miner'), { kind: 'primary' })}</div>
          </div></div>`
    const minerTotal = sum(S.miners, m => m.pay)
    return `
      <div class="panel"><div class="row wrap">
        <label class="row grow"><span class="nowrap">Attack from</span>
          <select class="entry" data-change="atkFrom" ${atk?.phase === 'run' ? 'disabled' : ''}>${src.map(d => `<option value="${d.id}"${d.id === S.tab.atkFrom ? ' selected' : ''}>${esc(name(d))}: ${room(d).cpu} spare cores${room(d).gpu > 0 ? `, ${room(d).gpu} spare GPU` : ''}</option>`).join('')}</select></label>
        ${UI.stat(this.power(), 'Attack power')}
      </div><p class="dim small" style="margin-top:1rem">Attack power is spare cores plus 4 for each spare GPU power. Higher power and lower defence mean a shorter attack.</p></div>
      ${active}
      <div class="panel flush"><div class="phead"><h2>Targets</h2></div><div class="scroll">${UI.table([
        ['Rack', x => `<div class="ell">${esc(x.rack)}</div><div class="sub">${esc(x.owner)}</div>`],
        ['Distance', x => `${x.dist} m`, 'r'],
        ['Defence', x => `<div class="nowrap">${x.def} of 10</div><div class="sub">${esc(x.defText)}</div>`],
        ['Time', x => mmss(this.est(x)), 'r'],
        ['Uncollected', x => fmt.money(x.unc), 'r'],
        ['', x => x.block ? `<span class="dim small">${esc(x.block)}</span>` : UI.btn('Attack', act('attack', x.id), { kind: 'sm', disabled: !!atk })],
      ], this.targets)}</div></div>
      <div class="panel flush"><div class="phead"><h2>My miners</h2>${S.miners.length ? `<span class="num">${fmt.money(minerTotal)}/min</span>` : ''}</div>
        <div class="scroll">${S.miners.length ? UI.table([
          ['Rack', m => esc(m.rack)], ['Owner', m => esc(m.owner)], ['Server', m => `<span class="code">${esc(m.server)}</span>`],
          ['Earning', m => `${fmt.money(m.pay)}/min`, 'r'], ['Since', m => `<span class="code">${esc(m.since)}</span>`, 'r'],
          ['Status', () => UI.status('good', 'Undiscovered')],
        ], S.miners) : UI.empty('No miners installed', 'Win an attack and choose Install a miner.')}</div></div>`
  },
  minerPay(t) { return 6 + t.def * 2 },
}

Object.assign(A, {
  atkFrom(v) { S.tab.atkFrom = v; render() },
  attack(id) {
    const P = PAGES.pentest, t = P.targets.find(x => x.id === id)
    S.tab.atk = { id, p: 0, est: P.est(t), phase: 'run' }
    log('warn', `Started an attack on ${t.rack}`); render()
    clearInterval(P.timer)
    P.timer = setInterval(() => {
      const a = S.tab.atk
      if (!a || a.phase !== 'run') return clearInterval(P.timer)
      a.p = Math.min(1, a.p + .25 * DRAFT_SPEED / a.est)
      const bar = document.querySelector('[data-live=atk] i'), left = document.querySelector('[data-live=atkLeft]')
      if (bar) bar.style.transform = `scaleX(${a.p})`
      if (left) left.textContent = `${mmss(a.est * (1 - a.p))} left`
      if (a.p < 1) return
      clearInterval(P.timer)
      // stronger defence means the owner more often notices in time
      a.phase = Math.random() < .1 + t.def * .03 ? 'blocked' : 'won'
      if (a.phase === 'blocked') { t.block = 'Blocked you. Try again in 15 min'; log('bad', `${t.owner} blocked your attack on ${t.rack}`) }
      render()
    }, 250)
  },
  stopAttack() { clearInterval(PAGES.pentest.timer); S.tab.atk = null; render() },
  closeAttack() { S.tab.atk = null; render() },
  outcome(kind) {
    const P = PAGES.pentest, t = P.targets.find(x => x.id === S.tab.atk.id)
    if (kind === 'steal') { const amt = Math.round(t.unc * .3); S.wallet += amt; t.unc -= amt; toast('good', `Stole ${fmt.money(amt)}`, `From ${t.rack}.`); log('good', `Stole ${fmt.money(amt)} from ${t.rack}`) }
    if (kind === 'outage') { toast('good', `${t.rack} is offline`, 'For the next 3 minutes.'); log('good', `Caused a 3 minute outage on ${t.rack}`) }
    if (kind === 'miner') { S.miners.push({ rack: t.rack, owner: t.owner, server: t.srv || 'node-1', pay: P.minerPay(t), since: clock() }); toast('good', 'Miner installed', `On ${t.rack}.`); log('good', `Installed a miner on ${t.rack}`) }
    t.block = 'You attacked this rack recently. Try again in 15 min'
    S.tab.atk = null; render()
  },
})
})()
