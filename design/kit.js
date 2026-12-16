// Generic components. Each function here maps to one NUI factory in phase 2. Nothing in this file knows about racks.
const ICONS = {
  overview: 'M4 13h6V4H4zM14 20h6v-9h-6zM4 20h6v-3H4zM14 7h6V4h-6z',
  rack: 'M5 3h14v18H5zM5 9h14M5 15h14M8 6h.01M8 12h.01M8 18h.01',
  server: 'M4 5h16v6H4zM4 13h16v6H4zM7 8h.01M7 16h.01M11 8h6M11 16h6',
  ports: 'M4 6h16v12H4zM8 18v-4h8v4M9 6v3M12 6v3M15 6v3',
  topology: 'M9 3h6v5H9zM3 16h6v5H3zM15 16h6v5h-6zM12 8v4M6 16v-4h12v4',
  internet: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18',
  power: 'M13 3 5 14h6l-1 7 8-11h-6z',
  contracts: 'M6 3h9l4 4v14H6zM14 3v5h5M9 12h7M9 16h7',
  security: 'M12 3l8 3v6c0 5-3.500 7.500-8 9-4.500-1.500-8-4-8-9V6z',
  pentest: 'M4 5h16v14H4zM7 9l3 3-3 3M12 15h5',
  shop: 'M3 4h3l2 11h10l2-8H7M9 20h.01M17 20h.01',
  settings: 'M4 7h9M17 7h3M4 17h3M11 17h9M15 5v4M9 15v4',
  close: 'M6 6l12 12M18 6 6 18', check: 'M5 12l5 5 9-10', warn: 'M12 4 2.500 20h19zM12 10v5M12 17.500h.01',
  up: 'M6 14l6-6 6 6', down: 'M6 10l6 6 6-6', plus: 'M12 5v14M5 12h14', minus: 'M5 12h14',
  cable: 'M7 3v5M11 3v5M5 8h8v4a4 4 0 0 1-8 0zM9 16v2a3 3 0 0 0 6 0v-6a3 3 0 0 1 6 0v9',
  antenna: 'M12 10v11M8 21h8M8.500 13a5 5 0 1 1 7 0M5.500 16a9 9 0 1 1 13 0', search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM16 16l5 5',
}
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]))
const attrs = o => Object.entries(o || {}).filter(([, v]) => v != null && v !== false).map(([k, v]) => ` ${k}="${esc(v === true ? '' : v)}"`).join('')
const act = (name, arg) => ({ 'data-act': name, 'data-arg': arg })

const UI = {
  icon: n => `<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="${ICONS[n]}"/></svg>`,
  btn: (text, a, { kind = '', icon, disabled, title } = {}) =>
    `<button class="btn ${kind}"${attrs({ ...a, disabled, title, 'aria-label': text ? null : title })}>${icon ? UI.icon(icon) : ''}${esc(text)}</button>`,
  badge: t => `<span class="badge">${esc(t)}</span>`,
  status: (kind, t) => `<span class="status"><i class="dot ${kind}"></i>${esc(t)}</span>`,
  seg: (opts, val, name) => `<div class="seg" role="group">${opts.map(([v, l]) => `<button${attrs({ ...act(name, v), 'aria-pressed': String(v === val) })}>${esc(l)}</button>`).join('')}</div>`,
  tabs: (opts, val, name) => `<div class="tabs" role="tablist">${opts.map(([v, l]) => `<button role="tab"${attrs({ ...act(name, v), 'aria-selected': String(v === val) })}>${esc(l)}</button>`).join('')}</div>`,
  toggle: (on, name, label, arg) => `<button class="toggle" role="switch"${attrs({ ...act(name, arg), 'aria-checked': String(!!on), 'aria-label': label })}></button>`,
  // warn at 80 %, bad at 98 %: same thresholds everywhere in the app
  level: f => f >= .98 ? 'bad' : f >= .8 ? 'warn' : '',
  meter: (v, max, label, kind) => { const f = max ? Math.min(1, v / max) : 0
    return `<span class="meter ${kind ?? UI.level(f)}" role="meter" aria-label="${esc(label || '')}" aria-valuenow="${Math.round(f * 100)}" aria-valuemin="0" aria-valuemax="100"><i style="transform:scaleX(${f.toFixed(3)})"></i></span>` },
  stat: (v, l, cls = '') => `<div class="stat"><div class="v num ${cls}">${v}</div><div class="l">${esc(l)}</div></div>`,
  kv: rows => `<div class="kv">${rows.map(([k, v]) => `<span>${esc(k)}</span><span>${v}</span>`).join('')}</div>`,
  alert: (kind, icon, title, body, action = '') => `<div class="alert"><span class="${kind}">${UI.icon(icon)}</span><div><h3>${esc(title)}</h3><div class="dim">${body}</div></div>${action}</div>`,
  empty: (title, body) => `<div class="empty"><h3>${esc(title)}</h3><div>${esc(body)}</div></div>`,
  setting: (title, body, control) => `<div class="setting"><div><h3>${esc(title)}</h3><div class="dim small">${body}</div></div>${control}</div>`,
  // cols: [label, rowFn, 'r'?]; row cells are HTML
  table: (cols, rows, { act: a, key, sel } = {}) => `<table><thead><tr>${cols.map(c => `<th class="${c[2] || ''}">${esc(c[0])}</th>`).join('')}</tr></thead><tbody>${
    rows.map(r => `<tr${a ? attrs({ ...act(a, key(r)), tabindex: 0, 'aria-selected': String(key(r) === sel) }) : ''}>${cols.map(c => `<td class="${c[2] || ''}">${c[1](r)}</td>`).join('')}</tr>`).join('')}</tbody></table>`,
  chart: (id, cfg) => { Chart.cfg[id] = cfg
    return `<div class="chart" data-chart="${id}"${cfg.h ? ` style="height:${cfg.h}rem"` : ''}></div>` },
  legend: s => `<div class="legend">${s.map(x => `<span><i style="background:${x.color}"></i>${esc(x.name)}</span>`).join('')}</div>`,
  toast(kind, title, body = '', action = '') {
    const t = document.createElement('div'); t.className = 'toast'; t.setAttribute('role', 'status')
    t.innerHTML = `<span class="${kind}">${UI.icon(kind === 'good' ? 'check' : 'warn')}</span><div class="grow"><h3>${esc(title)}</h3><div class="dim small">${esc(body)}</div></div>${action}`
    const box = document.querySelector('.toasts') || document.querySelector('.screen').appendChild(Object.assign(document.createElement('div'), { className: 'toasts' }))
    box.append(t); setTimeout(() => t.remove(), 4500)
  },
}

