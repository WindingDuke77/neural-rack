'use strict'
// Servers (list + builder), Shop and Settings. Drafts of cl_pages/servers.lua, shop.lua, settings.lua.

const B_TYPES = ['cpu', 'ram', 'gpu', 'disk', 'nic', 'psu']
const bClone = o => JSON.parse(JSON.stringify(o || {}))
const bServers = () => S.devs.filter(d => def(d).kind === 'server')
const bURange = d => def(d).u > 1 ? `U${d.u}–${d.u + def(d).u - 1}` : `U${d.u}`
const bSpare = (t, k) => S.spare[t]?.[k] || 0
const bVal = (t, v) => ({ cpu: `${v} cores`, ram: `${v} GB`, gpu: `${v} GPU power`, disk: `${v} TB`, nic: `2× ${fmt.mbps(v)}`, psu: `${v.toLocaleString('en-US')} W` })[t]
const B_EFF = { cpu: 'core', gpu: 'GPU power', disk: 'TB' }
const bEff = (t, p) => B_EFF[t] ? `${(p.w / p.v).toFixed(1)} W per ${B_EFF[t]}` : '—'
const bPsuText = (parts, mode) => {
  const ps = parts?.psu || [], n = {}
  if (!ps.length) return 'No supply'
  ps.forEach(k => n[k] = (n[k] || 0) + 1)
  return Object.entries(n).map(([k, c]) => `${c}× ${P('psu', k).v} W`).join(' + ') + (ps.length > 1 ? `, ${mode || 'combined'}` : '')
}
const bOnPorts = (c, id, n) => [c.a, c.b].some(([d, i]) => d === id && i > n)
const B_MODE = {
  combined: 'Both supplies add up. If one fails, the server may stop.',
  redundant: "Only one supply's watts count, but the server keeps running if one fails.",
}

// Everything the builder needs to show and to apply: capacity before/after, errors, warnings, cost.
function bCheck(d, b) {
  const pd = { ...d, parts: b.parts, psuMode: b.psuMode }
  const capA = capacity(d), capB = capacity(pd), used = usedBy(d), errs = [], warns = []
  const need = fullW(d, b.parts), have = psuW(d, b.parts, b.psuMode)
  if (!b.parts.cpu?.length) errs.push('No CPU fitted, so the server cannot start.')
  if (!b.parts.psu?.length) errs.push('No power supply fitted, so the server cannot start.')
  else if (need > have) errs.push(`Needs ${fmt.w(need)} at full load but the supplies give ${fmt.w(have)}` +
    (b.psuMode === 'redundant' && b.parts.psu.length > 1 ? ' in Redundant mode. Switch to Combined or fit a bigger supply.' : '. Fit a bigger supply.'))
  const mine = S.contracts.filter(c => c.server === d.id)
  for (const [r, f, unit] of [['cpu', 'cores', 'cores'], ['ram', 'ram', 'GB of memory'], ['gpu', 'gu', 'GPU power'], ['disk', 'tb', 'TB of storage']]) {
    if (used[r] <= capB[r]) continue
    const who = mine.filter(c => c[f] > 0)
    errs.push(who.length === 1 ? `${who[0].who} needs ${who[0][f]} ${unit}, this build has ${capB[r]}.`
      : `Contracts on this server need ${used[r]} ${unit}, this build has ${capB[r]}.`)
  }
  const nA = ports(d).length, nB = ports(pd).length
  const lost = S.cables.filter(c => bOnPorts(c, d.id, nB)).length
  if (lost) warns.push(`Removing the network card unplugs ${lost} cable${lost === 1 ? '' : 's'}.`)
  const after = R.total - drawW(d) + (running(pd) ? drawW(pd) : 0), f = after / R.feedW
  if (f > 1) warns.push(`The rack would draw ${fmt.w(after)}, over the ${fmt.w(R.feedW)} feed. The breaker trips after 10 seconds over the limit.`)
  else if (f >= .9) warns.push(`The rack would draw ${fmt.w(after)}, ${fmt.pct(f)} of the ${fmt.w(R.feedW)} feed.`)

  let cost = 0
  const take = {}, give = {}, count = a => (a || []).reduce((m, k) => (m[k] = (m[k] || 0) + 1, m), {})
  for (const t of B_TYPES) {
    const a = count(d.parts?.[t]), z = count(b.parts[t])
    for (const k of new Set([...Object.keys(a), ...Object.keys(z)])) {
      const diff = (z[k] || 0) - (a[k] || 0)
      if (diff > 0) { const s = Math.min(diff, bSpare(t, k)); cost += (diff - s) * P(t, k).price; if (s) (take[t] ||= {})[k] = s }
      if (diff < 0) (give[t] ||= {})[k] = -diff
    }
  }
  if (cost > S.wallet) errs.push(`These parts cost ${fmt.money(cost)}, you have ${fmt.money(S.wallet)}.`)
  const changed = B_TYPES.some(t => JSON.stringify(d.parts?.[t] || []) !== JSON.stringify(b.parts[t] || [])) || (d.psuMode || 'combined') !== b.psuMode
  return { capA, capB, need, have, after, errs, warns, cost, take, give, changed, nA, nB }
}

