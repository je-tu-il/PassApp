/* Relie les pages à l'application PassApp. L'extension ne garde aucun mot de passe : elle demande, l'app répond. */
const HOST = 'com.passapp.desktop'
let port = null, next = 1
const waiting = new Map()

function connect() {
  if (port) return port
  port = chrome.runtime.connectNative(HOST)
  port.onMessage.addListener((m) => { waiting.get(m.id)?.(m); waiting.delete(m.id) })
  port.onDisconnect.addListener(() => {
    const missing = /not found|introuvable|No such/i.test(chrome.runtime.lastError?.message || '')
    port = null
    for (const done of waiting.values()) done({ state: missing ? 'missing' : 'closed' })
    waiting.clear()
  })
  return port
}
async function key() {
  const kept = await chrome.storage.local.get('key')
  if (kept.key) return kept.key
  const fresh = [...crypto.getRandomValues(new Uint8Array(32))].map((b) => b.toString(16).padStart(2, '0')).join('')
  await chrome.storage.local.set({ key: fresh })
  return fresh
}
async function ask(action, more = {}) {
  const message = { ...more, action, key: await key(), id: next++ }
  return new Promise((done) => {
    waiting.set(message.id, done)
    try { connect().postMessage(message) } catch { waiting.delete(message.id); done({ state: 'missing' }) }
  })
}
const browserName = () => navigator.brave ? 'Brave' : /Edg\//.test(navigator.userAgent) ? 'Edge' : /Firefox\//.test(navigator.userAgent) ? 'Firefox' : /OPR\//.test(navigator.userAgent) ? 'Opera' : /Vivaldi/.test(navigator.userAgent) ? 'Vivaldi' : 'Chrome'

async function pair() {
  const answer = await ask('pair', { name: browserName() })
  if (answer.state === 'ready') {
    // L'ancienne version gardait les mots de passe dans le navigateur : ils passent dans l'app, puis disparaissent d'ici.
    const { passapp_vault_entries: old } = await chrome.storage.local.get('passapp_vault_entries')
    if (!old?.length || (await ask('import', { entries: old })).ok) await chrome.storage.local.remove('passapp_vault_entries')
  }
  return answer
}

// En mémoire seulement, et hors de portée des pages
chrome.storage.session?.setAccessLevel?.({ accessLevel: 'TRUSTED_CONTEXTS' })
chrome.storage.local.setAccessLevel?.({ accessLevel: 'TRUSTED_CONTEXTS' }).catch(() => {})
const pendingKey = (tab) => 'pending-' + tab
const forget = (tab) => chrome.storage.session.remove(pendingKey(tab))
chrome.tabs.onRemoved.addListener(forget)

async function fromPage(m, sender) {
  const url = sender.url || '', tab = sender.tab.id // L'adresse vient du navigateur, pas de la page
  const host = new URL(url).hostname
  switch (m.action) {
    case 'find': return ask('find', { url })
    case 'get': return ask('get', { url, entry: String(m.entry) })
    case 'show': return ask('show')
    case 'pair': return pair()
    case 'username': return chrome.storage.session.set({ ['user-' + tab]: { host, username: String(m.username).slice(0, 200) } })
    case 'typed': {
      let username = String(m.username || '')
      if (!username) {
        const last = (await chrome.storage.session.get('user-' + tab))['user-' + tab]
        if (last?.host === host) username = last.username
      }
      const login = { url, username, password: String(m.password || '').slice(0, 1000) }
      const answer = await ask('compare', login)
      if (!['new', 'changed'].includes(answer.status)) return { status: answer.status }
      await chrome.storage.session.set({ [pendingKey(tab)]: { ...login, host, status: answer.status, at: Date.now() } })
      return { status: answer.status, username }
    }
    // La page suivante demande s'il reste quelque chose à proposer. Le mot de passe n'y est jamais renvoyé.
    case 'pending': {
      const kept = (await chrome.storage.session.get(pendingKey(tab)))[pendingKey(tab)]
      if (!kept || Date.now() - kept.at > 120000) return {}
      return { status: kept.status, username: kept.username, host: kept.host }
    }
    case 'save': {
      const kept = (await chrome.storage.session.get(pendingKey(tab)))[pendingKey(tab)]
      await forget(tab)
      return kept ? ask('save', { url: kept.url, username: kept.username, password: kept.password }) : { error: 'Trop tard, reconnecte-toi pour enregistrer.' }
    }
    case 'dismiss': return forget(tab)
  }
}
async function fromPopup(m) {
  switch (m.action) {
    case 'find': return ask('find', { url: m.url })
    case 'search': return ask('search', { text: m.text })
    case 'get': return ask('get', { entry: m.entry, anywhere: true })
    case 'show': return ask('show')
    case 'pair': return pair()
  }
}
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  const own = !sender.tab && sender.url?.startsWith(chrome.runtime.getURL(''))
  if (!own && !sender.tab) return
  Promise.resolve(own ? fromPopup(m) : fromPage(m, sender)).then((r) => reply(r || {}), () => reply({ state: 'closed' }))
  return true
})
chrome.commands.onCommand.addListener(async (command) => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true })
  if (command === 'autofill' && tab?.id) chrome.tabs.sendMessage(tab.id, { action: 'fill' }).catch(() => {})
})
