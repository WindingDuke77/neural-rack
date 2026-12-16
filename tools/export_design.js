// Prints DEFS, BODY and each device's built-in port boxes from design/app.js as JSON, so the textures match the draft exactly.
const fs = require('fs'), path = require('path'), vm = require('vm')
const src = fs.readFileSync(path.join(__dirname, '..', 'design', 'app.js'), 'utf8')
const noop = () => {}, el = { insertAdjacentHTML: noop, addEventListener: noop }
const ctx = vm.createContext({ document: { head: el, addEventListener: noop, querySelector: () => null, querySelectorAll: () => [] }, addEventListener: noop, console, setInterval: noop, setTimeout: noop, UI: {}, Chart: {}, Screen: { s: 1 }, esc: String, attrs: () => '' })
// nic: per server chassis, the box around every network-card port any legal card combination can place (the card slot).
vm.runInContext(src + `
;const nicExtent = k => {
  const n = (DEFS[k].slots || {}).nic || 0, keys = Object.keys(PARTS.nic.items), builtIn = ports({ def: k }).length
  const combos = [[]]; for (let s = 0; s < n; s++) for (const c of combos.slice()) for (const key of keys) combos.push([...c, key])
  let r = null
  for (const nic of combos) for (const b of portBoxes({ def: k, parts: { nic } })) if (b.p.i > builtIn) {
    r = r ? { x0: Math.min(r.x0, b.x), y0: Math.min(r.y0, b.y), x1: Math.max(r.x1, b.x + b.w), y1: Math.max(r.y1, b.y + b.h) } : { x0: b.x, y0: b.y, x1: b.x + b.w, y1: b.y + b.h }
  }
  return r
}
globalThis.__out = JSON.stringify({ DEFS, BODY,
  boxes: Object.fromEntries(Object.keys(DEFS).map(k => [k, portBoxes({ def: k }).map(b => ({ x: b.x, y: b.y, w: b.w, h: b.h, conn: b.p.conn, i: b.p.i }))])),
  nic: Object.fromEntries(Object.keys(DEFS).filter(k => (DEFS[k].slots || {}).nic).map(k => [k, nicExtent(k)])) })`, ctx)
process.stdout.write(ctx.__out)