const bArrow = (a, z) => a === z ? `${a}` : `${a} → <b>${z}</b>`
const bMeter = (label, v, max, text, kind) =>
  `<div><div class="row small"><span class="dim grow">${label}</span><span class="num nowrap">${text}</span></div>${UI.meter(v, max, label, kind)}</div>`

function bStatus(d) {
  const p = startProblem(d)
  if (p) return `<span class="row"><i class="dot bad"></i><span>Won't start: ${esc(p)}</span></span>`
  if (S.restarting?.[d.id]) return UI.status('warn', 'Restarting')
  if (S.breaker) return UI.status('bad', 'Off: breaker tripped')
  return UI.status('good', 'Running')
}

function bAllServers() {
  const list = bServers()
  if (!list.length) return `<div class="panel">${UI.empty('No servers yet', 'Buy a server chassis in the Shop and place it in the rack.')}</div>`
  const cols = [
    ['Server', d => `<div>${esc(name(d))}</div><div class="sub">${esc(def(d).name)}</div>`],
    ['Position', d => bURange(d)],
    ['Cores', d => `${usedBy(d).cpu} / ${capacity(d).cpu}`, 'r'],
    ['Memory', d => `${usedBy(d).ram} / ${capacity(d).ram} GB`, 'r'],
    ['GPU power', d => `${usedBy(d).gpu} / ${capacity(d).gpu}`, 'r'],
    ['Storage', d => `${usedBy(d).disk} / ${capacity(d).disk} TB`, 'r'],
    ['Power now / full', d => `${fmt.w(drawW(d))} / ${fmt.w(fullW(d))}<div class="sub">${bPsuText(d.parts, d.psuMode)}</div>`, 'r'],
    ['Contracts', d => S.contracts.filter(c => c.server === d.id).length, 'r'],
    ['Status', bStatus],
  ]
  return `<div class="panel flush"><div class="phead"><h2>All servers</h2><span class="dim small">Select a server to change its parts</span></div>
    <div class="scroll">${UI.table(cols, list, { act: 'srvTab', key: d => d.id })}</div></div>`
}

function bSlotRow(d, b, t, i) {
  const key = b.parts[t][i], sel = PAGES.servers.slot, on = sel.t === t && sel.i === i
  const changed = key !== (d.parts?.[t] || [])[i]
  return `<button class="slot"${attrs({ ...act('srvSlot', `${t}:${i}`), 'aria-pressed': String(on) })}>
    <span class="dim small bslotn">${esc(PARTS[t].label)} ${i + 1}</span>
    <span class="grow ell">${key ? esc(P(t, key).name) : '<span class="muted">Empty</span>'}</span>
    ${changed ? '<span class="bchg">Changed</span>' : ''}
    ${key ? `<span class="small dim num nowrap">${bVal(t, P(t, key).v)}</span>` : ''}</button>`
}

