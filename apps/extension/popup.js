const $ = (id) => document.getElementById(id)
const ask = (action, more) => new Promise((done) => chrome.runtime.sendMessage({ action, ...more }, (r) => { void chrome.runtime.lastError; done(r || { state: 'closed' }) }))
const make = (tag, props = {}, ...kids) => { const el = Object.assign(document.createElement(tag), props); el.append(...kids); return el }
let tab, timer

const say = (text) => { $('say').textContent = text; clearTimeout(timer); timer = setTimeout(() => ($('say').textContent = ''), 3000) }
async function copy(text, label) { await navigator.clipboard.writeText(text); say(`${label} copié`) }

function entry(e, here) {
  const buttons = []
  const button = (text, run, go) => buttons.push(make('button', { textContent: text, className: go ? 'go' : '', onclick: run }))
  if (e.otp) button('Code', async () => { const r = await ask('get', { entry: e.id }); r.code ? copy(r.code.code, `Code ${r.code.code}`) : say('Code illisible') })
  if (here) button('Remplir', () => { chrome.tabs.sendMessage(tab.id, { action: 'fill-entry', entry: e.id }).catch(() => {}); window.close() }, true)
  else if (e.password) button('Copier', async () => { const r = await ask('get', { entry: e.id }); copy(r.password || '', 'Mot de passe') }, true)
  return make('div', { className: 'entry' }, make('span', { className: 'badge', textContent: (e.title[0] || '?').toUpperCase() }), make('span', { className: 'who' }, make('b', { textContent: e.title }), make('small', { textContent: e.username || e.url || '' })), ...buttons)
}
function message(title, text, button, run) {
  $('q').hidden = document.querySelector('footer').hidden = true
  const box = make('div', { className: 'empty' }, make('b', { textContent: title }), text)
  if (button) box.append(make('button', { className: 'big', textContent: button, onclick: run }))
  $('list').replaceChildren(box)
}
async function draw() {
  const text = $('q').value.trim(), r = await ask(text ? 'search' : 'find', text ? { text } : { url: tab?.url || '' })
  if (r.state === 'missing') return message("L'application manque", 'Installe PassApp sur cet ordinateur, puis ouvre-la une fois.')
  if (r.state === 'closed') return message("PassApp n'est pas lancé", 'Les mots de passe restent dans l\'application.', 'Ouvrir PassApp', async () => { await ask('show'); again() })
  if (r.state === 'locked') return message('PassApp est verrouillé', 'Entre ton mot de passe maître dans l\'application.', 'Déverrouiller', async () => { await ask('show'); again() })
  if (r.state === 'unpaired') return message('Relier ce navigateur', 'PassApp te demandera de confirmer, une seule fois.', 'Relier', async () => { await ask('pair'); draw() })
  $('q').hidden = document.querySelector('footer').hidden = false
  const list = r.entries || []
  $('list').replaceChildren(...(list.length ? list.map((e) => entry(e, !text)) : [make('div', { className: 'empty', textContent: text ? 'Aucun compte trouvé.' : 'Aucun compte pour ce site.' })]))
}
async function again() { for (let i = 0; i < 60; i++) { await new Promise((r) => setTimeout(r, 1000)); await draw(); if (!$('q').hidden) return } }

$('q').addEventListener('input', draw)
$('app').onclick = () => ask('show')
$('make').onclick = () => {
  const groups = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '!@#$%&*-_=+?'], all = groups.join('')
  const pick = (max) => { const limit = Math.floor(2 ** 32 / max) * max, box = new Uint32Array(1); do crypto.getRandomValues(box); while (box[0] >= limit); return box[0] % max }
  const letters = groups.map((g) => g[pick(g.length)])
  while (letters.length < 20) letters.push(all[pick(all.length)])
  for (let i = letters.length - 1; i > 0; i--) { const j = pick(i + 1); [letters[i], letters[j]] = [letters[j], letters[i]] }
  copy(letters.join(''), 'Mot de passe de 20 caractères')
}
chrome.tabs.query({ active: true, currentWindow: true }).then(([t]) => { tab = t; try { $('site').textContent = new URL(t.url).hostname.replace(/^www\./, '') } catch {} draw() })
