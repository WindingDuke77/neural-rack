;(() => {
'use strict'
// Mirrors NRACK.ConfigSchema in lua/nrack/sh_00_config.lua: the in-game editor is generated from the same list.
const JOBS = ['Network Engineer', 'Citizen', 'Hacker', 'Gun Dealer', 'Medic', 'Police Officer']
const GROUPS = ['superadmin', 'admin', 'moderator', 'vip', 'user']
const SCHEMA = [
  ['Job', 'Job.enabled', 'bool', 'Create the Network Engineer job', 'Turn off if you add your own job in jobs.lua.', true],
  ['Job', 'Job.name', 'string', 'Job name', 'Shown in F4 and the scoreboard.', 'Network Engineer'],
  ['Job', 'Job.command', 'string', 'Chat command', 'Players type /netengineer to take the job.', 'netengineer'],
  ['Job', 'Job.salary', 'number', 'Salary', 'Paid every payday.', 65, 0, 10000, 5],
  ['Job', 'Job.max', 'number', 'Players in the job at once', '0 means no limit.', 4, 0, 64, 1],
  ['Who can buy', 'AllowedJobs', 'jobs', 'Jobs that can buy rack items', 'Turn on "Everyone" to let any job buy.', ['Network Engineer']],
  ['Who can buy', 'AdminGroups', 'groups', 'Who can open this config', 'SAM permission nrack_config also works.', ['superadmin']],
  ['Economy', 'PriceMultiplier', 'number', 'Price multiplier', 'Applies to every item without its own price below.', 1, .1, 10, .1],
  ['Economy', 'PayMultiplier', 'number', 'Contract pay multiplier', 'Scales what customers pay per minute.', 1, .1, 10, .1],
  ['Economy', 'KWhPrice', 'number', 'Power price per kWh', 'Billed with the internet every bill interval.', 1000, 0, 100000, 50],
  ['Economy', 'BillInterval', 'number', 'Bill interval (seconds)', 'How often internet and power are charged.', 300, 60, 3600, 30],
  ['Economy', 'UptimeFailBelow', 'number', 'Contract fails below uptime %', 'Under this, the customer leaves and reputation drops.', 90, 50, 100, 1],
  ['Limits', 'MaxRacks', 'number', 'Racks per player', '', 2, 1, 20, 1],
  ['Limits', 'MaxDevices', 'number', 'Devices per player', 'Counts mounted and loose devices.', 40, 1, 200, 1],
  ['Hacking', 'HackCooldown', 'number', 'Cooldown per victim (seconds)', 'Time before the same rack can be attacked again.', 900, 0, 7200, 60],
  ['Hacking', 'NewRackProtection', 'number', 'New rack protection (seconds)', 'A newly placed rack cannot be attacked for this long.', 1200, 0, 7200, 60],
  ['Hacking', 'StealFraction', 'number', 'Share of uncollected money a hacker can steal', '0.3 = 30%.', .3, 0, 1, .05],
  ['Hacking', 'OutageSeconds', 'number', 'Outage length (seconds)', '', 180, 0, 1800, 10],
  ['World', 'SnapDistance', 'number', 'Snap distance', 'How close a carried device must be to a rack opening to snap in (inches).', 16, 4, 48, 1],
  ['World', 'LightDistance', 'number', 'Light and screen draw distance', 'Lower it on busy servers to save FPS.', 1024, 256, 4096, 64],
].map(([cat, key, type, label, help, def, min, max, step]) => ({ cat, key, type, label, help, def, min, max, step }))
const CATS = [...new Set(SCHEMA.map(f => f.cat))]
const BYKEY = Object.fromEntries(SCHEMA.map(f => [f.key, f]))
const PRICES = [...SHOP_GROUPS.flatMap(([, ks]) => ks.map(k => ({ key: k, name: DEFS[k].name, group: 'Item', def: DEFS[k].price }))),
  ...Object.entries(PARTS).flatMap(([t, p]) => Object.keys(p.items).map(k => ({ key: `part:${t}:${k}`, name: P(t, k).name, group: p.label, def: P(t, k).price })))]

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)
const defOf = k => k.startsWith('price:') ? undefined : BYKEY[k].def   // a price override's default is "no override"
const saved = k => k in S.cfgSaved ? S.cfgSaved[k] : defOf(k)
const val = k => k in S.cfgEdit ? S.cfgEdit[k] : saved(k)
const dirty = () => Object.keys(S.cfgEdit).filter(k => !same(S.cfgEdit[k], saved(k)))
function edit(k, v) { if (same(v, saved(k))) delete S.cfgEdit[k]; else S.cfgEdit[k] = v; render() }

function control(f) {
  const v = val(f.key), arg = f.key
  if (f.type === 'bool') return UI.toggle(v, 'cfgToggle', f.label, arg)
  if (f.type === 'number') return `<input class="entry num cfgnum" type="number" min="${f.min}" max="${f.max}" step="${f.step}" value="${v}" data-change="cfgNum" data-arg="${arg}" aria-label="${esc(f.label)}">`
  if (f.type === 'string') return `<input class="entry cfgtext" value="${esc(v)}" maxlength="40" data-change="cfgText" data-arg="${arg}" aria-label="${esc(f.label)}">`
  const list = f.type === 'jobs' ? JOBS : GROUPS, all = v === false
  return `<div class="chips" role="group" aria-label="${esc(f.label)}">${f.type === 'jobs' ? `<button class="chip"${attrs({ ...act('cfgEveryone', arg), 'aria-pressed': String(all) })}>Everyone</button>` : ''}${
    list.map(x => `<button class="chip"${attrs({ ...act('cfgChip', `${arg}|${x}`), 'aria-pressed': String(!all && v.includes(x)), disabled: all })}>${esc(x)}</button>`).join('')}</div>`
}
function row(f) {
  const over = !same(val(f.key), f.def), changed = f.key in S.cfgEdit
  return `<div class="setting cfgrow"><div><h3>${esc(f.label)}${changed ? ' <span class="badge">Unsaved</span>' : ''}</h3><div class="dim small">${esc(f.help) || '&nbsp;'}</div>
    <div class="small muted">Default: ${esc(Array.isArray(f.def) ? f.def.join(', ') : String(f.def))}${over ? ` · ${UI.btn('Reset', act('cfgReset', f.key), { kind: 'sm linkbtn' })}` : ''}</div></div>${control(f)}</div>`
}

PAGES.admin = {
  title: 'Server config', icon: 'settings',
  render() {
    const n = dirty().length, cat = S.tab.cfg || CATS[0], jobChanged = Object.keys(S.cfgEdit).concat(Object.keys(S.cfgSaved)).some(k => k.startsWith('Job.') || k === 'AllowedJobs')
    const bar = `<div class="panel row wrap cfgbar"><div class="grow"><h2>Server config</h2><div class="dim small">Changes are saved to data/nrack/config.json and sent to every player. Defaults live in lua/nrack/sh_00_config.lua.</div></div>
      <span class="${n ? 'warn' : 'muted'} nowrap">${n ? `${n} unsaved change${n > 1 ? 's' : ''}` : 'No unsaved changes'}</span>
      ${UI.btn('Discard', act('cfgDiscard'), { disabled: !n })}${UI.btn('Save', act('cfgSave'), { kind: 'primary', disabled: !n })}</div>`
    const notice = jobChanged ? UI.alert('warn', 'warn', 'Job changes apply after a map change', 'DarkRP creates jobs when the map loads. Prices and limits apply at once.') : ''
    const body = cat === 'Prices' ? prices() : `<div class="panel">${SCHEMA.filter(f => f.cat === cat).map(row).join('')}</div>`
    return `${bar}${notice}${UI.tabs([...CATS, 'Prices'].map(c => [c, c]), cat, 'cfgTab')}${body}`
  },
  mount() { filterRows((S.tab.cfgQ || '').toLowerCase()) },
}
function prices() {
  const mul = val('PriceMultiplier')
  return `<div class="panel flush cfgprices"><div class="phead"><h2>Prices</h2><input class="entry cfgsearch" type="search" placeholder="Search items" value="${esc(S.tab.cfgQ || '')}" data-input="cfgSearch" aria-label="Search items"></div>
    <div class="scroll">${UI.table([
      ['Item', r => `<div>${esc(r.name)}</div><div class="sub">${esc(r.group)}</div>`],
      ['Catalogue price', r => fmt.money(r.def), 'r'],
      ['With multiplier', r => fmt.money(r.def * mul), 'r'],
      ['Override', r => `<input class="entry num cfgnum" type="number" min="0" step="1" placeholder="None" value="${val('price:' + r.key) ?? ''}" data-change="cfgPrice" data-arg="${r.key}" aria-label="Price for ${esc(r.name)}">`, 'r'],
      ['', r => val('price:' + r.key) != null ? UI.btn('Reset', act('cfgReset', 'price:' + r.key), { kind: 'sm' }) : '', 'r'],
    ], PRICES)}</div></div>`
}
const filterRows = q => document.querySelectorAll('.page .cfgprices tbody tr').forEach(tr => { tr.hidden = !!q && !tr.cells[0].textContent.toLowerCase().includes(q) })

Object.assign(A, {
  cfgTab(c) { S.tab.cfg = c; render() },
  cfgToggle(k) { edit(k, !val(k)) },
  cfgNum(v, el) { const f = BYKEY[el.dataset.arg], n = Math.min(f.max, Math.max(f.min, +v)); if (Number.isNaN(+v) || v === '') return render(); if (n !== +v) toast('warn', `${f.label} kept between ${f.min} and ${f.max}`, `Set to ${n}.`); edit(f.key, n) },
  cfgText(v, el) { const t = v.trim(); if (!t) { render(); return toast('warn', 'Not changed', 'This cannot be empty.') } edit(el.dataset.arg, t) },
  cfgChip(arg) { const [k, x] = arg.split('|'), cur = val(k) || []; const next = cur.includes(x) ? cur.filter(y => y !== x) : [...cur, x]; if (!next.length) return toast('warn', 'Pick at least one', k === 'AllowedJobs' ? 'Or turn on Everyone.' : 'Someone must be able to open the config.'); edit(k, next) },
  cfgEveryone(k) { edit(k, val(k) === false ? ['Network Engineer'] : false) },
  cfgPrice(v, el) { const k = 'price:' + el.dataset.arg; if (v === '') return edit(k, undefined); const n = Math.max(0, Math.round(+v)); if (Number.isNaN(n)) return render(); edit(k, n) },
  cfgReset(k) { edit(k, defOf(k)) },
  cfgSearch(v) { S.tab.cfgQ = v; filterRows(v.toLowerCase()) },
  cfgDiscard() { S.cfgEdit = {}; render() },
  cfgSave() {
    const n = dirty().length
    for (const k of dirty()) { const v = S.cfgEdit[k]; if (v === undefined || same(v, defOf(k))) delete S.cfgSaved[k]; else S.cfgSaved[k] = v }
    S.cfgEdit = {}; render(); toast('good', `Saved ${n} change${n > 1 ? 's' : ''}`, 'Sent to every player. In game this writes data/nrack/config.json.')
  },
})
addCSS(`.cfgbar{gap:1.2rem 1.6rem}.cfgrow h3 .badge{margin-left:.6rem;vertical-align:middle}.cfgnum{width:12rem;text-align:right}.cfgtext{width:24rem}
.cfgsearch{width:26rem}.chips{display:flex;flex-wrap:wrap;gap:.6rem;justify-content:flex-end;max-width:46rem}
.chip{height:3rem;padding:0 1.2rem;border-radius:1.5rem;box-shadow:inset 0 0 0 1px var(--border);white-space:nowrap;color:var(--textDim)}
.chip[aria-pressed=true]{background:var(--primary);color:#fff;box-shadow:none}.chip:hover:not(:disabled):not([aria-pressed=true]){background:var(--panelAlt)}
.btn.linkbtn{height:auto;padding:0;background:none;box-shadow:none;color:var(--primaryText);font-weight:400}.btn.linkbtn:hover:not(:disabled){background:none;text-decoration:underline}`)
})()
