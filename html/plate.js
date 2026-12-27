// The windows for custom number plates: the mechanic writes one, the owner of the car says yes or no.
const plateBox = document.getElementById('plate')
const N = { page: '', data: null, text: '', busy: false }

const tidy = (text) => text.toUpperCase().replace(/[^A-Z0-9 ]/g, '').replace(/ +/g, ' ').replace(/^ /, '').slice(0, 8)
const plateView = (text) => h('div', { class: 'np', 'aria-label': text || t('plate_new') }, h('small', {}, 'SAN ANDREAS'), h('b', {}, text || '\u2013 \u2013 \u2013'))

function plateToast(key) {
  plateBox.querySelector('.toast')?.remove()
  const el = h('div', { class: 'toast', role: 'alert' }, t(key))
  plateBox.querySelector('.screen')?.append(el)
  setTimeout(() => el.remove(), 4500)
}

async function sendPlate(name, data) {
  if (N.busy) return
  N.busy = true
  drawPlate()
  const res = await post(name, data)
  N.busy = false
  if (plateBox.hidden) return
  drawPlate()
  if (!res.ok) plateToast(res.err || 'err_generic')
}

function makeView(d) {
  const view = h('div', {}, plateView(N.text))
  const order = () => { if (N.text.trim()) sendPlate('plateOrder', { net: d.net, text: N.text.trim(), price: d.price }) }
  const go = h('button', { class: 'btn go', disabled: N.busy || !N.text.trim(), onclick: order }, t(d.own ? 'plate_make' : 'plate_ask'))
  const input = h('input', { type: 'text', id: 'plate-text', maxLength: 8, value: N.text, autocomplete: 'off', spellcheck: false, disabled: N.busy,
    oninput: () => {
      const at = input.selectionStart - (input.value.length - tidy(input.value).length)
      N.text = input.value = tidy(input.value)
      input.setSelectionRange(at, at)
      view.replaceChildren(plateView(N.text))
      go.disabled = !N.text.trim()
    },
    onkeydown: (e) => { if (e.key === 'Enter') order() },
    onfocus: () => post('plateTyping', { on: true }), onblur: () => post('plateTyping', { on: false }) })
  return [view, h('label', { class: 'lab', htmlFor: 'plate-text' }, t('plate_new')), input, h('p', { class: 'note' }, t('plate_rules')),
    field(t('panel_car'), `${d.car} \u00b7 ${d.plate}`),
    h('div', { class: 'quote' }, h('span', {}, t(d.own ? 'plate_cost' : 'plate_price')), h('b', {}, money(d.price))),
    d.own ? null : h('p', { class: 'note' }, t('plate_share', money(d.pay))), go]
}

function offerView(d) {
  return [h('p', { class: 'ask' }, t('plate_offer', d.mechanic)), plateView(d.text), field(t('panel_car'), `${d.car} \u00b7 ${d.plate}`),
    h('div', { class: 'quote' }, h('span', {}, t('panel_price')), h('b', {}, money(d.price))), h('p', { class: 'note' }, t('plate_offer_note')),
    h('button', { class: 'btn go', disabled: N.busy, onclick: () => sendPlate('plateAnswer') }, t('plate_accept')),
    h('button', { class: 'btn', disabled: N.busy, onclick: () => post('plateClose') }, t('plate_decline'))]
}

function drawPlate() {
  const label = t('app_close')
  plateBox.replaceChildren(h('div', { class: 'screen' },
    h('div', { class: 'head' }, h('div', { class: 'logo' }, icon('wrench')), h('h2', {}, t('plate_title')),
      h('button', { class: 'x', title: label, 'aria-label': label, onclick: () => post('plateClose') }, icon('close'))),
    h('div', { class: 'body' }, N.page === 'offer' ? offerView(N.data) : makeView(N.data))))
}

window.addEventListener('message', ({ data }) => {
  if (data.action === 'closePlate') plateBox.hidden = true
  if (data.action === 'openPlate') {
    S.labels = data.labels
    Object.assign(N, { page: data.page, data: data.data, text: '', busy: false })
    plateBox.hidden = false
    drawPlate()
    plateBox.querySelector(data.page === 'make' ? 'input' : '.btn:not(.go)')?.focus()
  }
})
window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !plateBox.hidden) post('plateClose') })