function bBuilder(d) {
  const pg = PAGES.servers, sl = def(d).slots
  if (!pg.build || pg.build.id !== d.id) {
    pg.build = { id: d.id, parts: bClone(d.parts), psuMode: d.psuMode || 'combined' }
    pg.slot = { t: B_TYPES.find(t => sl[t]), i: 0 }
  }
  const b = pg.build
  for (const t of B_TYPES) if (sl[t]) b.parts[t] ||= []
  if (!sl[pg.slot.t]) pg.slot = { t: B_TYPES.find(t => sl[t]), i: 0 }
  const k = bCheck(d, b), { t, i } = pg.slot, cur = b.parts[t][i]

  const groups = B_TYPES.filter(x => sl[x]).map(x => {
    const arr = b.parts[x], rows = arr.map((_, n) => bSlotRow(d, b, x, n))
    if (arr.length < sl[x]) rows.push(bSlotRow(d, b, x, arr.length))
    const more = sl[x] - arr.length - 1
    const mode = x === 'psu' && sl.psu > 1
      ? `<div class="bmode row wrap">${UI.seg([['combined', 'Combined'], ['redundant', 'Redundant']], b.psuMode, 'srvPsu')}<span class="dim small">${B_MODE[b.psuMode]}</span></div>` : ''
    return `<div class="bgroup"><div class="phead"><h3>${esc(PARTS[x].label)}</h3><span class="dim small num">${arr.length} of ${sl[x]} fitted</span></div>
      ${mode}${rows.join('')}${more > 0 ? `<div class="muted small bpad">${more} more empty</div>` : ''}</div>`
  }).join('')

  const pick = Object.keys(PARTS[t].items).map(key => ({ key, ...P(t, key) }))
  const picker = UI.table([
    ['Part', p => esc(p.name)],
    ['Value', p => bVal(t, p.v), 'r'],
    ['Power', p => p.w ? fmt.w(p.w) : '—', 'r'],
    ['Efficiency', p => bEff(t, p)],
    ['Price', p => bSpare(t, p.key) ? `In storage: ${bSpare(t, p.key)}` : fmt.money(p.price), 'r'],
    ['', p => p.key === cur ? UI.badge('Fitted') : UI.btn(cur ? 'Swap' : 'Fit', act('srvFit', p.key), { kind: 'sm' }), 'r'],
  ], pick)

  const supplyKind = !k.have || k.need > k.have ? 'bad' : undefined
  return `
  <div class="panel">
    <div class="row wrap">
      <input class="entry bname" value="${esc(name(d))}" maxlength="24" data-change="srvRename" aria-label="Server name">
      <span class="dim nowrap">${esc(def(d).name)} · ${bURange(d)}</span>
      ${UI.btn('Show in rack', act('srvShowRack', d.id), { kind: 'sm', icon: 'rack' })}
      <span class="grow"></span>
      ${UI.btn('Revert', act('srvRevert'), { disabled: !k.changed })}
      ${UI.btn(k.cost ? `Apply · ${fmt.money(k.cost)}` : 'Apply', act('srvApply'), { kind: 'primary', disabled: !k.changed || k.errs.length > 0 })}
    </div>
    <div class="stats bstats">
      ${UI.stat(bArrow(k.capA.cpu, k.capB.cpu), 'Cores')}
      ${UI.stat(bArrow(k.capA.ram, k.capB.ram), 'Memory, GB')}
      ${UI.stat(bArrow(k.capA.gpu, k.capB.gpu), 'GPU power')}
      ${UI.stat(bArrow(k.capA.disk, k.capB.disk), 'Storage, TB')}
      ${UI.stat(bArrow(k.nA, k.nB), 'Network ports')}
    </div>
    <div class="bmeters">
      ${bMeter('Full load against supplies', k.need, k.have || k.need, `${fmt.w(k.need)} of ${fmt.w(k.have)}`, supplyKind)}
      ${bMeter('Rack draw after change', k.after, R.feedW, `${fmt.w(k.after)} of ${fmt.w(R.feedW)}`)}
    </div>
  </div>
  ${k.errs.length ? UI.alert('bad', 'warn', 'Cannot apply yet', k.errs.map(e => `<div>${esc(e)}</div>`).join('')) : ''}
  ${k.warns.length ? UI.alert('warn', 'warn', 'Check before applying', k.warns.map(e => `<div>${esc(e)}</div>`).join('')) : ''}
  <div class="split bsplit">
    <div class="panel flush">${groups}</div>
    <div class="panel flush">
      <div class="phead"><h2>${esc(PARTS[t].label)} ${i + 1}</h2>
        <span class="dim small ell">${cur ? `Fitted: ${esc(P(t, cur).name)}` : 'Empty slot'}</span>
        ${cur ? UI.btn('Remove', act('srvRemove'), { kind: 'sm', icon: 'minus' }) : ''}</div>
      <div class="scroll">${picker}</div>
      <div class="bpad dim small">Removed parts go to storage. Parts in storage are fitted for free.</div>
    </div>
  </div>`
}

