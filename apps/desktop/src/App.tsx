import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { listen } from '@tauri-apps/api/event'
import type { Code, Entry } from './contracts'
import { basics, blank, partsOf, services, type Template } from './templates'
import { strength } from './passwords'
import { Badge, Icon, Keys, Modal, Secret, call, copyText, size } from './ui'
import { find, useVault } from './useVault'
import { Create, Unlock } from './Gate'
import Editor from './Editor'
import Settings from './Settings'

type View = { id: string; name: string; icon: string; test: (e: Entry) => boolean }
const typeOf = (e: Entry) => e.item_type || 'login'
const PLURAL: Record<string, string> = { login: 'Comptes', note: 'Notes', file: 'Fichiers', card: 'Cartes', wifi: 'Wi-Fi', identity: 'Identités', wallet: 'Crypto', server: 'Serveurs' }

export default function App() {
  const { status, entries } = useVault()
  const [view, setView] = useState('all'), [q, setQ] = useState(''), [picked, setPicked] = useState<string | null>(null)
  const [draft, setDraft] = useState<Entry | null>(null), [choosing, setChoosing] = useState(false), [settings, setSettings] = useState(false)
  const [note, setNote] = useState(''), [asker, setAsker] = useState<string | null>(null)
  const search = useRef<HTMLInputElement>(null), timer = useRef(0)

  const say = useCallback((text: string) => { setNote(text); clearTimeout(timer.current); timer.current = window.setTimeout(() => setNote(''), 2600) }, [])
  const copy = useCallback((text: string, label: string) => { copyText(text).then(() => say(`${label} copié, effacé dans 30 secondes`), () => say('Copie impossible')) }, [say])
  useEffect(() => {
    call<string | null>('pairing').then(setAsker)
    const offs = [listen<string | null>('pairing', (e) => setAsker(e.payload)), listen<string>('trouble', (e) => say(e.payload))]
    return () => offs.forEach((o) => o.then((f) => f()))
  }, [say])
  const locked = status?.locked ?? true
  useEffect(() => { if (locked) { setDraft(null); setPicked(null); setSettings(false); setChoosing(false); setQ('') } }, [locked])

  const risky = useMemo(() => {
    const seen = new Map<string, number>()
    for (const e of entries) if (e.password) seen.set(e.password, (seen.get(e.password) || 0) + 1)
    return new Map(entries.filter((e) => e.password && typeOf(e) !== 'wifi').flatMap((e) => {
      const why = seen.get(e.password!)! > 1 ? `Même mot de passe sur ${seen.get(e.password!)} fiches` : strength(e.password!) === 0 ? 'Mot de passe facile à deviner' : ''
      return why ? [[e.id, why] as const] : []
    }))
  }, [entries])
  const views = useMemo<View[]>(() => [
    { id: 'all', name: 'Tout', icon: 'all', test: () => true }, { id: 'fav', name: 'Favoris', icon: 'star', test: (e) => e.favorite }, { id: 'otp', name: 'Codes', icon: 'timer', test: (e) => !!e.totp_secret },
    ...basics.map((b) => ({ id: b.type, name: PLURAL[b.type], icon: b.icon, test: (e: Entry) => typeOf(e) === b.type })),
    { id: 'risk', name: 'À revoir', icon: 'alert', test: (e) => risky.has(e.id) },
    ...[...new Set(entries.map((e) => e.folder).filter(Boolean) as string[])].sort((a, b) => a.localeCompare(b, 'fr')).map((f) => ({ id: 'd:' + f, name: f, icon: 'folder', test: (e: Entry) => e.folder === f || !!e.folder?.startsWith(f + '/') })),
  ], [entries, risky])
  const current = views.find((v) => v.id === view) ?? views[0]
  const shown = useMemo(() => find(entries.filter(q ? () => true : current.test), q), [entries, current, q])
  const entry = entries.find((e) => e.id === picked) ?? null

  useEffect(() => {
    if (locked) return
    const down = (e: KeyboardEvent) => {
      if (!e.ctrlKey && !e.metaKey || document.querySelector('dialog[open]')) return
      const act = ({ f: () => search.current?.select(), n: () => setChoosing(true), l: () => call('lock') } as Record<string, () => void>)[e.key.toLowerCase()]
      if (act) { e.preventDefault(); act() }
    }
    const alive = () => call('alive')
    addEventListener('keydown', down); addEventListener('pointerdown', alive); addEventListener('keyup', alive)
    return () => { removeEventListener('keydown', down); removeEventListener('pointerdown', alive); removeEventListener('keyup', alive) }
  }, [locked])

  if (!status) return null
  const pairing = asker && !locked && <Modal title={`Relier ${asker} ?`} footer={<><button className="pill soft" onClick={() => { call('pair', { accept: false }); setAsker(null) }}>Refuser</button><button className="pill" onClick={() => { call('pair', { accept: true }); setAsker(null); say(`${asker} est relié`) }}>Relier</button></>}>
    <p>{asker} pourra demander tes identifiants quand PassApp est déverrouillé, et seulement pour le site ouvert. Accepte uniquement si tu viens de cliquer sur « Relier » dans ce navigateur.</p></Modal>
  if (locked) return <main className="door"><div className="hill" />{status.exists ? <Unlock status={status} /> : <Create />}</main>

  const step = (by: number) => { const i = shown.findIndex((e) => e.id === picked), next = shown[Math.max(0, Math.min(shown.length - 1, i + by))]; if (next) { setPicked(next.id); document.getElementById('e-' + next.id)?.scrollIntoView({ block: 'nearest' }) } }
  const visible = views.filter((v) => ['all', 'fav', 'login'].includes(v.id) || entries.some(v.test))
  return <div className="app">
    <div className="hill" />
    <nav aria-label="Catégories">
      <div className="kinds">{visible.map((v) => <button key={v.id} aria-current={!q && v.id === current.id} onClick={() => { setView(v.id); setQ('') }}><Icon name={v.icon} /><span>{v.name}</span><em>{entries.filter(v.test).length}</em></button>)}</div>
      <button onClick={() => setSettings(true)}><Icon name="gear" /><span>Réglages</span></button>
      <button onClick={() => call('lock')} title="Ctrl L"><Icon name="lock" /><span>Verrouiller</span></button>
    </nav>
    <section className="list" aria-label={current.name}>
      <div className="bar">
        <input ref={search} type="search" className="search" placeholder="Chercher" aria-label="Chercher" value={q} onChange={(e) => setQ(e.target.value)} onKeyDown={(e) => { if (e.key === 'ArrowDown') { e.preventDefault(); step(1) } if (e.key === 'ArrowUp') { e.preventDefault(); step(-1) } if (e.key === 'Escape') setQ('') }} />
        <button className="round full" onClick={() => setChoosing(true)} aria-label="Nouvelle fiche" title="Nouvelle fiche (Ctrl N)"><Icon name="plus" /></button>
      </div>
      {shown.length ? <ul className="rows" onKeyDown={(e) => { if (e.key === 'ArrowDown') { e.preventDefault(); step(1) } if (e.key === 'ArrowUp') { e.preventDefault(); step(-1) } }}>
        {shown.map((e) => <li key={e.id}><button id={'e-' + e.id} className={e.id === picked ? 'row on' : 'row'} aria-current={e.id === picked} onClick={() => setPicked(e.id)} onDoubleClick={() => setDraft(e)}>
          <Badge title={e.title} type={typeOf(e)} /><span><b>{e.title}</b><small>{(current.id === 'risk' && risky.get(e.id)) || e.username || (typeOf(e) === 'login' ? e.url?.replace(/^https?:\/\/(www\.)?/, '') : basics.find((b) => b.type === typeOf(e))?.name)}</small></span>{e.favorite && <Icon name="star" size={15} fill />}</button></li>)}</ul>
        : <div className="empty">{q ? 'Rien trouvé.' : entries.length ? 'Rien ici pour le moment.' : <><p>Ton coffre est vide.</p><button className="pill" onClick={() => setChoosing(true)}>Ajouter une fiche</button><button className="pill soft" onClick={() => setSettings(true)}>Importer mes mots de passe</button></>}</div>}
    </section>
    <section className="sheet">{entry ? <Card key={entry.id} entry={entry} risk={risky.get(entry.id)} copy={copy} say={say} edit={() => setDraft(entry)} />
      : <div className="empty idle"><Icon name="lock" size={44} /><p>{status.shortcut ? <>Dans n'importe quel logiciel, <Keys of={status.shortcut} /> tape ton mot de passe.</> : 'Choisis une fiche.'}</p></div>}</section>

    {choosing && <Chooser close={() => setChoosing(false)} pick={(t) => { setChoosing(false); setDraft(blank(t)) }} />}
    {draft && <Editor start={draft} folders={views.filter((v) => v.id.startsWith('d:')).map((v) => v.name)} close={() => setDraft(null)} done={(e) => { setDraft(null); setPicked(e.id); setQ('') }} say={say} />}
    {settings && <Settings status={status} close={() => setSettings(false)} say={say} />}
    {pairing}
    <div className={note ? 'toast show' : 'toast'} role="status">{note}</div>
  </div>
}

function Chooser({ close, pick }: { close: () => void; pick: (t: Template) => void }) {
  return <Modal title="Nouvelle fiche" close={close} wide>
    <div className="tiles">{basics.map((t) => <button key={t.name} onClick={() => pick(t)}><span className="tile"><Icon name={t.icon} size={26} /></span>{t.name}</button>)}</div>
    <h3>Services connus</h3>
    <div className="tiles">{services.map((t) => <button key={t.name} onClick={() => pick(t)}><Badge title={t.name} size={54} />{t.name}</button>)}</div>
  </Modal>
}

export function Otp({ secret, copy }: { secret: string; copy: (code: string) => void }) {
  const [code, setCode] = useState<Code | null>(null), [bad, setBad] = useState(false)
  useEffect(() => {
    let on = true
    const read = () => call<Code | null>('code', { secret }).then((c) => { if (on) { setCode(c); setBad(!c) } })
    read(); const id = setInterval(read, 1000); return () => { on = false; clearInterval(id) }
  }, [secret])
  if (bad) return <p className="error">Cette clé n'est pas valable.</p>
  if (!code) return null
  const half = Math.ceil(code.code.length / 2)
  return <button className={code.left < 6 ? 'otp soon' : 'otp'} onClick={() => copy(code.code)} aria-label={`Code ${code.code}, copier`}><strong>{code.code.slice(0, half)} {code.code.slice(half)}</strong>
    <svg viewBox="0 0 40 40" width="40" height="40"><circle cx="20" cy="20" r="17" /><circle cx="20" cy="20" r="17" pathLength={code.period} strokeDasharray={`${code.left} ${code.period}`} /><text x="20" y="25">{code.left}</text></svg></button>
}

function Card({ entry: e, risk, copy, say, edit }: { entry: Entry; risk?: string; copy: (t: string, l: string) => void; say: (t: string) => void; edit: () => void }) {
  const [seen, setSeen] = useState<string[]>([]), [erase, setErase] = useState(false), [file, setFile] = useState<{ name: string; url: string; mime: string; text?: string } | null>(null)
  const line = (key: string, label: string, value: string, hide = false, more?: React.ReactNode) => <div className="line" key={key}>
    <button className="value" onClick={() => copy(value, label)} title="Copier"><small>{label}</small><span className={hide ? 'mono' : ''}>{hide && !seen.includes(key) ? '•'.repeat(12) : hide ? <Secret text={value} /> : value}</span></button>
    {hide && <button className="round" onClick={() => setSeen(seen.includes(key) ? seen.filter((k) => k !== key) : [...seen, key])} aria-label={seen.includes(key) ? 'Masquer' : 'Afficher'} aria-pressed={seen.includes(key)}><Icon name="eye" /></button>}
    {more}<button className="round" onClick={() => copy(value, label)} aria-label={`Copier : ${label}`}><Icon name="copy" /></button></div>
  const show = async (id: string, name: string, mime: string) => {
    try {
      const bytes = Uint8Array.from(atob(await call<string>('read_file', { id })), (c) => c.charCodeAt(0)), kind = /^(image|application\/pdf|text)/.test(mime) ? mime : ''
      if (!kind) return void (await call<boolean>('export_file', { id }) && say('Fichier enregistré, en clair'))
      setFile({ name, mime: kind, url: URL.createObjectURL(new Blob([bytes], { type: kind })), text: kind.startsWith('text') ? new TextDecoder().decode(bytes) : undefined })
    } catch (x) { say(String(x)) }
  }
  const parts = partsOf(e)
  return <article>
    <header><Badge title={e.title} type={typeOf(e)} size={68} /><div><h1>{e.title}</h1><p>{e.folder || PLURAL[typeOf(e)]?.replace(/s$/, '')}</p></div>
      <button className="round" aria-pressed={e.favorite} aria-label="Favori" onClick={() => call('save', { entry: { ...e, favorite: !e.favorite } }).catch((x) => say(String(x)))}><Icon name="star" fill={e.favorite} /></button>
      <button className="pill" onClick={edit}>Modifier</button></header>
    {risk && <p className="warn"><Icon name="alert" />{risk}</p>}
    {e.totp_secret && <div className="block"><Otp secret={e.totp_secret} copy={(c) => copy(c, 'Code')} /></div>}
    <div className="block">
      {e.username && line('u', 'Identifiant', e.username)}
      {e.password && line('p', 'Mot de passe', e.password, true)}
      {e.url && line('w', 'Site web', e.url, false, <button className="round" onClick={() => call('visit', { url: e.url }).catch((x) => say(String(x)))} aria-label="Ouvrir le site"><Icon name="open" /></button>)}
      {e.fields.filter((f) => f.value).map((f) => line(f.id || f.label, f.label, f.value, ['secret', 'pin', 'multiline'].includes(f.kind)))}
    </div>
    {parts.includes('files') && e.attachments.length > 0 && <div className="block">{e.attachments.map((f) => <div className="line" key={f.id}><button className="value" onClick={() => show(f.id, f.name, f.mime_type)}><small>{size(f.size)}</small><span>{f.name}</span></button>
      <button className="round" aria-label={`Enregistrer ${f.name} ailleurs`} title="Enregistrer ailleurs" onClick={() => call<boolean>('export_file', { id: f.id }).then((ok) => ok && say('Fichier enregistré, en clair'), (x) => say(String(x)))}><Icon name="open" /></button></div>)}</div>}
    {e.notes && <div className="block text"><button className="round" onClick={() => copy(e.notes!, 'Note')} aria-label="Copier la note"><Icon name="copy" /></button><p>{e.notes}</p></div>}
    <footer><span>Modifiée le {new Date(e.updated_at * 1000).toLocaleDateString('fr-FR', { day: 'numeric', month: 'long', year: 'numeric' })}</span><button className="link" onClick={() => setErase(true)}>Supprimer</button></footer>
    {erase && <Modal title={`Supprimer ${e.title} ?`} close={() => setErase(false)} footer={<><button className="pill soft" onClick={() => setErase(false)}>Garder</button><button className="pill red" onClick={() => call('delete', { id: e.id }).then(() => say('Fiche supprimée'), (x) => say(String(x)))}>Supprimer</button></>}><p>La fiche et ses fichiers disparaissent de tous tes ordinateurs synchronisés.</p></Modal>}
    {file && <Modal wide title={file.name} close={() => { URL.revokeObjectURL(file.url); setFile(null) }}>{file.text !== undefined ? <pre>{file.text}</pre> : file.mime.startsWith('image') ? <img className="look" src={file.url} alt={file.name} /> : <iframe className="look" src={file.url} title={file.name} />}</Modal>}
  </article>
}
