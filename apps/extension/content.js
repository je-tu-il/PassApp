/* Repère les champs de connexion et propose les comptes de PassApp. L'affichage vit dans un cadre fermé : la page ne peut ni le lire ni le cliquer. */
;(() => {
  const visible = (el) => !el.disabled && !el.readOnly && el.getClientRects().length > 0 && el.offsetWidth > 20
  const scopeOf = (el) => el.form || el.closest('[role="form"], dialog, section, main') || document
  const words = (el) => [el.name, el.id, el.autocomplete, el.placeholder, el.getAttribute('aria-label'), el.labels?.[0]?.textContent].join(' ').toLowerCase()
  const ask = (action, more) => new Promise((done) => {
    try { chrome.runtime.sendMessage({ action, ...more }, (r) => { void chrome.runtime.lastError; done(r || { state: 'closed' }) }) } catch { done({ state: 'gone' }) }
  })

  // ---- Lecture du formulaire ----
  const isText = (el) => ['text', 'email', 'tel', 'number', ''].includes((el.getAttribute('type') || '').toLowerCase())
  const isOtp = (el) => isText(el) && (el.autocomplete === 'one-time-code' || /\b(otp|totp|2fa|mfa)\b|one.?time|verification.?code|code de (v[ée]rification|s[ée]curit[ée])|authenticat/.test(words(el))) && !/cvc|cvv|postal|zip/.test(words(el))
  const isUser = (el) => isText(el) && !isOtp(el) && !/search|recherche|coupon|promo/.test(words(el) + el.type) && (
    /username|email/.test(el.autocomplete) || /user|login|e-?mail|identifiant|pseudo/.test(words(el)) && /log.?in|sign.?in|connexion|connect|identif|auth|account|compte|password/i.test(`${location.pathname} ${el.form?.action || ''} ${el.form?.id || ''} ${el.form?.className || ''}`) ||
    !!el.form?.querySelector('input[type="password"]') && usernameFor([...el.form.querySelectorAll('input[type="password"]')].find(visible)) === el)
  const role = (el) => !(el instanceof HTMLInputElement) || !visible(el) ? null : el.type === 'password' ? 'password' : isOtp(el) ? 'otp' : isUser(el) ? 'user' : null

  function passwords(input) {
    const fields = [...scopeOf(input).querySelectorAll('input[type="password"]')].filter(visible)
    const isCurrent = (el) => el.autocomplete === 'current-password' || /current|actuel|ancien|\bold/.test(words(el))
    const isNew = (el) => el.autocomplete === 'new-password' || /confirm|repeat|retype|again|nouveau|\bnew|r[ée]p[ée]t|v[ée]rif/.test(words(el))
    const current = fields.filter((el) => isCurrent(el) && el.autocomplete !== 'new-password')
    let fresh = fields.filter((el) => isNew(el) && !current.includes(el))
    if (fields.length > 1) fresh = fields.filter((el) => !current.includes(el)) // deux champs : un mot de passe et sa confirmation
    if (fields.length === 3 && !current.length) current.push(fresh.shift())
    const scope = scopeOf(input)
    const text = `${scope.action || ''} ${scope.id || ''} ${scope === document ? '' : [...scope.querySelectorAll('button, input[type="submit"]')].map((el) => el.textContent || el.value).join(' ')}`
    if (fields.length === 1 && !fresh.length && !current.length && /sign.?up|register|inscri|cr[ée]er (un|mon|votre) compte|create (an |your )?account/i.test(text)) fresh = [...fields]
    return { fields, current, fresh }
  }
  function usernameFor(password) {
    if (!password) return null
    const inputs = [...scopeOf(password).querySelectorAll('input')].filter((el) => isText(el) && el.type !== 'number' && visible(el))
    const first = [...scopeOf(password).querySelectorAll('input[type="password"]')].find(visible) || password
    const before = inputs.filter((el) => el.compareDocumentPosition(first) & Node.DOCUMENT_POSITION_FOLLOWING)
    return inputs.find((el) => ['username', 'email'].includes(el.autocomplete)) || inputs.find((el) => el.type === 'email' || /user|login|e-?mail|identifiant/.test(words(el))) || before.at(-1) || null
  }

  // ---- Remplissage ----
  function put(el, value) {
    el.focus()
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(el, value) // React, Vue et Angular suivent
    for (const name of ['input', 'change']) el.dispatchEvent(new Event(name, { bubbles: true }))
  }
  function strongPassword(length = 20) {
    const groups = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '!@#$%&*-_=+?']
    const pick = (max) => { const limit = Math.floor(2 ** 32 / max) * max, box = new Uint32Array(1); do crypto.getRandomValues(box); while (box[0] >= limit); return box[0] % max }
    const letters = groups.map((g) => g[pick(g.length)]), all = groups.join('')
    while (letters.length < length) letters.push(all[pick(all.length)])
    for (let i = letters.length - 1; i > 0; i--) { const j = pick(i + 1); [letters[i], letters[j]] = [letters[j], letters[i]] }
    return letters.join('')
  }
  async function fill(entry, input) {
    const got = await ask('get', { entry: entry.id })
    if (got.error || got.state !== 'ready') return say(got.error || 'PassApp ne répond pas.')
    if (role(input) === 'otp') {
      if (!got.code) return say('Pas de code pour ce compte.')
      const boxes = input.maxLength === 1 ? [...scopeOf(input).querySelectorAll('input')].filter((el) => el.maxLength === 1 && visible(el)) : []
      if (boxes.length >= 6) [...got.code.code].forEach((c, i) => boxes[i] && put(boxes[i], c)); else put(input, got.code.code)
      return close()
    }
    const anchor = input.type === 'password' ? input : [...scopeOf(input).querySelectorAll('input[type="password"]')].find(visible)
    const user = input.type === 'password' ? usernameFor(input) : input
    if (user && got.username && (user === input || !user.value)) put(user, got.username)
    if (anchor && got.password) {
      const { current, fresh } = passwords(anchor)
      const targets = current.length ? current : fresh.includes(anchor) && fresh.length > 1 ? fresh : [anchor]
      targets.forEach((el) => put(el, got.password))
    }
    close()
    if (got.code) say('Rempli. Le code à usage unique sera proposé juste après.')
  }
  function create(input) {
    const password = strongPassword(), { fresh } = passwords(input)
    ;(fresh.length ? fresh : [input]).forEach((el) => put(el, password))
    close()
    typed(input) // proposé à l'enregistrement tout de suite, même si la page ne prévient pas de l'envoi
  }

  // ---- Affichage ----
  let host, root, field = null, found = null, turn = 0
  const css = `:host{all:initial}*{box-sizing:border-box;font:15px/1.35 "Segoe UI",system-ui,sans-serif}
    .dot{position:fixed;width:26px;height:26px;padding:0;border:0;border-radius:50%;background:#0d7854;cursor:pointer;display:grid;place-items:center;box-shadow:0 1px 4px #0003}
    .menu,.card{position:fixed;background:#fff;color:#17211d;border-radius:16px;box-shadow:0 10px 36px #0004,0 0 0 1px #0001;overflow:auto;padding:6px;max-height:300px}
    button.row{display:flex;gap:11px;align-items:center;width:100%;min-height:50px;padding:7px 10px;border:0;border-radius:11px;background:none;color:inherit;text-align:left;cursor:pointer}
    button.row:hover,button.row.on{background:#e2f1ea}.row b{display:block;font-weight:600}.row small{display:block;font-size:13px;color:#59655f;overflow-wrap:anywhere}
    .b{flex:none;width:32px;height:32px;border-radius:50%;background:#0d7854;color:#fff;display:grid;place-items:center;font-weight:700}
    p{margin:8px 10px;font-size:14px;color:#45504b}.card{top:16px;right:16px;width:320px;padding:16px}.card b{font-size:16px;font-weight:650}.card p{margin:4px 0 14px;overflow-wrap:anywhere}
    .acts{display:flex;gap:8px}.acts button{flex:1;min-height:42px;border:0;border-radius:21px;cursor:pointer;font-weight:600;background:#e7ece9;color:#17211d}.acts button.go{background:#0d7854;color:#fff}
    .say{position:fixed;bottom:22px;left:50%;transform:translateX(-50%);padding:11px 18px;border-radius:22px;background:#17211d;color:#fff;max-width:90vw}
    button:focus-visible{outline:3px solid #0d785488;outline-offset:1px}
    @media(prefers-color-scheme:dark){.menu,.card{background:#1f2925;color:#eef4f1}button.row:hover,button.row.on{background:#2c3b35}.row small,p,.card p{color:#a9b7b0}.acts button{background:#33413b;color:#eef4f1}}`
  function stage() {
    if (host?.isConnected) return
    host = document.createElement('div'); host.style.cssText = 'all:initial;position:fixed;z-index:2147483647;top:0;left:0;width:0;height:0'
    root = host.attachShadow({ mode: 'closed' })
    root.append(make('style', { textContent: css })); document.documentElement.append(host)
  }
  const make = (tag, props = {}, ...kids) => { const el = Object.assign(document.createElement(tag), props); el.append(...kids); return el }
  const click = (el, run) => { el.addEventListener('mousedown', (e) => e.preventDefault()); el.addEventListener('click', (e) => { if (e.isTrusted) { e.preventDefault(); e.stopPropagation(); run() } }); return el }
  const drop = (name) => root?.querySelector('.' + name)?.remove()
  function close() { drop('menu') }
  function leave() { close(); drop('dot'); field = null }
  function place() {
    if (!field || !root) return
    if (!field.isConnected || !visible(field)) return leave()
    const r = field.getBoundingClientRect(), dot = root.querySelector('.dot'), menu = root.querySelector('.menu')
    if (dot) { dot.style.top = `${r.top + r.height / 2 - 13}px`; dot.style.left = `${r.right - 32}px` }
    if (menu) {
      const width = Math.min(Math.max(r.width, 270), innerWidth - 12), below = innerHeight - r.bottom
      menu.style.width = width + 'px'; menu.style.left = Math.max(6, Math.min(r.left, innerWidth - width - 6)) + 'px'
      if (below < 160 && r.top > below) { menu.style.top = 'auto'; menu.style.bottom = innerHeight - r.top + 5 + 'px' } else { menu.style.bottom = 'auto'; menu.style.top = r.bottom + 5 + 'px' }
    }
  }
  function row(title, detail, letter, run) {
    const text = make('span', {}, make('b', { textContent: title }))
    if (detail) text.append(make('small', { textContent: detail }))
    return click(make('button', { type: 'button', className: 'row' }, make('span', { className: 'b', textContent: letter }), text), run)
  }
  function open(byHand) {
    if (!field || !found) return
    close(); stage()
    const input = field, kind = role(input), menu = make('div', { className: 'menu' })
    const list = (found.entries || []).filter((e) => kind !== 'otp' || e.otp)
    list.forEach((e) => menu.append(row(e.title, e.username, (e.title[0] || '?').toUpperCase(), () => fill(e, input))))
    if (found.state === 'ready' && kind === 'password' && (passwords(input).fresh.length || byHand && !list.length)) menu.append(row('Créer un mot de passe fort', 'Il sera proposé à l\'enregistrement', '+', () => create(input)))
    if (!menu.children.length) {
      if (!byHand) return
      const wake = async (action, wait) => {
        menu.replaceChildren(make('p', { textContent: wait })); ask(action === 'pair' ? 'pair' : 'show')
        for (let i = 0; i < 90 && field === input; i++) {
          await new Promise((r) => setTimeout(r, 1000)); found = await ask('find')
          if (found.state === 'unpaired' && action !== 'pair') { action = 'pair'; ask('pair') }
          if (found.state === 'ready') return open(true)
        }
        close()
      }
      const say = { locked: ['Déverrouiller PassApp', 'Le coffre est fermé'], closed: ['Ouvrir PassApp', "L'application n'est pas lancée"], unpaired: ['Relier ce navigateur', 'Une confirmation dans PassApp'], missing: null }[found.state]
      if (say) menu.append(row(say[0], say[1], '→', () => wake(found.state === 'unpaired' ? 'pair' : 'show', 'Regarde la fenêtre PassApp…')))
      else menu.append(make('p', { textContent: found.state === 'ready' ? (kind === 'otp' ? 'Aucun code pour ce site.' : 'Aucun compte pour ce site.') : "Installe l'application PassApp sur cet ordinateur." }))
    }
    root.append(menu); place()
  }
  async function enter(input) {
    if (field === input) return
    leave(); field = input
    const mine = ++turn, answer = await ask('find')
    if (mine !== turn || field !== input || answer.state === 'gone') return
    found = answer; stage()
    const dot = make('button', { type: 'button', className: 'dot', title: 'PassApp', tabIndex: -1, innerHTML: '<svg viewBox="0 0 24 24" width="16" height="16"><path d="M8 11V8.500a4 4 0 0 1 8 0V11" fill="none" stroke="#fff" stroke-width="2.200" stroke-linecap="round"/><rect x="5.500" y="10.500" width="13" height="9.500" rx="2.500" fill="#fff"/></svg>' })
    root.append(click(dot, () => root.querySelector('.menu') ? close() : open(true)))
    place()
    if (!input.value) open(false)
  }
  function say(text) {
    stage(); drop('say'); const el = make('div', { className: 'say', textContent: text }); el.setAttribute('role', 'status'); root.append(el); setTimeout(() => el.remove(), 3500)
  }

  // ---- Enregistrer un nouveau compte ----
  function offer({ status, username, host: site }) {
    if (!['new', 'changed'].includes(status) || window !== top) return
    stage(); drop('card')
    const card = make('div', { className: 'card' }), end = (action) => { card.remove(); return ask(action) }
    card.setAttribute('role', 'dialog'); card.setAttribute('aria-label', 'PassApp')
    card.append(make('b', { textContent: status === 'new' ? 'Garder ce compte dans PassApp ?' : 'Mettre à jour le mot de passe ?' }), make('p', { textContent: [username, site || location.hostname].filter(Boolean).join(' · ') }),
      make('div', { className: 'acts' }, click(make('button', { type: 'button', textContent: 'Non' }), () => end('dismiss')),
        click(make('button', { type: 'button', className: 'go', textContent: status === 'new' ? 'Garder' : 'Mettre à jour' }), async () => { const r = await end('save'); say(r.error || (r.state === 'ready' ? 'Enregistré dans PassApp.' : 'PassApp est fermé, rien n\'a été enregistré.')) })))
    root.append(card)
  }
  let lastTyped = ''
  async function typed(from) {
    const password = from?.type === 'password' ? from : [...(from ? scopeOf(from) : document).querySelectorAll('input[type="password"]')].find((el) => visible(el) && el.value)
    if (!password) { const user = from && isUser(from) ? from : [...scopeOf(from || document.body).querySelectorAll('input')].find((el) => visible(el) && el.value && isUser(el)); if (user) ask('username', { username: user.value }); return }
    const { fresh } = passwords(password), value = (fresh.find((el) => el.value) || password).value, username = usernameFor(password)?.value || ''
    if (!value || lastTyped === username + '\n' + value) return
    lastTyped = username + '\n' + value
    const answer = await ask('typed', { username, password: value })
    setTimeout(() => offer(answer), 1200) // la page est restée : on demande ici ; sinon la suivante s'en charge
  }

  // ---- Écoute ----
  document.addEventListener('focusin', (e) => { const el = e.composedPath()[0]; if (el !== host && role(el)) enter(el); else if (el !== host) leave() }, true)
  document.addEventListener('focusout', () => setTimeout(() => { if (field && document.activeElement !== field && !field.getRootNode().activeElement) leave() }, 200), true)
  document.addEventListener('input', (e) => { if (e.isTrusted && e.target === field && field.value) close() }, true)
  document.addEventListener('submit', (e) => { const el = [...e.target.querySelectorAll('input')].find((x) => x.type === 'password' && x.value) || [...e.target.querySelectorAll('input')].find((x) => x.value && role(x)); if (el) typed(el) }, true)
  document.addEventListener('click', (e) => { const b = e.target.closest?.('button, input[type="submit"], [role="button"]'); if (e.isTrusted && b && b !== host) { const el = [...scopeOf(b).querySelectorAll('input')].find((x) => x.type === 'password' ? x.value && visible(x) : false); if (el || field?.value) typed(el || field) } }, true)
  document.addEventListener('keydown', (e) => {
    if (!e.isTrusted) return
    const menu = root?.querySelector('.menu'), rows = menu ? [...menu.querySelectorAll('.row')] : []
    if (rows.length && e.target === field && ['ArrowDown', 'ArrowUp', 'Escape', 'Enter'].includes(e.key)) {
      let at = rows.findIndex((r) => r.classList.contains('on'))
      if (e.key === 'Escape') { close(); return e.stopPropagation() }
      if (e.key === 'Enter') { if (at < 0) return typed(field); e.preventDefault(); e.stopPropagation(); const list = (found.entries || []).filter((x) => role(field) !== 'otp' || x.otp); return list[at] ? fill(list[at], field) : create(field) }
      e.preventDefault(); rows[at]?.classList.remove('on'); at = (at + (e.key === 'ArrowDown' ? 1 : -1) + rows.length) % rows.length; rows[at].classList.add('on'); rows[at].scrollIntoView({ block: 'nearest' })
    } else if (e.key === 'Enter' && role(e.target)) typed(e.target)
  }, true)
  for (const name of ['scroll', 'resize']) addEventListener(name, place, { capture: true, passive: true })
  new ResizeObserver(place).observe(document.documentElement)
  chrome.runtime.onMessage.addListener(async (m) => {
    if (m.action !== 'fill' && m.action !== 'fill-entry') return
    const input = role(document.activeElement) ? document.activeElement : [...document.querySelectorAll('input')].find((el) => role(el) === 'password') || [...document.querySelectorAll('input')].find(role)
    if (!input) return
    if (m.action === 'fill-entry') return fill({ id: m.entry }, input)
    input.focus(); await enter(input); const answer = found?.state === 'ready' ? (found.entries || []) : null
    if (answer?.length === 1) fill(answer[0], input); else open(true)
  })
  if (window === top) ask('pending').then(offer)
  if (role(document.activeElement)) enter(document.activeElement)
})()