PAGES.servers = {
  title: 'Servers', icon: 'server', build: null, slot: { t: 'cpu', i: 0 },
  render() {
    const list = bServers()
    let tab = S.tab.servers ?? S.sel.server ?? 'all'
    if (tab !== 'all' && !dev(tab)) tab = S.tab.servers = 'all'
    const d = tab === 'all' ? null : dev(tab)
    return `<div class="btabs">${UI.tabs([['all', 'All servers'], ...list.map(s => [s.id, name(s)])], tab, 'srvTab')}</div>
      ${d ? bBuilder(d) : bAllServers()}`
  },
}

/* ---------------- Shop ---------------- */
const bShort = price => S.wallet < price
const bJobs = () => cfgSaved('AllowedJobs') ?? ['Network Engineer']
function bBuyCell(price, a) {
  if (!canBuy()) return `<span class="row bend"><span class="small muted nowrap">${esc(bJobs().join(' or '))} only</span>${UI.btn('Buy', a, { kind: 'sm', disabled: true })}</span>`
  if (!bShort(price)) return UI.btn('Buy', a, { kind: 'sm' })
  return `<span class="row bend"><span class="small bad nowrap">Short ${fmt.money(price - S.wallet)}</span>${UI.btn('Buy', a, { kind: 'sm', disabled: true })}</span>`
}
// Big purchases need a confirm; toasts go after render() so the re-render cannot wipe them.
function bPurchase(label, price, apply, note) {
  if (!canBuy()) return toast('bad', `Only ${bJobs().join(' or ')} can buy this`, `You are playing as ${S.job}. Change job in the F4 menu.`)
  if (bShort(price)) return toast('bad', `Not enough money for ${label}`, `It costs ${fmt.money(price)}, you have ${fmt.money(S.wallet)}.`)
  const go = () => { if (bShort(price)) return; S.wallet -= price; apply(); render(); note() }
  if (price <= 10000) return go()
  confirmBox({ title: `Buy ${label} for ${fmt.money(price)}?`, body: `Your wallet goes from ${fmt.money(S.wallet)} to ${fmt.money(S.wallet - price)}.`,
    ok: `Pay ${fmt.money(price)}`, okKind: 'primary', onOk: go })
}

const B_CABLE_NOTE = {
  cat5e: 'Cheapest. Limits the link to 1 Gbps.',
  cat6a: 'Full speed on 1G and 2.5G copper ports.',
  dac: 'For 10G and 25G ports. Inside one rack only.',
  fibre: 'For 10G and 25G ports at any length: between racks and to the wall port.',
}

