/**
 * PassApp - Content Script (Remplissage automatique & Détection de formulaires)
 */

;(function () {
  let activeMenu = null

  // Fonction pour injecter la valeur avec déclenchement des événements réactifs (React, Vue, Angular)
  function setNativeValue(element, value) {
    const valueSetter = Object.getOwnPropertyDescriptor(element, 'value')?.set
    const prototype = Object.getPrototypeOf(element)
    const prototypeValueSetter = Object.getOwnPropertyDescriptor(prototype, 'value')?.set

    if (prototypeValueSetter && valueSetter !== prototypeValueSetter) {
      prototypeValueSetter.call(element, value)
    } else if (valueSetter) {
      valueSetter.call(element, value)
    } else {
      element.value = value
    }

    element.dispatchEvent(new Event('input', { bubbles: true }))
    element.dispatchEvent(new Event('change', { bubbles: true }))
    element.dispatchEvent(new Event('blur', { bubbles: true }))
  }

  const visible = (el) => !el.disabled && !el.readOnly && el.getClientRects().length > 0
  const scopeOf = (input) => input.form || input.closest('[role="form"], section, main') || document
  const words = (el) => [el.name, el.id, el.autocomplete, el.placeholder, el.getAttribute('aria-label'), el.labels?.[0]?.textContent].join(' ').toLowerCase()

  // Les mots de passe du formulaire, triés par rôle : actuel, nouveau, confirmation
  function passwordFields(input) {
    const fields = [...scopeOf(input).querySelectorAll('input[type="password"]')].filter(visible)
    if (!fields.includes(input)) fields.push(input)
    const isCurrent = (el) => el.autocomplete === 'current-password' || /current|actuel|ancien|old/.test(words(el))
    const isNew = (el) => el.autocomplete === 'new-password' || /confirm|repeat|retype|again|nouveau|new|r[ée]p[ée]t|v[ée]rif/.test(words(el))
    const current = fields.filter((el) => isCurrent(el) && el.autocomplete !== 'new-password')
    let fresh = fields.filter((el) => isNew(el) && !current.includes(el))
    // Deux champs sans indication : c'est un mot de passe et sa confirmation
    if (fields.length > 1) fresh = fields.filter((el) => !current.includes(el))
    if (fields.length === 3 && !current.length) { current.push(fresh.shift()) }
    const scope = scopeOf(input)
    const text = `${scope.action || ''} ${scope.id || ''} ${[...scope.querySelectorAll('button, input[type="submit"]')].map((el) => el.textContent || el.value).join(' ')}`
    if (fields.length === 1 && !fresh.length && !current.length && /sign.?up|register|inscri|cr[ée]er (un|mon|votre) compte|create (an |your )?account/i.test(text)) fresh = [...fields]
    return { current, fresh, signUp: fresh.length > 0 }
  }

  // L'identifiant : jamais un champ mot de passe, même si on a cliqué sur « Confirmer »
  function findUsernameInput(passwordInput) {
    const inputs = [...scopeOf(passwordInput).querySelectorAll('input')].filter(
      (el) => ['text', 'email', 'tel', ''].includes(el.getAttribute('type')?.toLowerCase() ?? '') && visible(el),
    )
    const first = [...scopeOf(passwordInput).querySelectorAll('input[type="password"]')].find(visible) || passwordInput
    const before = inputs.filter((el) => el.compareDocumentPosition(first) & Node.DOCUMENT_POSITION_FOLLOWING)
    return (
      inputs.find((el) => ['username', 'email'].includes(el.autocomplete)) ||
      inputs.find((el) => el.type === 'email' || /user|login|e-?mail|identifiant/.test(words(el))) ||
      before.at(-1) || null
    )
  }

  // Remplissage : le champ cliqué d'abord, puis ceux qui attendent la même valeur
  function autofillCredentials(entry, passwordInput) {
    const { current, fresh } = passwordFields(passwordInput)
    const targets = current.includes(passwordInput) || (!fresh.includes(passwordInput) && !current.length) ? [passwordInput] : fresh.includes(passwordInput) ? fresh : current
    if (entry.password) targets.forEach((field) => setNativeValue(field, entry.password))
    const usernameInput = findUsernameInput(passwordInput)
    if (usernameInput && entry.username && !usernameInput.value) setNativeValue(usernameInput, entry.username)
    showToast(`Rempli avec ${entry.title || entry.username}`)
    closeMenu()
  }

  function strongPassword(length = 20) {
    const groups = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '!@#$%&*-_=+?']
    const pick = (max) => {
      const limit = Math.floor(2 ** 32 / max) * max, box = new Uint32Array(1)
      do crypto.getRandomValues(box); while (box[0] >= limit)
      return box[0] % max
    }
    const letters = groups.map((group) => group[pick(group.length)])
    while (letters.length < length) { const all = groups.join(''); letters.push(all[pick(all.length)]) }
    for (let i = letters.length - 1; i > 0; i--) { const j = pick(i + 1); [letters[i], letters[j]] = [letters[j], letters[i]] }
    return letters.join('')
  }

  // Nouveau compte : le même mot de passe dans les deux champs, gardé dans PassApp
  function useStrongPassword(passwordInput) {
    const password = strongPassword()
    passwordFields(passwordInput).fresh.forEach((field) => setNativeValue(field, password))
    closeMenu()
    chrome.runtime.sendMessage(
      { action: 'save_generated', url: location.href, username: findUsernameInput(passwordInput)?.value || '', password },
      (response) => showToast(response?.ok ? 'Mot de passe fort créé et gardé dans PassApp' : "Mot de passe rempli, mais pas enregistré. Copie-le avant d'envoyer."),
    )
  }

  // Affichage d'un toast discret dans la page
  function showToast(message) {
    const existing = document.getElementById('passapp-inline-toast')
    if (existing) existing.remove()

    const toast = document.createElement('div')
    toast.id = 'passapp-inline-toast'
    toast.setAttribute('role', 'status')
    toast.textContent = message
    document.body.appendChild(toast)

    setTimeout(() => {
      toast.style.opacity = '0'
      toast.style.transform = 'translateY(10px)'
      setTimeout(() => toast.remove(), 300)
    }, 2500)
  }

  function closeMenu() {
    if (activeMenu) {
      activeMenu.remove()
      activeMenu = null
    }
  }

  // Affichage du menu déroulant PassApp
  function openDropdownMenu(badge, passwordInput, matches) {
    closeMenu()

    const rect = passwordInput.getBoundingClientRect()
    const menu = document.createElement('div')
    menu.className = 'passapp-floating-menu'
    menu.style.top = `${window.scrollY + rect.bottom + 6}px`
    menu.style.left = `${window.scrollX + rect.left}px`
    menu.style.minWidth = `${Math.max(rect.width, 240)}px`

    const header = document.createElement('div')
    header.className = 'passapp-menu-header'
    header.textContent = 'PassApp'
    menu.appendChild(header)

    const list = document.createElement('div')
    list.className = 'passapp-menu-list'

    if (passwordFields(passwordInput).signUp) {
      const create = document.createElement('button')
      create.type = 'button'
      create.className = 'passapp-menu-item passapp-create'
      create.textContent = 'Créer un mot de passe fort'
      create.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); useStrongPassword(passwordInput) })
      list.appendChild(create)
    }

    matches.forEach((entry) => {
      const item = document.createElement('button')
      item.type = 'button'
      item.className = 'passapp-menu-item'
      // textContent : un nom de compte ne doit jamais devenir du code dans la page
      const info = document.createElement('div'), name = document.createElement('strong'), user = document.createElement('small')
      info.className = 'passapp-item-info'
      name.textContent = entry.title || 'Identifiant'
      user.textContent = entry.username || "Sans nom d'utilisateur"
      info.append(name, user)
      item.append(info)
      item.addEventListener('click', (e) => {
        e.preventDefault()
        e.stopPropagation()
        autofillCredentials(entry, passwordInput)
      })
      list.appendChild(item)
    })

    menu.appendChild(list)
    document.body.appendChild(menu)
    activeMenu = menu

    // Fermeture si clic à l'extérieur
    const handleOutsideClick = (e) => {
      if (!menu.contains(e.target) && e.target !== badge) {
        closeMenu()
        document.removeEventListener('click', handleOutsideClick)
      }
    }
    setTimeout(() => document.addEventListener('click', handleOutsideClick), 10)
  }

  // Attachement du badge PassApp à un champ mot de passe
  function attachBadgeToInput(input) {
    if (input.dataset.passappAttached) return
    input.dataset.passappAttached = 'true'

    // Création du bouton flottant
    const badge = document.createElement('button')
    badge.type = 'button'
    badge.className = 'passapp-field-badge'
    badge.title = 'Remplir avec PassApp (Ctrl+Shift+L)'
    badge.setAttribute('aria-label', 'Remplir avec PassApp')
    badge.innerHTML = '<svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true"><circle cx="12" cy="12" r="12" fill="#0d7854"/><path d="M8 11V9a4 4 0 0 1 8 0v2m-9 0h10v7H7z" fill="#fff" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/><path d="M9.6 10.6V9a2.4 2.4 0 0 1 4.8 0v1.6z" fill="#0d7854"/></svg>'

    badge.addEventListener('click', (e) => {
      e.preventDefault()
      e.stopPropagation()

      chrome.runtime.sendMessage(
        { action: 'get_matching_entries', url: window.location.href },
        (response) => {
          const matches = response?.matches || []
          if (matches.length > 0 || passwordFields(input).signUp) {
            openDropdownMenu(badge, input, matches)
          } else {
            showToast('Aucun identifiant enregistré pour ce site dans PassApp')
          }
        },
      )
    })

    // Insère le badge dans un conteneur relatif ou à côté du champ
    const parent = input.parentElement
    if (parent && getComputedStyle(parent).position === 'static') {
      parent.style.position = 'relative'
    }
    input.insertAdjacentElement('afterend', badge)

    // Positionnement dynamique
    function updatePosition() {
      const rect = input.getBoundingClientRect()
      badge.style.top = `${rect.top + window.scrollY + (rect.height - 24) / 2}px`
      badge.style.left = `${rect.right + window.scrollX - 30}px`
    }
    updatePosition()
    window.addEventListener('resize', updatePosition)
    window.addEventListener('scroll', updatePosition)
  }

  // Scan initial et observation des mutations (SPAs)
  function scanInputs() {
    const passwordInputs = document.querySelectorAll('input[type="password"]')
    passwordInputs.forEach(attachBadgeToInput)
  }

  scanInputs()
  const observer = new MutationObserver(() => scanInputs())
  observer.observe(document.body, { childList: true, subtree: true })

  // Écouteur pour le raccourci global (Ctrl+Shift+L)
  chrome.runtime.onMessage.addListener((request) => {
    if (request.action === 'passapp_fill_entry') {
      const active = document.activeElement
      const field = active?.type === 'password' ? active : [...document.querySelectorAll('input[type="password"]')].find(visible)
      if (field) autofillCredentials(request.entry, field)
      else showToast('Aucun champ mot de passe sur cette page')
      return
    }
    if (request.action === 'passapp_autofill') {
      const active = document.activeElement
      const passwordInput = active?.type === 'password' ? active : [...document.querySelectorAll('input[type="password"]')].find(visible)
      if (!passwordInput) return

      chrome.runtime.sendMessage(
        { action: 'get_matching_entries', url: window.location.href },
        (response) => {
          const matches = response?.matches || []
          if (matches.length > 0) {
            autofillCredentials(matches[0], passwordInput)
          } else {
            showToast('Aucun identifiant trouvé pour ce site')
          }
        },
      )
    }
  })
})()
