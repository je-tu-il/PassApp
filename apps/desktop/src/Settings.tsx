import { useState } from 'react'
import type { Entry, Status } from './contracts'
import { parseUniversalImport } from './importer'
import { Meter } from './Gate'
import { Icon, Keys, Modal, call } from './ui'
import { accents, tint } from './useVault'

function Switch({ on, label, detail, change, busy }: { on: boolean; label: string; detail?: string; busy: boolean; change: (v: boolean) => void }) {
  return <label className="switch"><span>{label}{detail && <small>{detail}</small>}</span><input type="checkbox" role="switch" checked={on} disabled={busy} onChange={(e) => change(e.target.checked)} /></label>
}

export default function Settings({ status: s, close, say }: { status: Status; close: () => void; say: (t: string) => void }) {
  const [panel, setPanel] = useState<'browser' | 'password' | 'export' | 'import' | null>(null), [busy, setBusy] = useState(false)
  const run = async (action: () => Promise<unknown>, ok?: string) => { setBusy(true); try { const r = await action(); if (ok && r !== false) say(ok) } catch (e) { say(String(e)) } setBusy(false) }
  const set = (name: string, value: unknown) => run(() => call('set', { name, value }))
  return <Modal title="Réglages" close={close} wide>
    <h3>Remplissage</h3>
    <div className="block">
      <button className="go" onClick={() => setPanel('browser')}><span>Navigateurs<small>{s.browsers.length ? `Reliés : ${s.browsers.join(', ')}` : 'Remplir les sites et garder les nouveaux comptes'}</small></span><Icon name="open" /></button>
      <div className="switch"><span>Dans les autres logiciels<small>{s.shortcut ? 'La petite fenêtre tape l\'identifiant et le mot de passe' : 'Tous les raccourcis possibles sont pris par d\'autres logiciels'}</small></span>{s.shortcut && <Keys of={s.shortcut} />}</div>
      <Switch busy={busy} on={s.autostart} label="Démarrer avec l'ordinateur" detail="PassApp attend près de l'horloge" change={(v) => set('autostart', v)} />
    </div>
    <h3>Sécurité</h3>
    <div className="block">
      {s.hello_ready && <Switch busy={busy} on={s.hello} label="Windows Hello" detail="Ouvrir avec le visage, le doigt ou le code du PC" change={(on) => run(() => call('hello_on', { on }))} />}
      <label className="switch"><span>Verrouiller après<small>Toujours verrouillé quand la session Windows se ferme</small></span><select value={s.lock_minutes} onChange={(e) => set('lock_minutes', +e.target.value)}>{[1, 5, 10, 30, 60].map((n) => <option key={n} value={n}>{n} min</option>)}<option value={0}>Jamais</option></select></label>
      <button className="go" onClick={() => setPanel('password')}><span>Changer le mot de passe maître</span></button>
    </div>
    <h3>Mes données</h3>
    <div className="block">
      <button className="go" onClick={() => setPanel('import')}><span>Importer<small>Chrome, Brave, Edge, Firefox, Bitwarden, KeePass, 1Password…</small></span></button>
      {s.sync_path ? <div className="switch"><span>Synchronisé avec un dossier<small>{s.sync_path}</small></span><span className="acts"><button className="chip" disabled={busy} onClick={() => run(() => call('sync_now'), 'À jour')}>Mettre à jour</button><button className="chip" onClick={() => run(() => call('sync_stop'))}>Arrêter</button></span></div>
        : <button className="go" disabled={busy} onClick={() => run(() => call('sync_choose'), 'Dossier synchronisé')}><span>Synchroniser avec un dossier<small>Syncthing, OneDrive, iCloud… Le contenu y reste chiffré</small></span></button>}
      <button className="go" onClick={() => setPanel('export')}><span>Exporter<small>Un fichier lisible par PassApp sur iPhone</small></span></button>
    </div>
    <h3>Apparence</h3>
    <div className="block">
      <div className="switch"><span>Couleur</span><span className="inks">{accents.map(([id, name]) => <button key={id} aria-label={name} aria-pressed={s.accent === id} style={{ background: tint(id)[0] }} onClick={() => set('accent', id)}>{s.accent === id && <Icon name="check" />}</button>)}</span></div>
      <label className="switch"><span>Thème</span><select value={s.theme} onChange={(e) => set('theme', e.target.value)}><option value="auto">Comme Windows</option><option value="light">Clair</option><option value="dark">Sombre</option></select></label>
    </div>
    {panel === 'browser' && <Browser status={s} close={() => setPanel(null)} say={say} />}
    {panel === 'password' && <Password close={() => setPanel(null)} say={say} />}
    {panel === 'export' && <Export close={() => setPanel(null)} say={say} />}
    {panel === 'import' && <Import close={() => setPanel(null)} say={say} />}
  </Modal>
}

