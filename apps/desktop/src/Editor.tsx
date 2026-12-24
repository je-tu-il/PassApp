import { useEffect, useState } from 'react'
import { getCurrentWebview } from '@tauri-apps/api/webview'
import type { Attachment, Entry } from './contracts'
import { extras, field, partsOf, type Part } from './templates'
import { easy, strong } from './passwords'
import { Icon, Modal, call, size } from './ui'
import { Meter } from './Gate'
import { Otp } from './App'

const NAMES: Record<Part, string> = { username: 'Identifiant', password: 'Mot de passe', otp: 'Code à usage unique', url: 'Site web', files: 'Fichiers', notes: 'Note' }

export default function Editor({ start, folders, close, done, say }: { start: Entry; folders: string[]; close: () => void; done: (e: Entry) => void; say: (t: string) => void }) {
  const [e, setE] = useState<Entry>(start), [parts, setParts] = useState<Part[]>(() => partsOf(start)), [error, setError] = useState(''), [busy, setBusy] = useState(false), [quit, setQuit] = useState(false), [adding, setAdding] = useState(false)
  const set = (change: Partial<Entry>) => setE((old) => ({ ...old, ...change }))
  const addFiles = (files: Attachment[]) => { setParts((p) => p.includes('files') ? p : [...p, 'files']); setE((old) => ({ ...old, title: old.title || files[0]?.name.replace(/\.\w+$/, '') || '', attachments: [...old.attachments, ...files] })) }
  useEffect(() => {
    const off = getCurrentWebview().onDragDropEvent((x) => { if (x.payload.type === 'drop') call<Attachment[]>('drop_files', { paths: x.payload.paths }).then(addFiles, (m) => setError(String(m))) })
    return () => { off.then((f) => f()) }
  }, [])
  const changed = JSON.stringify(e) !== JSON.stringify(start)
  const save = async () => {
    setBusy(true); setError('')
    const trim = (s?: string | null) => s?.trim() || null
    try { done(await call<Entry>('save', { entry: { ...e, title: e.title.trim(), username: e.username.trim(), password: e.password || null, url: trim(e.url), notes: trim(e.notes), totp_secret: trim(e.totp_secret), folder: trim(e.folder)?.replace(/\\/g, '/').replace(/^\/+|\/+$/g, '') || null, fields: e.fields.filter((f) => f.value.trim()) } })); say('Enregistré') } catch (x) { setError(String(x)); setBusy(false) }
  }
  const missing = (['username', 'password', 'otp', 'url', 'files', 'notes'] as Part[]).filter((p) => !parts.includes(p))
  return <Modal wide title={start.id ? 'Modifier' : 'Nouvelle fiche'} close={() => changed ? setQuit(true) : close()} footer={<>{error && <p className="error" role="alert">{error}</p>}<button className="pill" disabled={busy} onClick={save}>Enregistrer</button></>}>
    <form className="fields" onSubmit={(x) => { x.preventDefault(); save() }}>
      <label>Nom<input autoFocus={!e.title} value={e.title} onChange={(x) => set({ title: x.target.value })} /></label>
      {parts.includes('username') && <label>Identifiant<input autoFocus={!!e.title && !start.id} value={e.username} autoComplete="off" spellCheck={false} onChange={(x) => set({ username: x.target.value })} /></label>}
      {parts.includes('password') && <div><label>Mot de passe<input className="mono" value={e.password || ''} autoComplete="off" spellCheck={false} onChange={(x) => set({ password: x.target.value })} /></label>
        <Meter value={e.password || ''} /><p className="acts"><button type="button" className="chip" onClick={() => set({ password: strong() })}>Créer un mot de passe fort</button><button type="button" className="chip" onClick={() => set({ password: easy() })}>Facile à retenir</button></p></div>}
      {parts.includes('otp') && <div><label>Code à usage unique<input className="mono" placeholder="Clé secrète ou lien otpauth://" value={e.totp_secret || ''} autoComplete="off" spellCheck={false} onChange={(x) => set({ totp_secret: x.target.value })} /></label>{(e.totp_secret || '').length > 7 && <Otp secret={e.totp_secret!} copy={() => {}} />}</div>}
      {parts.includes('url') && <label>Site web<input inputMode="url" placeholder="exemple.fr" value={e.url || ''} spellCheck={false} onChange={(x) => set({ url: x.target.value })} /></label>}
      {e.fields.map((f, i) => <div className="extra" key={f.id || i}>
        <input className="name" aria-label="Nom du champ" value={f.label} onChange={(x) => set({ fields: e.fields.map((y, j) => j === i ? { ...y, label: x.target.value } : y) })} />
        <button type="button" className="round" aria-label={`Retirer ${f.label}`} onClick={() => set({ fields: e.fields.filter((_, j) => j !== i) })}><Icon name="trash" size={18} /></button>
        {f.kind === 'multiline' ? <textarea rows={3} aria-label={f.label} className="mono" spellCheck={false} value={f.value} onChange={(x) => set({ fields: e.fields.map((y, j) => j === i ? { ...y, value: x.target.value } : y) })} />
          : <input aria-label={f.label} className={f.kind === 'secret' || f.kind === 'pin' ? 'mono' : ''} spellCheck={false} autoComplete="off" value={f.value} onChange={(x) => set({ fields: e.fields.map((y, j) => j === i ? { ...y, value: x.target.value } : y) })} />}</div>)}
      {parts.includes('files') && <div className="files"><span>Fichiers</span>{e.attachments.map((f) => <p key={f.id}><Icon name="file" /><b>{f.name}</b><small>{size(f.size)}</small><button type="button" className="round" aria-label={`Retirer ${f.name}`} onClick={() => set({ attachments: e.attachments.filter((x) => x.id !== f.id) })}><Icon name="trash" size={18} /></button></p>)}
        <button type="button" className="drop" onClick={() => call<Attachment[]>('add_files').then(addFiles, (m) => setError(String(m)))}>Choisir des fichiers, ou les déposer ici</button></div>}
      {parts.includes('notes') && <label>Note<textarea rows={start.item_type === 'note' ? 10 : 3} value={e.notes || ''} onChange={(x) => set({ notes: x.target.value })} /></label>}
      <label>Dossier<input list="folders" placeholder="Aucun" value={e.folder || ''} onChange={(x) => set({ folder: x.target.value })} /><datalist id="folders">{folders.map((f) => <option key={f} value={f} />)}</datalist></label>
      {adding ? <div className="acts">{missing.map((p) => <button type="button" className="chip" key={p} onClick={() => { setParts([...parts, p]); setAdding(false) }}>{NAMES[p]}</button>)}{extras.map((x) => <button type="button" className="chip" key={x[0]} onClick={() => { set({ fields: [...e.fields, field(x)] }); setAdding(false) }}>{x[0]}</button>)}</div>
        : <button type="button" className="pill soft" onClick={() => setAdding(true)}>Ajouter un champ</button>}
      <button hidden />
    </form>
    {quit && <Modal title="Quitter sans enregistrer ?" close={() => setQuit(false)} footer={<><button className="pill soft" onClick={() => setQuit(false)}>Continuer</button><button className="pill red" onClick={close}>Abandonner</button></>}><p>Les changements de cette fiche seront perdus.</p></Modal>}
  </Modal>
}
