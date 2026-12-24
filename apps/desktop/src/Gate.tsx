import { useEffect, useState } from 'react'
import type { Status } from './contracts'
import { Icon, call } from './ui'
import { strength } from './passwords'

export const LEVELS = ['Trop facile à deviner', 'Correct', 'Solide']
export const Meter = ({ value }: { value: string }) => value ? <p className={'meter l' + strength(value)}><i /><i /><i /><span>{LEVELS[strength(value)]}</span></p> : null

export function Unlock({ status, small }: { status: Status; small?: boolean }) {
  const [password, setPassword] = useState(''), [error, setError] = useState(''), [busy, setBusy] = useState(false)
  const run = async (action: () => Promise<unknown>) => { setBusy(true); setError(''); try { await action(); setPassword('') } catch (e) { setError(String(e)) } setBusy(false) }
  const hello = () => run(() => call('hello_unlock'))
  return <form className={small ? 'gate small' : 'gate'} onSubmit={(e) => { e.preventDefault(); if (password) run(() => call('unlock', { password })) }}>
    <span className="seal"><Icon name="lock" size={small ? 26 : 40} /></span>
    <h1>{small ? 'PassApp est verrouillé' : 'Bon retour'}</h1>
    <input type="password" autoFocus placeholder="Mot de passe maître" aria-label="Mot de passe maître" value={password} onChange={(e) => setPassword(e.target.value)} aria-invalid={!!error} />
    {error && <p className="error" role="alert">{error}</p>}
    <button className="pill" disabled={busy || !password}>{busy ? 'Ouverture…' : 'Déverrouiller'}</button>
    {status.hello && <button type="button" className="pill soft" disabled={busy} onClick={hello}>Utiliser Windows Hello</button>}
  </form>
}
export function Create() {
  const [a, setA] = useState(''), [b, setB] = useState(''), [error, setError] = useState(''), [busy, setBusy] = useState(false)
  useEffect(() => setError(''), [a, b])
  return <form className="gate" onSubmit={async (e) => {
    e.preventDefault()
    if (a.length < 8) return setError('Choisis au moins 8 caractères.')
    if (a !== b) return setError('Les deux mots de passe sont différents.')
    setBusy(true); try { await call('create', { password: a }) } catch (x) { setError(String(x)) } setBusy(false)
  }}>
    <span className="seal"><Icon name="lock" size={40} /></span>
    <h1>Crée ton coffre</h1>
    <p>Un seul mot de passe à retenir. Il ne quitte pas cet ordinateur, et personne ne peut le retrouver à ta place : note-le en lieu sûr.</p>
    <input type="password" autoFocus placeholder="Mot de passe maître" aria-label="Mot de passe maître" value={a} onChange={(e) => setA(e.target.value)} />
    <Meter value={a} />
    <input type="password" placeholder="Encore une fois" aria-label="Encore une fois" value={b} onChange={(e) => setB(e.target.value)} />
    {error && <p className="error" role="alert">{error}</p>}
    <button className="pill" disabled={busy}>{busy ? 'Création…' : 'Créer mon coffre'}</button>
  </form>
}