function bShopDevices() {
  return SHOP_GROUPS.map(([label, keys]) => `<div class="panel flush"><div class="phead"><h2>${esc(label)}</h2></div>
    <div class="scroll">${UI.table([
      ['Item', k => `<div>${esc(DEFS[k].name)}</div><div class="sub">${esc(physicalNote(k))}</div>`],
      ['Size', k => DEFS[k].rackU ? `${DEFS[k].rackU}U` : DEFS[k].u && !DEFS[k].ext ? `${DEFS[k].u}U` : '—', 'r'],
      ['Spec', k => `<span class="dim">${esc(DEFS[k].spec || '')}</span>`],
      ['Power', k => DEFS[k].w ? fmt.w(DEFS[k].w) + (DEFS[k].kind === 'server' ? ' + parts' : '') : '—', 'r'],
      ['Price', k => fmt.money(priceOf(k, DEFS[k].price)), 'r'],
      ['', k => k === 'cabletool' && S.settings.cableTool ? UI.badge('Owned') : bBuyCell(priceOf(k, DEFS[k].price), act('shopDev', k)), 'r'],
    ], keys)}</div></div>`).join('')
}

function bShopParts() {
  return B_TYPES.map(t => `<div class="panel flush"><div class="phead"><h2>${esc(PARTS[t].label)}</h2></div>
    <div class="scroll">${UI.table([
      ['Part', k => esc(P(t, k).name)],
      ['Value', k => bVal(t, P(t, k).v), 'r'],
      ['Power', k => P(t, k).w ? fmt.w(P(t, k).w) : '—', 'r'],
      ['Efficiency', k => bEff(t, P(t, k))],
      ['In storage', k => bSpare(t, k), 'r'],
      ['Price', k => fmt.money(priceOf(`part:${t}:${k}`, P(t, k).price)), 'r'],
      ['', k => bBuyCell(priceOf(`part:${t}:${k}`, P(t, k).price), act('shopPart', `${t}:${k}`)), 'r'],
    ], Object.keys(PARTS[t].items))}</div></div>`).join('')
}

function bShopUpgrades() {
  const feeds = Object.entries(FEEDS).map(([a, [w, price]]) => ({ a: +a, w, price }))
  return `<div class="panel flush"><div class="phead"><h2>Power feed</h2><span class="dim small">Your rack draws ${fmt.w(R.total)} now</span></div>
    <div class="scroll">${UI.table([
      ['Feed', f => `${f.a} A`],
      ['Limit', f => fmt.w(f.w), 'r'],
      ['Your rack now', f => `${fmt.pct(R.total / f.w)} of the limit`, 'r'],
      ['Price', f => f.price ? fmt.money(f.price) : 'Included', 'r'],
      ['', f => f.a === S.feed ? UI.badge('Current') : f.a < S.feed ? '<span class="muted small">Lower than current</span>' : bBuyCell(f.price, act('shopFeed', f.a)), 'r'],
    ], feeds)}</div></div>
    <div class="panel"><div class="phead"><h2>Tools and services</h2></div>
      ${UI.setting('Cable tool', 'Plug cables port to port in the world. Left mouse plugs, right mouse cancels, R changes the cable type.',
        S.settings.cableTool ? UI.badge('Owned') : `<span class="row"><span class="num">${fmt.money(priceOf('cabletool', 500))}</span>${bBuyCell(priceOf('cabletool', 500), act('shopTool'))}</span>`)}
      ${UI.setting('Broadband and 5G plans', 'Change plans on the Internet page. Plans are billed every 5 minutes.', UI.btn('Open Internet', act('nav', 'internet'), { kind: 'sm' }))}
    </div>`
}

function bShopCables() {
  return `<div class="panel flush"><div class="phead"><h2>Cables</h2><span class="dim small">Charged when you plug one in, with the cable tool or on the Ports page</span></div>
    <div class="scroll">${UI.table([
      ['Cable', k => esc(CABLES[k].name)],
      ['Speed', k => `Up to ${fmt.mbps(CABLES[k].max)}`, 'r'],
      ['Plug', k => CABLES[k].conn === 'rj45' ? 'RJ45 copper' : 'SFP'],
      ['Price', k => `${fmt.money(CABLES[k].price)} each`, 'r'],
      ['Notes', k => `<span class="dim">${B_CABLE_NOTE[k] || (CABLES[k].short ? 'Inside one rack only.' : '')}</span>`],
    ], Object.keys(CABLES))}</div></div>`
}

