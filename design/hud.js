// In-world view: what the player sees in game with the rack in front of them. Drawn in px from Screen.s, like the Lua HUD.
const HUD = {
  state: 'run', left: 45, t: 0,
  mmss: () => `${Math.floor(HUD.left / 60)}:${String(HUD.left % 60).padStart(2, '0')}`,
  render() {
    const rack = esc(S.rackName || 'Rack A'), steal = fmt.money(S.uncollected * .3), replay = UI.btn('Replay', { 'data-act': 'hudReplay' }, { kind: 'sm' })
    const atk = {
      run: `<div><h3>${rack} is under attack</h3><div class="dim small">Sol_Vex can steal up to ${steal}, cause a 3-minute outage or install a miner.</div></div>
        <div class="hud-cd num" data-hud-cd aria-label="Time left">${HUD.mmss()}</div>${UI.btn('Block attack', { 'data-act': 'hudBlock' }, { kind: 'danger' })}`,
      blocked: `<div><h3>Attack blocked</h3><div class="dim small">Sol_Vex cannot attack ${rack} again for 15 minutes.</div></div>${replay}`,
      lost: `<div><h3>Attack succeeded</h3><div class="dim small">Sol_Vex could take up to ${steal}. Raise your defence on the Security page.</div></div>${replay}`,
    }[HUD.state]
    const sw = S.devs.find(d => def(d).kind === 'switch')
    return `<div class="hud"><svg class="hud-world" aria-hidden="true"></svg>
      <svg class="xhair" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2v7M12 15v7M2 12h7M15 12h7" stroke="#000" stroke-opacity=".6" stroke-width="4" stroke-linecap="round"/><path d="M12 2v7M12 15v7M2 12h7M15 12h7" stroke="#fff" stroke-width="2" stroke-linecap="round"/></svg>
      <div class="box hud-card" data-hud-card></div>
      <div class="box hud-alert ${HUD.state}" role="region" aria-label="Attack alert">${atk}</div>
      <div class="box hud-cable" role="region" aria-label="Cable tool"><b>Cable tool</b>${UI.badge('Cat6A · 10 Gbps')}
        <span>Plugged from ${esc(sw ? name(sw) : 'Switch 24')} port 8 → aim at a port</span>
        <span class="row nowrap"><span class="num">2.1 m of 10 m</span>${UI.meter(2.1, 10, 'Cable length used')}</span>
        <span class="row nowrap"><span class="key">LMB</span>Plug <span class="key">RMB</span>Cancel <span class="key">R</span>Change cable</span></div></div>`
  },
  mount(root) {
    const host = root.querySelector('.hud'), W = host.clientWidth, H = host.clientHeight, s = Screen.s, U = S.rackU || 42
    const k = H * .8 / (U * 1.75 + .8), rw = 22 * k, rh = (U * 1.75 + .8) * k, x0 = (W - rw) / 2, y0 = (H - rh) / 2
    const ix = x0 + 1.5 * k, iy = y0 + .4 * k, floor = y0 + rh, size = d => def(d).u || 1
    const yOf = d => iy + (U - (d.u + size(d) - 1)) * 1.75 * k
    let g = `<defs><linearGradient id="hw" x2="0" y2="1"><stop offset="0" stop-color="hsl(216 14% 8%)"/><stop offset=".4" stop-color="hsl(216 13% 11%)"/><stop offset=".75" stop-color="hsl(216 12% 13.500%)"/><stop offset="1" stop-color="hsl(216 12% 14.500%)"/></linearGradient>
      <linearGradient id="hf" x2="0" y2="1"><stop offset="0" stop-color="hsl(30 6% 13%)"/><stop offset=".5" stop-color="hsl(30 6% 9%)"/><stop offset="1" stop-color="hsl(30 6% 7%)"/></linearGradient>
      <radialGradient id="hs"><stop offset="0" stop-color="#000" stop-opacity=".55"/><stop offset=".6" stop-color="#000" stop-opacity=".2"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient></defs>
      <rect width="${W}" height="${floor}" fill="url(#hw)"/><rect y="${floor}" width="${W}" height="${Math.max(0, H - floor)}" fill="url(#hf)"/>
      <ellipse cx="${W / 2}" cy="${floor}" rx="${rw * .8}" ry="${2.5 * k}" fill="url(#hs)"/>
      <rect x="${x0}" y="${y0}" width="${rw}" height="${rh}" rx="${.3 * k}" fill="#101215"/>`
    for (const x of [x0 + .2 * k, x0 + rw - 1.3 * k]) g += `<rect x="${x}" y="${iy}" width="${1.1 * k}" height="${U * 1.75 * k}" fill="#2b3036"/>`
    for (const d of S.devs) g += face(d, ix, yOf(d), k)
    host.querySelector('.hud-world').innerHTML = g

    // the device under the crosshair gets the hover card
    const cy = H / 2, d = S.devs.find(d => cy >= yOf(d) && cy < yOf(d) + size(d) * 1.75 * k), card = host.querySelector('[data-hud-card]'), key = '<div class="small"><span class="key">E</span> Open rack</div>'
    if (d) {
      const cs = S.contracts.filter(c => c.server === d.id), unpaid = cs.filter(c => c.state && c.state !== 'ok').length
      const st = S.restarting?.[d.id] ? ['warn', 'Restarting after update'] : running(d) ? ['good', 'Running'] : ['bad', startProblem(d) || (S.breaker ? 'Off: breaker tripped' : 'Off')]
      const ur = size(d) > 1 ? `U${d.u}–${d.u + size(d) - 1}` : `U${d.u}`
      card.innerHTML = `<div><h3 class="ell">${esc(name(d))}</h3><div class="dim small">${esc(def(d).name)} · ${ur}</div></div>${UI.status(...st)}
        ${def(d).kind === 'server' ? `<div class="small">${cs.length} contract${cs.length === 1 ? '' : 's'}${unpaid ? ` · ${unpaid} not paid` : ''}</div>` : ''}
        <div class="small dim num">Drawing ${fmt.w(drawW(d))}</div>${key}`
    } else card.innerHTML = `<div><h3>Empty U</h3><div class="dim small">U${U - Math.floor((cy - iy) / (1.75 * k))} · free</div></div>${key}`
    card.style.left = Math.max(16 * s, Math.min(x0 + rw + 24 * s, W - card.offsetWidth - 16 * s)) + 'px'
    card.style.top = cy + 'px'

    clearInterval(HUD.t)
    HUD.t = setInterval(() => {
      const el = document.querySelector('[data-hud-cd]')
      if (!el) return clearInterval(HUD.t)
      if (--HUD.left <= 0) { HUD.state = 'lost'; return render() }
      el.textContent = HUD.mmss()
    }, 1000)
  },
}
Object.assign(A, {
  hudBlock() { HUD.state = 'blocked'; toast('good', 'Attack blocked', `Sol_Vex cannot attack ${S.rackName || 'Rack A'} again for 15 minutes.`); render() },
  hudReplay() { HUD.state = 'run'; HUD.left = 45; render() },
})
// HUD is world overlay: always dark, whatever the app theme
addCSS(`.hud{--text:#f1f4f9;--textDim:hsl(216 14% 76%);--textMuted:hsl(216 10% 64%);--panelHi:hsl(216 12% 24%);--panelAlt:hsl(216 12% 18%);--border:hsl(216 11% 32%);--success:#3fbf74;--warn:#e8ac2f;--error:#f0605c;--primaryText:#74aeff;--series1:#3b87f0;color:var(--text);overflow:hidden}
.hud-world{position:absolute;inset:0;width:100%;height:100%}
.hud .xhair{position:absolute;left:50%;top:50%;width:2.4rem;height:2.4rem;transform:translate(-50%,-50%);pointer-events:none}
.hud-card{position:absolute;transform:translateY(-50%);display:grid;gap:.8rem;min-width:22rem;max-width:34rem}
.hud-alert{position:absolute;left:50%;top:2.4rem;transform:translateX(-50%);width:min(64rem,calc(100% - 4rem));display:flex;align-items:center;gap:1.6rem;box-shadow:inset .4rem 0 var(--error)}
.hud-alert>div:first-child{flex:1;min-width:0}
.hud-alert.blocked{box-shadow:inset .4rem 0 var(--success)}
.hud-cd{font-size:var(--f-head);font-weight:700;color:var(--error)}
.hud-cable{position:absolute;left:50%;bottom:2.4rem;transform:translateX(-50%);display:flex;flex-wrap:wrap;justify-content:center;align-items:center;gap:1rem 2rem;width:max-content;max-width:calc(100% - 4rem)}
.hud-cable .meter{width:8rem}
.hud .key{margin-right:.4rem}`)
