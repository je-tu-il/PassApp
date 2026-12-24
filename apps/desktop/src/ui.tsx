import { useEffect, useRef, type ReactNode } from 'react'
import { invoke } from '@tauri-apps/api/core'
import { basics } from './templates'

const paths: Record<string, string> = {
  user: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-8 8c0-4 4-6 8-6s8 2 8 6', all: 'M4 6h16M4 12h16M4 18h10', star: 'm12 3.500 2.600 5.400 5.900.8-4.300 4.100 1 5.900-5.200-2.800-5.200 2.800 1-5.900-4.300-4.100 5.900-.8Z',
  timer: 'M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16Zm0-12v4l2.500 2M9 2.500h6', note: 'M6 3.500h12v17H6Zm3 5h6m-6 4h6m-6 4h3', file: 'M7 3h7l5 5v13H7Zm7 0v5h5', card: 'M3 6h18v12.500H3Zm0 4h18M7 15h4', wifi: 'M3 9.500a13 13 0 0 1 18 0M6.500 13a8 8 0 0 1 11 0M10 16.500a3 3 0 0 1 4 0M12 19.500h.01',
  id: 'M3 5.500h18v13H3Zm5.500 7a1.800 1.800 0 1 0 0-3.600 1.800 1.800 0 0 0 0 3.600Zm-3 3.500c.4-1.600 1.500-2.300 3-2.300s2.600.7 3 2.300M15 10h3.500M15 13.500h3.500', wallet: 'M4 7.500h15v12H4ZM4 7.500 15 4v3.500M15.500 13.500h.01', server: 'M4 4.500h16v6H4Zm0 9h16v6H4ZM7.500 7.500h.01m-.01 9h.01',
  alert: 'M12 3.500 21.500 20h-19ZM12 10v4.500m0 2.500h.01', folder: 'M3 6h6l2 2.500h10V19H3Z', gear: 'M4 7h9m4 0h3M4 17h3m4 0h9M15 9.500a2.500 2.500 0 1 0 0-5 2.500 2.500 0 0 0 0 5Zm-6 10a2.500 2.500 0 1 0 0-5 2.500 2.500 0 0 0 0 5Z', lock: 'M6 11h12v9H6Zm2.500 0V8a3.500 3.500 0 0 1 7 0v3',
  plus: 'M12 5v14M5 12h14', copy: 'M9 9h11v11H9ZM5 15H4V4h11v1', eye: 'M2.500 12S6 5.500 12 5.500 21.500 12 21.500 12 18 18.500 12 18.500 2.500 12 2.500 12ZM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z', open: 'M10 5H5v14h14v-5M14 4h6v6m0-6-9 9', close: 'M6 6l12 12M18 6 6 18', trash: 'M5 7h14M10 7V4h4v3m3 0-1 13H8L7 7', edit: 'M4 20h4L19.500 8.500l-4-4L4 16Z', check: 'm5 12.500 4.500 4.500L19 7.500',
}
export const Icon = ({ name, size = 20, fill }: { name: string; size?: number; fill?: boolean }) =>
  <svg viewBox="0 0 24 24" width={size} height={size} fill={fill ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="1.900" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={paths[name]} /></svg>

const colors = ['#cc3d45', '#c76114', '#218059', '#127a8c', '#2e63c7', '#704dbf', '#b83885']
/** Même pastille que sur l'iPhone : l'initiale, et toujours la même couleur */
export function Badge({ title, type, size = 40 }: { title: string; type?: string | null; size?: number }) {
  const color = colors[[...title].reduce((n, c) => (n * 31 + c.codePointAt(0)!) % 9973, 0) % colors.length]
  const icon = type && type !== 'login' ? basics.find((b) => b.type === type)?.icon : null
  return <span className="badge" style={{ background: color, width: size, height: size, fontSize: size * .44 }} aria-hidden="true">{icon ? <Icon name={icon} size={size * .5} /> : [...title][0]?.toUpperCase() || '?'}</span>
}
export function Modal({ title, close, children, wide, footer }: { title: string; close?: () => void; children: ReactNode; wide?: boolean; footer?: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => { ref.current!.showModal() }, [])
  return <dialog ref={ref} className={wide ? 'wide' : ''} aria-label={title} onCancel={(e) => { e.preventDefault(); close?.() }}>
    <div className="top"><h2>{title}</h2>{close && <button className="round" onClick={close} aria-label="Fermer"><Icon name="close" /></button>}</div>
    <div className="inside">{children}</div>
    {footer && <div className="foot">{footer}</div>}
  </dialog>
}
export const call = <T = void,>(name: string, args?: Record<string, unknown>) => invoke<T>(name, args)
export const size = (n: number) => n < 1024 ? `${n} o` : n < 1048576 ? `${Math.round(n / 1024)} Ko` : `${(n / 1048576).toFixed(1).replace('.', ',')} Mo`
export async function copyText(text: string) { try { await call('copy', { text }) } catch { await navigator.clipboard.writeText(text) } }
/** Rend visibles les espaces et les confusions 0/O */
export const Secret = ({ text }: { text: string }) => <>{[...text].map((c, i) => /\d/.test(c) ? <i key={i} className="n">{c}</i> : /[^\p{L}\s]/u.test(c) ? <i key={i} className="s">{c}</i> : c)}</>
/** Ctrl+Alt+Shift+P, touche par touche */
export const Keys = ({ of }: { of: string }) => <span className="kbds">{of.replace('Shift', 'Maj').split('+').map((k) => <kbd key={k}>{k}</kbd>)}</span>