PAGES.shop = {
  title: 'Shop', icon: 'shop',
  render() {
    const tab = S.tab.shop || 'devices'
    const body = { devices: bShopDevices, parts: bShopParts, upgrades: bShopUpgrades, cables: bShopCables }[tab]()
    const jobs = bJobs() === false ? 'Everyone can buy' : `${bJobs().join(' or ')} only`
    return `<div class="row wrap bshop">${UI.tabs([['devices', 'Items'], ['parts', 'Server parts'], ['upgrades', 'Upgrades'], ['cables', 'Cables']], tab, 'shopTab')}
      <span class="grow"></span>${UI.badge(jobs)}<span class="dim nowrap">Wallet <b class="num">${fmt.money(S.wallet)}</b></span></div>
      ${canBuy() ? '' : UI.alert('bad', 'warn', `You cannot buy here as ${S.job}`, `${esc(jobs)}. Change job in the F4 menu.`)}${body}`
  },
}

/* ---------------- Settings ---------------- */
const B_SET = { sounds: true, labels: true, warnPickup: true }
const bSet = k => S.settings[k] ?? B_SET[k]
const bKbd = k => `<span class="kbd">${esc(k)}</span>`

PAGES.settings = {
  title: 'Settings', icon: 'settings',
  render() {
    const tg = (k, label) => UI.toggle(bSet(k), 'setToggle', label, k)
    return `<div class="panel"><div class="phead"><h2>Appearance</h2></div>
      ${UI.setting('Theme', 'Dark or light windows.', UI.seg([['dark', 'Dark'], ['light', 'Light']], S.theme, 'setTheme'))}
      ${UI.setting('Accent colour', 'Buttons, selections and links.', UI.seg([['blue', 'Blue'], ['green', 'Green'], ['violet', 'Violet'], ['orange', 'Orange']], S.accent, 'setAccent'))}
      ${UI.setting('UI size', 'Scales every window and font. It already adapts to your resolution; this adjusts it to taste.',
        `<span class="row"><input type="range" min="80" max="130" step="5" value="${S.scale}" data-change="setScale" data-scale aria-label="UI size"><span class="num nowrap bscale">${S.scale}%</span></span>`)}
    </div>
    <div class="panel"><div class="phead"><h2>Rack</h2></div>
      ${UI.setting('Rack name', 'Shown on the rack, its status display and alerts.', `<input class="entry bname" value="${esc(S.rackName)}" maxlength="24" data-change="setRackName" aria-label="Rack name">`)}
      ${UI.setting('Alert sounds', 'Play a sound for attacks, outages and tripped breakers.', tg('sounds', 'Alert sounds'))}
      ${UI.setting('Cable labels in the world', 'Show port names and link speeds on cables near you.', tg('labels', 'Cable labels in the world'))}
      ${UI.setting('Warn before picking up the rack', 'Ask first, because picking up ends contracts and unplugs outside cables.', tg('warnPickup', 'Warn before picking up the rack'))}
    </div>
    <div class="panel"><div class="phead"><h2>Preview</h2>${UI.badge('Draft only')}</div>
      ${UI.setting('Playing as', 'Neural Rack items can only be bought by the Network Engineer job unless the server config allows more.', UI.seg([['Network Engineer', 'Network Engineer'], ['Citizen', 'Citizen']], S.job, 'setJob'))}
      ${UI.setting('Server admin', 'Admins see the Server config page.', UI.toggle(S.isAdmin, 'setAdmin', 'Server admin'))}
    </div>
    <div class="panel"><div class="phead"><h2>Keys</h2></div>
      ${UI.kv([
        ['Open the rack app', `${bKbd('E')} while looking at the rack`],
        ['Mount a device', 'Carry it, hold it in front of a free U, let go'],
        ['Take a device out', `${bKbd('E')} on the device`],
        ['Open server config (admins)', `${bKbd('!rackconfig')} in chat`],
        ['Cable tool: plug a cable', bKbd('Left mouse')],
        ['Cable tool: cancel', bKbd('Right mouse')],
        ['Cable tool: change cable type', bKbd('R')],
      ])}
    </div>
    <div class="panel"><div class="phead"><h2 class="bad">Danger zone</h2></div>
      ${UI.setting('Pick up rack', 'Moves the rack and everything in it into your inventory.', UI.btn('Pick up rack', act('setPickup'), { kind: 'danger' }))}
    </div>`
  },
}

