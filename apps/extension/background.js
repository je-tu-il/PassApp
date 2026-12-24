/**
 * PassApp - Background Service Worker (Manifest V3)
 * Gère le raccourci global Ctrl+Shift+L et la communication inter-scripts.
 */

chrome.commands.onCommand.addListener(async (command) => {
  if (command === 'autofill') {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true })
    if (tab && tab.id) {
      chrome.tabs.sendMessage(tab.id, { action: 'passapp_autofill' }).catch(() => {
        // Le content script peut ne pas être injecté sur les pages spéciales (ex: chrome://)
      })
    }
  }
})

// Même site seulement : « google » dans un titre ne suffit pas, google.exemple.com n'est pas google.com
function hostOf(url) {
  try { return new URL(url.includes('://') ? url : 'https://' + url).hostname.toLowerCase().replace(/^www\./, '') } catch { return '' }
}
function sameSite(entry, host) {
  const saved = hostOf(entry.url || entry.title || '')
  return saved.includes('.') && host !== '' && (host === saved || host.endsWith('.' + saved))
}

chrome.runtime.onMessage.addListener((request, sender, sendResponse) => {
  // L'adresse vient du navigateur, pas de la page
  const host = hostOf(sender.tab?.url || request.url || '')
  if (request.action === 'get_matching_entries') {
    chrome.storage.local.get(['passapp_vault_entries'], (result) => {
      sendResponse({ matches: (result.passapp_vault_entries || []).filter((entry) => sameSite(entry, host)), domain: host })
    })
    return true
  }
  if (request.action === 'save_generated' && sender.tab && host) {
    chrome.storage.local.get(['passapp_vault_entries'], (result) => {
      const entry = { id: crypto.randomUUID(), title: host, username: request.username, password: request.password, url: 'https://' + host, category: 'Personnel', favorite: false, updatedAt: new Date().toISOString() }
      chrome.storage.local.set({ passapp_vault_entries: [entry, ...(result.passapp_vault_entries || [])] }, () => sendResponse({ ok: !chrome.runtime.lastError }))
    })
    return true
  }
})