// Line chart. cfg: { series:[{name,color,data}], max, fmt, limit?, limitLabel?, span }
const Chart = {
  cfg: {},
  mount(root) { root.querySelectorAll('[data-chart]').forEach(el => Chart.draw(el, Chart.cfg[el.dataset.chart])) },
  draw(el, c) {
    const u = Screen.s, W = el.clientWidth, H = el.clientHeight, fs = Math.max(12, 12 * u)
    const L = fs * 5.2, R = 8 * u, T = fs, B = fs * 2, n = c.series[0].data.length
    const x = i => L + i / (n - 1) * (W - L - R), y = v => T + (1 - v / c.max) * (H - T - B)
    const grid = [0, .5, 1].map(f => `<line x1="${L}" x2="${W - R}" y1="${y(f * c.max)}" y2="${y(f * c.max)}" stroke="var(--divider)"/><text x="${L - 8 * u}" y="${y(f * c.max) + fs * .35}" text-anchor="end">${c.fmt(f * c.max)}</text>`).join('')
    const lines = c.series.map(s => `<polyline fill="none" stroke="${s.color}" stroke-width="2" stroke-linejoin="round" points="${s.data.map((v, i) => `${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(' ')}"/>`).join('')
    const lim = c.limit ? `<line x1="${L}" x2="${W - R}" y1="${y(c.limit)}" y2="${y(c.limit)}" stroke="var(--error)" stroke-width="1.5"/><text x="${W - R}" y="${y(c.limit) - 5}" text-anchor="end">${c.limitLabel}</text>` : ''
    el.innerHTML = `<svg role="img" aria-label="${esc(c.series.map(s => `${s.name} now ${c.fmt(s.data[n - 1])}`).join(', '))}">${grid}${lim}${lines}<text x="${L}" y="${H - fs * .3}">${c.span} min ago</text><text x="${W - R}" y="${H - fs * .3}" text-anchor="end">Now</text><line class="x" y1="${T}" y2="${H - B}" stroke="var(--textMuted)" visibility="hidden"/></svg><div class="tip" hidden></div>`
    const xl = el.querySelector('.x'), tip = el.querySelector('.tip')
    el.onpointermove = e => {
      const r = el.getBoundingClientRect(), px = (e.clientX - r.left) * W / r.width
      const i = Math.max(0, Math.min(n - 1, Math.round((px - L) / (W - L - R) * (n - 1))))
      xl.setAttribute('x1', x(i)); xl.setAttribute('x2', x(i)); xl.setAttribute('visibility', 'visible'); tip.hidden = false
      const ago = Math.round((n - 1 - i) / (n - 1) * c.span)
      tip.innerHTML = `<div class="dim">${ago ? ago + ' min ago' : 'Now'}</div>${c.series.map(s => `<div class="legend"><span><i style="background:${s.color}"></i>${esc(s.name)}</span><b class="num" style="color:var(--text);margin-left:auto">${c.fmt(s.data[i])}</b></div>`).join('')}`
      tip.style.left = Math.min(W - tip.offsetWidth, Math.max(0, x(i) + (x(i) > W * .6 ? -tip.offsetWidth - 10 : 10))) + 'px'
    }
    el.onpointerleave = () => { xl.setAttribute('visibility', 'hidden'); tip.hidden = true }
  },
}

// Same maths as the planned Lua: scale from the game resolution, floor 0.8 so 720p text stays readable, then the player's own setting.
const Screen = {
  w: 0, h: 0, s: 1, user: 1, res: '',
  layout() {
    const stage = document.querySelector('.stage'), scr = document.querySelector('.screen')
    const [w, h] = Screen.res ? Screen.res.split('x').map(Number) : [stage.clientWidth, stage.clientHeight]
    Screen.w = w; Screen.h = h
    Screen.s = Math.min(3, Math.max(.8, Math.min(w / 1920, h / 1080))) * Screen.user
    document.documentElement.style.fontSize = Screen.s * 10 + 'px'
    const fit = Math.min(1, stage.clientWidth / w, stage.clientHeight / h)
    scr.style.cssText = `width:${w}px;height:${h}px;transform:translate(${(stage.clientWidth - w * fit) / 2}px,${(stage.clientHeight - h * fit) / 2}px) scale(${fit})`
    const app = document.querySelector('.app')
    if (!app) return
    const aw = Math.min(w * .94, 1720 * Screen.s), ah = Math.min(h * .93, 980 * Screen.s)
    app.style.width = aw + 'px'; app.style.height = ah + 'px'
    app.classList.toggle('compact', aw / Screen.s < 1360)
  },
}