// Live % next to the slider while dragging; the value is applied on release (change), which re-renders.
document.addEventListener('input', e => { if (e.target.matches('[data-scale]')) e.target.nextElementSibling.textContent = e.target.value + '%' })

Object.assign(A, {
  srvTab(id) {
    S.tab.servers = id
    if (id !== 'all') S.sel.server = id
    render()
  },
  srvSlot(arg) { const [t, i] = arg.split(':'); PAGES.servers.slot = { t, i: +i }; render() },
  srvFit(key) {
    const { t, i } = PAGES.servers.slot, arr = PAGES.servers.build.parts[t]
    if (i < arr.length) arr[i] = key
    else if (arr.length < def(dev(PAGES.servers.build.id)).slots[t]) arr.push(key)
    render()
  },
  srvRemove() {
    const pg = PAGES.servers, { t, i } = pg.slot, arr = pg.build.parts[t]
    if (i >= arr.length) return
    arr.splice(i, 1)
    pg.slot.i = Math.min(i, arr.length)
    render()
  },
  srvPsu(mode) { PAGES.servers.build.psuMode = mode; render() },
  srvRevert() { PAGES.servers.build = null; render() },
  srvApply() {
    const b = PAGES.servers.build, d = dev(b.id), k = bCheck(d, b)
    if (k.errs.length || !k.changed) return
    const go = () => {
      for (const t in k.take) for (const key in k.take[t]) S.spare[t][key] -= k.take[t][key]
      for (const t in k.give) for (const key in k.give[t]) (S.spare[t] ||= {})[key] = bSpare(t, key) + k.give[t][key]
      S.wallet -= k.cost
      d.parts = bClone(b.parts)
      d.psuMode = b.psuMode
      const n = ports(d).length
      S.cables = S.cables.filter(c => !bOnPorts(c, d.id, n))
      PAGES.servers.build = null
      render()
      toast('good', `${name(d)} updated`, (k.cost ? `Paid ${fmt.money(k.cost)}. ` : '') + 'Removed parts are in storage.')
    }
    if (k.cost <= 10000) return go()
    confirmBox({ title: `Apply changes to ${name(d)} for ${fmt.money(k.cost)}?`,
      body: `Your wallet goes from ${fmt.money(S.wallet)} to ${fmt.money(S.wallet - k.cost)}.`, ok: `Pay ${fmt.money(k.cost)}`, okKind: 'primary', onOk: go })
  },
  srvRename(v) {
    const d = dev(PAGES.servers.build?.id || S.sel.server), n = v.trim().slice(0, 24)
    if (!d) return
    if (!n) { render(); return toast('warn', 'Name not changed', 'A server name cannot be empty.') }
    d.name = n
    render()
  },
  srvShowRack(id) { S.sel.dev = id; A.nav('rack') },

  shopTab(t) { S.tab.shop = t; render() },
  shopDev(k) {
    const f = DEFS[k], mounts = !!f.u && !f.ext
    if (k === 'cabletool') return A.shopTool()
    // Draft only: rack-mount items also land in Stored items so they can be placed from the app.
    bPurchase(f.name, priceOf(k, f.price), () => { if (mounts) S.inv.push({ id: 'inv' + Math.random().toString(36).slice(2, 8), def: k }) },
      () => UI.toast('good', `Bought ${f.name}`, physicalNote(k), mounts ? UI.btn('Open rack', act('nav', 'rack'), { kind: 'sm' }) : ''))
  },
  shopPart(arg) {
    const [t, k] = arg.split(':'), p = P(t, k)
    bPurchase(p.name, priceOf(`part:${t}:${k}`, p.price), () => { (S.spare[t] ||= {})[k] = bSpare(t, k) + 1 },
      () => toast('good', `Bought ${p.name}`, 'It is in storage. Fit it on the Servers page.'))
  },
  shopFeed(a) {
    a = +a
    if (a <= S.feed) return
    bPurchase(`a ${a} A power feed`, FEEDS[a][1], () => { S.feed = a },
      () => toast('good', `Power feed is now ${a} A`, `Your rack can draw up to ${fmt.w(FEEDS[a][0])}.`))
  },
  shopTool() {
    if (S.settings.cableTool) return
    bPurchase('the cable tool', priceOf('cabletool', 500), () => { S.settings.cableTool = true }, () => toast('good', 'Bought the cable tool', 'It is in your weapons. Left mouse plugs a cable.'))
  },

  setJob(v) { S.job = v; render() },
  setAdmin() { S.isAdmin = !S.isAdmin; render() },
  setTheme(v) { S.theme = v; render() },
  setAccent(v) { S.accent = v; render() },
  setScale(v) { S.scale = Math.min(130, Math.max(80, +v || 100)); render() },
  setToggle(k) { S.settings[k] = !bSet(k); render() },
  setRackName(v) {
    const n = v.trim().slice(0, 24)
    if (!n) { render(); return toast('warn', 'Name not changed', 'A rack name cannot be empty.') }
    S.rackName = n
    render()
  },
  setPickup() {
    const done = () => { render(); toast('good', 'Rack picked up', 'Draft only: nothing changed. In game the rack goes to your inventory.') }
    if (!bSet('warnPickup')) return done()
    const n = S.contracts.length
    const out = S.cables.filter(c => [c.a, c.b].some(([id]) => S.ext.some(e => e.id === id))).length
    confirmBox({
      title: `Pick up ${S.rackName}?`, ok: 'Pick up rack', okKind: 'danger', onOk: done,
      body: `<ul class="blist">
        <li>${n} active contract${n === 1 ? '' : 's'} end${n === 1 ? 's' : ''}.</li>
        <li>${out} cable${out === 1 ? '' : 's'} leaving the rack ${out === 1 ? 'is' : 'are'} unplugged.</li>
        <li>Uncollected ${fmt.money(S.uncollected)} is paid to you first.</li>
        <li>A rack left out in the world when you disconnect is lost, so keep it in your inventory when you leave.</li></ul>`,
    })
  },
})

