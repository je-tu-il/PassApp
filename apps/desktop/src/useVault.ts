import { useCallback, useEffect, useState } from 'react'
import { listen } from '@tauri-apps/api/event'
import type { Entry, Status } from './contracts'
import { call } from './ui'

const TINTS: Record<string, [string, string]> = { emerald: ['#0d7854', '#46c294'], amber: ['#b8521a', '#f0995c'], sapphire: ['#1f5fc7', '#7fb0ff'], amethyst: ['#7347c2', '#b89aff'], ruby: ['#bd244d', '#ff8aa5'] }
export const accents: [string, string][] = [['emerald', 'Émeraude'], ['amber', 'Ambre'], ['sapphire', 'Saphir'], ['amethyst', 'Améthyste'], ['ruby', 'Rubis']]
export const tint = (name: string) => TINTS[name] ?? TINTS.emerald

/** L'état vient toujours du cœur Rust : les deux fenêtres et le navigateur voient la même chose */
export function useVault() {
  const [status, setStatus] = useState<Status | null>(null), [entries, setEntries] = useState<Entry[]>([])
  const refresh = useCallback(async () => {
    const s = await call<Status>('status')
    setEntries(s.locked ? [] : (await call<Entry[]>('entries').catch(() => [])).sort((a, b) => a.title.localeCompare(b.title, 'fr', { sensitivity: 'base', numeric: true })))
    setStatus(s)
  }, [])
  useEffect(() => { refresh(); const off = listen('vault', refresh); return () => { off.then((f) => f()) } }, [refresh])
  useEffect(() => {
    if (!status) return
    const dark = matchMedia('(prefers-color-scheme: dark)')
    const paint = () => {
      const night = status.theme === 'dark' || status.theme === 'auto' && dark.matches, root = document.documentElement
      root.dataset.theme = night ? 'dark' : 'light'; root.style.setProperty('--tint', tint(status.accent)[night ? 1 : 0])
    }
    paint(); dark.addEventListener('change', paint); return () => dark.removeEventListener('change', paint)
  }, [status])
  return { status, entries, refresh }
}
export const find = (list: Entry[], text: string) => {
  const flat = (s: string) => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  const words = flat(text).split(/\s+/).filter(Boolean)
  return words.length ? list.filter((e) => { const all = flat([e.title, e.username, e.url, e.folder, e.item_type === 'note' ? e.notes : ''].join(' ')); return words.every((w) => all.includes(w)) }) : list
}
