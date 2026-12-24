import { useEffect, useMemo, useRef, useState } from 'react'
import { listen } from '@tauri-apps/api/event'
import { Badge, call, copyText } from './ui'
import { find, useVault } from './useVault'
import { Unlock } from './Gate'

/** La petite fenêtre qui s'ouvre partout : choisir un compte, il est tapé dans l'application d'où l'on vient */
export default function Quick() {
  const { status, entries } = useVault()
  const [q, setQ] = useState(''), [at, setAt] = useState(0), [target, setTarget] = useState(''), [error, setError] = useState('')
  const input = useRef<HTMLInputElement>(null), list = useRef<HTMLUListElement>(null)
  useEffect(() => {
    const off = listen('quick', async () => { setQ(''); setAt(0); setError(''); setTarget((await call<{ title: string }>('quick_target')).title); input.current?.focus() })
    return () => { off.then((f) => f()) }
  }, [])
  const shown = useMemo(() => {
    const usable = entries.filter((e) => e.password || e.totp_secret || e.username)
    if (q) return find(usable, q)
    // Sans recherche, les comptes dont le nom apparaît dans le titre de la fenêtre passent devant
    const title = target.toLowerCase(), score = (e: typeof usable[0]) => (title.includes(e.title.toLowerCase()) ? 2 : 0) + (e.favorite ? 1 : 0)
    return [...usable].sort((a, b) => score(b) - score(a))
  }, [entries, q, target])
  useEffect(() => { list.current?.children[at]?.scrollIntoView({ block: 'nearest' }) }, [at])
  const type = (what: string, i = at) => { const e = shown[i]; if (e) call('quick_type', { id: e.id, what }).catch((x) => { setError(String(x)); copyText(e.password || '') }) }
  if (!status) return null
  return <div className="fast" onKeyDown={(e) => {
    if (e.key === 'Escape') call('quick_hide')
    if (status.locked) return
    if (e.key === 'ArrowDown') { e.preventDefault(); setAt(Math.min(at + 1, shown.length - 1)) }
    if (e.key === 'ArrowUp') { e.preventDefault(); setAt(Math.max(at - 1, 0)) }
    if (e.key === 'Enter') { e.preventDefault(); type(e.ctrlKey ? 'password' : e.shiftKey ? 'code' : 'all') }
  }}>
    {status.locked ? status.exists ? <Unlock status={status} small /> : <p className="empty">Crée d'abord ton coffre dans PassApp.</p> : <>
      <input ref={input} autoFocus type="search" className="search" placeholder={target ? `Remplir dans ${target.slice(0, 50)}` : 'Chercher un compte'} aria-label="Chercher un compte" value={q} onChange={(e) => { setQ(e.target.value); setAt(0) }} />
      <ul ref={list} className="rows">{shown.slice(0, 60).map((e, i) => <li key={e.id}><button className={i === at ? 'row on' : 'row'} onMouseMove={() => i !== at && setAt(i)} onClick={(x) => type(x.ctrlKey ? 'password' : 'all', i)}>
        <Badge title={e.title} type={e.item_type} size={36} /><span><b>{e.title}</b><small>{e.username}</small></span></button></li>)}
        {!shown.length && <li className="empty">Aucun compte trouvé.</li>}</ul>
      <p className="keys">{error || <><span><kbd>Entrée</kbd> tout taper</span><span><kbd>Ctrl Entrée</kbd> mot de passe</span><span><kbd>Maj Entrée</kbd> code</span></>}</p></>}
  </div>
}