function Browser({ status: s, close, say }: { status: Status; close: () => void; say: (t: string) => void }) {
  const [which, setWhich] = useState('brave')
  const address = `${which}://extensions`
  return <Modal title="Relier un navigateur" close={close}>
    <div className="pick">{[['brave', 'Brave'], ['chrome', 'Chrome'], ['edge', 'Edge']].map(([id, name]) => <button key={id} className="chip" aria-pressed={which === id} onClick={() => setWhich(id)}>{name}</button>)}</div>
    <ol className="how">
      <li>Copie cette adresse et ouvre-la dans le navigateur.<button className="chip" onClick={() => navigator.clipboard.writeText(address).then(() => say('Adresse copiée'))}>{address}</button></li>
      <li>Active « Mode développeur », en haut à droite.</li>
      <li>Ouvre le dossier de l'extension, puis glisse-le sur la page.<button className="chip" onClick={() => call('extension', { open: true }).catch((e) => say(String(e)))}>Ouvrir le dossier</button></li>
      <li>Clique sur l'icône PassApp du navigateur, puis « Relier ».</li>
    </ol>
    {s.browsers.length > 0 && <div className="block">{s.browsers.map((b) => <div className="switch" key={b}><span>{b}</span><button className="chip" onClick={() => call('set', { name: 'browser', value: b })}>Délier</button></div>)}</div>}
  </Modal>
}
function Password({ close, say }: { close: () => void; say: (t: string) => void }) {
  const [a, setA] = useState(''), [b, setB] = useState(''), [c, setC] = useState(''), [error, setError] = useState('')
  const save = async () => { if (b !== c) return setError('Les deux nouveaux mots de passe sont différents.'); try { await call('change_password', { current: a, new: b }); say('Mot de passe maître changé'); close() } catch (e) { setError(String(e)) } }
  return <Modal title="Mot de passe maître" close={close} footer={<><p className="error" role="alert">{error}</p><button className="pill" onClick={save}>Changer</button></>}>
    <form className="fields" onSubmit={(e) => { e.preventDefault(); save() }}><label>Actuel<input type="password" autoFocus value={a} onChange={(e) => setA(e.target.value)} /></label><div><label>Nouveau<input type="password" value={b} onChange={(e) => setB(e.target.value)} /></label><Meter value={b} /></div><label>Nouveau, encore une fois<input type="password" value={c} onChange={(e) => setC(e.target.value)} /></label><button hidden /></form>
  </Modal>
}
function Export({ close, say }: { close: () => void; say: (t: string) => void }) {
  const [a, setA] = useState(''), [error, setError] = useState('')
  const save = async () => { try { if (await call<boolean>('export', { password: a })) say('Export enregistré'); close() } catch (e) { setError(String(e)) } }
  return <Modal title="Exporter" close={close} footer={<><p className="error" role="alert">{error}</p><button className="pill" disabled={!a} onClick={save}>Choisir où l'enregistrer</button></>}>
    <p>Ce fichier contient tous tes mots de passe en clair. Envoie-le à ton iPhone, importe-le, puis supprime-le.</p>
    <form className="fields" onSubmit={(e) => { e.preventDefault(); save() }}><label>Mot de passe maître<input type="password" autoFocus value={a} onChange={(e) => setA(e.target.value)} /></label></form></Modal>
}
function Import({ close, say }: { close: () => void; say: (t: string) => void }) {
  const [found, setFound] = useState<{ name: string; items: Entry[] } | null>(null), [error, setError] = useState(''), [busy, setBusy] = useState(false)
  const read = async () => {
    setError('')
    try {
      const text = await call<string | null>('read_import'); if (text === null) return
      const r = parseUniversalImport(text), items = r.items.map((i): Entry => ({ id: '', title: i.title, username: i.username, password: i.password || null, url: i.url || null, notes: i.notes || null, totp_secret: i.totpSecret || null, category: i.category, favorite: i.favorite, updated_at: 0, folder: i.folder || null, item_type: i.itemType || 'login', attachments: i.attachments || [], fields: i.fields || [] }))
      if (items.length) setFound({ name: r.formatDetected, items }); else setError('Aucun mot de passe trouvé dans ce fichier.')
    } catch (e) { setError(String(e)) }
  }
  const save = async () => { setBusy(true); try { const n = await call<number>('import', { items: found!.items }); say(n ? `${n} fiche${n > 1 ? 's' : ''} ajoutée${n > 1 ? 's' : ''}` : 'Tout était déjà dans le coffre'); close() } catch (e) { setError(String(e)); setBusy(false) } }
  return <Modal title="Importer" close={close} footer={<>{error && <p className="error" role="alert">{error}</p>}{found ? <button className="pill" disabled={busy} onClick={save}>Ajouter {found.items.length} fiche{found.items.length > 1 ? 's' : ''}</button> : <button className="pill" onClick={read}>Choisir le fichier</button>}</>}>
    {found ? <><p>{found.name}</p><ul className="peek">{found.items.slice(0, 40).map((e, i) => <li key={i}><b>{e.title}</b><small>{e.username}</small></li>)}</ul></>
      : <ol className="how"><li>Dans ton navigateur ou ton ancien gestionnaire, cherche « Exporter les mots de passe ».</li><li>Choisis ici le fichier obtenu, en CSV ou JSON.</li><li>Supprime-le ensuite : il contient tout en clair.</li></ol>}</Modal>
}
