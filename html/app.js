// The job panel, and the window to call a mechanic.
const panel = document.getElementById('panel')
const app = document.getElementById('app')
const S = { labels: {}, info: null, busy: false }

function h(tag, props, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue
    if (k === 'class') el.className = v
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v)
    else if (k.includes('-')) el.setAttribute(k, v)
    else el[k] = v
  }
  for (const kid of kids.flat()) if (kid !== null && kid !== undefined && kid !== false) el.append(kid)
  return el
}

const NS = 'http://www.w3.org/2000/svg'
const PATHS = {
  wrench: 'M22 6.5a5.5 5.5 0 0 1-7.6 5.1L6.8 19.2a2.6 2.6 0 0 1-3.7-3.7l7.6-7.6A5.5 5.5 0 0 1 17.6 1l-3.2 3.2.6 2.8 2.8.6L21.4 4c.4.8.6 1.6.6 2.5z',
  close: 'M6 6l12 12M18 6L6 18',
}
function icon(name) {
  const svg = document.createElementNS(NS, 'svg')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(NS, 'path')
  path.setAttribute('d', PATHS[name])
  svg.append(path)
  return svg
}

const money = (n) => '$' + Number(n || 0).toLocaleString('en-US')
const row = (label, value) => h('div', { class: 'mrow' }, h('span', {}, label), h('b', {}, value))
const t = (key, ...args) => args.reduce((text, a) => text.replace('%s', a), S.labels[key] ?? key)

/* job panel */
function drawPanel(d) {
  const parts = [h('h1', {}, d.title), h('div', { class: 'status' }, d.status), ...d.rows.map(([a, b]) => row(a, b))]
  if (d.hint) parts.push(h('div', { class: 'hint' }, d.hint))
  if (d.foot) parts.push(h('div', { class: 'foot' }, ...d.foot.map(([a, b]) => row(a, b))))
  panel.className = ['right', 'left', 'top-left', 'top'].includes(d.position) ? d.position : 'right'
  panel.replaceChildren(...parts)
}

/* call window */
async function post(name, data = {}) {
  try {
    const res = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(data) })
    return (await res.json()) || {}
  } catch {
    return { ok: false, err: 'err_generic' }
  }
}

function toast(key) {
  app.querySelector('.toast')?.remove()
  const el = h('div', { class: 'toast', role: 'alert' }, t(key))
  app.querySelector('.screen')?.append(el)
  setTimeout(() => el.remove(), 3500)
}

async function run(name, data) {
  if (S.busy) return
  S.busy = true
  drawApp()
  const res = await post(name, data)
  const info = await post('info')
  S.busy = false
  if (info.ok) S.info = info
  drawApp()
  if (!res.ok) toast(res.err || 'err_generic')
}

const field = (label, value) => h('div', { class: 'field' }, h('div', { class: 'sub' }, label), h('div', { class: 'val' }, value))
const button = (cls, text, onclick, disabled) => h('button', { class: 'btn ' + cls, onclick, disabled: disabled || S.busy }, text)

function callView({ call }) {
  const status = call.working ? 'call_working' : call.state !== 'open' ? 'call_taken' : 'call_open'
  const dist = call.dist >= 1000 ? (call.dist / 1000).toFixed(1) + ' km' : call.dist + ' m'
  return [
    h('div', { class: 'big' }, icon('wrench'), h('div', {}, t(status))),
    call.mechanic && field(t('panel_mechanic'), call.mechanic),
    call.dist && !call.working ? field(t('panel_distance'), dist) : null,
    field(t('panel_price'), money(call.price)),
    button('stop', t('app_cancel'), () => run('cancel')),
  ]
}

function carView({ car, err, mechanics, ai }) {
  const parts = [h('div', { class: mechanics > 0 || ai ? 'chip' : 'chip none' }, mechanics > 0 ? t('app_mechanics', mechanics) : t(ai ? 'app_ai' : 'err_no_mechanic'))]
  if (!car) parts.push(h('p', { class: 'note' }, t(err || 'err_no_car')))
  else {
    parts.push(field(t('panel_car'), `${car.name} · ${String(car.plate || '').trim()}`), field(t('app_damage'), car.damage + '%'))
    if (car.tyres > 0) parts.push(field(t('app_tyres'), String(car.tyres)))
    parts.push(h('div', { class: 'quote' }, h('span', {}, t(car.workshop ? 'app_price_shop' : 'app_price_here')), h('b', {}, money(car.price))))
    if (car.cheaper && car.cheaper < car.price) parts.push(h('p', { class: 'note' }, t('app_cheaper', money(car.cheaper))))
    parts.push(h('p', { class: 'note' }, t('app_note')))
  }
  parts.push(button('go', t('app_call'), () => run('call', { net: car.net, price: car.price }), !car || (mechanics < 1 && !ai)), button('', t('app_refresh'), () => run('info')))
  return parts
}

function drawApp() {
  if (!S.info) return
  const label = t('app_close')
  app.replaceChildren(h('div', { class: 'screen' },
    h('div', { class: 'head' }, h('div', { class: 'logo' }, icon('wrench')), h('h2', {}, t('app_title')),
      h('button', { class: 'x', title: label, 'aria-label': label, onclick: () => post('close') }, icon('close'))),
    h('div', { class: 'body' }, S.info.call ? callView(S.info) : carView(S.info))))
}

window.addEventListener('message', ({ data }) => {
  if (data.action === 'hide') panel.hidden = true
  if (data.action === 'panel') { drawPanel(data); panel.hidden = false }
  if (data.action === 'closeApp') app.hidden = true
  if (data.action === 'openApp') {
    Object.assign(S, { labels: data.labels, info: data.info, busy: false })
    drawApp()
    app.hidden = false
    app.querySelector('.btn:not(:disabled)')?.focus()
  }
  if (data.action === 'info' && data.info.ok && !S.busy) { S.info = data.info; drawApp() }
})
window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !app.hidden) post('close') })