addCSS(`
.page:has(.bshop) > .panel{flex:none}
.btabs .tabs { overflow-x: auto; scrollbar-width: thin; }
.bstats { margin-top: 1.6rem; }
.bmeters { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 1.6rem 2.4rem; margin-top: 1.6rem; }
.bsplit { grid-template-columns: minmax(0, 1fr) minmax(0, 1.35fr); align-items: start; }
.bgroup + .bgroup { border-top: 1px solid var(--divider); }
.bgroup > .phead { margin: 0; padding: 1.2rem 1.6rem .6rem; }
.bmode { padding: 0 1.6rem 1rem; }
.bpad { padding: .8rem 1.6rem 1.2rem; }
.bslotn { width: 9rem; flex: none; }
.bchg { color: var(--primaryText); font-size: var(--f-small); font-weight: 500; white-space: nowrap; }
.bname { width: 24rem; }
.bend { justify-content: flex-end; }
.bscale { min-width: 4.4rem; }
.setting input[type=range] { width: 24rem; }
.kbd { display: inline-grid; place-items: center; min-width: 2.6rem; height: 2.6rem; padding: 0 .8rem; border-radius: var(--r-sm);
  background: var(--panelHi); box-shadow: inset 0 -1px var(--border); font-size: var(--f-small); font-weight: 700; white-space: nowrap; }
.blist { padding-left: 2rem; display: grid; gap: .6rem; }
`)
