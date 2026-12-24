import type { Entry, Field, FieldKind } from './contracts'

export type Part = 'username' | 'password' | 'otp' | 'url' | 'files' | 'notes'
export type Template = { name: string; icon: string; type: string; url?: string; parts: Part[]; fields: [string, FieldKind][] }

const t = (name: string, icon: string, type: string, parts: Part[], fields: [string, FieldKind][] = [], url?: string): Template => ({ name, icon, type, parts, fields, url })

export const basics: Template[] = [
  t('Compte', 'user', 'login', ['username', 'password', 'url']),
  t('Note', 'note', 'note', ['notes']),
  t('Fichier', 'file', 'file', ['files']),
  t('Carte bancaire', 'card', 'card', [], [['Titulaire', 'text'], ['Numéro', 'pin'], ['Expiration', 'text'], ['Cryptogramme', 'pin'], ['Code secret', 'pin']]),
  t('Wi-Fi', 'wifi', 'wifi', ['password'], [['Nom du réseau', 'text']]),
  t('Identité', 'id', 'identity', ['files'], [['Numéro', 'secret'], ['Expire le', 'text']]),
  t('Portefeuille crypto', 'wallet', 'wallet', [], [['Phrase de récupération', 'multiline'], ['Code PIN', 'pin'], ['Adresse', 'text']]),
  t('Serveur', 'server', 'server', ['username', 'password'], [['Adresse', 'text'], ['Clé SSH', 'multiline'], ['Phrase de la clé', 'secret']]),
]
const full: Part[] = ['username', 'password', 'otp']
export const services: Template[] = [
  t('Apple', '', 'login', ['username', 'password'], [['Clé de récupération', 'secret'], ["Code de l'iPhone", 'pin'], ['Téléphone de confiance', 'phone']], 'https://account.apple.com'),
  t('Google', '', 'login', full, [['Codes de secours', 'multiline'], ['E-mail de récupération', 'email']], 'https://accounts.google.com'),
  t('Microsoft', '', 'login', full, [['Code de récupération', 'secret']], 'https://account.microsoft.com'),
  t('Instagram', '', 'login', full, [['Codes de secours', 'multiline']], 'https://www.instagram.com'),
  t('Discord', '', 'login', full, [['Codes de secours', 'multiline']], 'https://discord.com'),
  t('GitHub', '', 'login', full, [['Codes de récupération', 'multiline'], ["Jeton d'accès", 'secret']], 'https://github.com'),
  t('Amazon', '', 'login', full, [], 'https://www.amazon.fr'),
  t('Steam', '', 'login', ['username', 'password'], [['Code de récupération', 'secret']], 'https://store.steampowered.com'),
  t('Netflix', '', 'login', ['username', 'password'], [['Code du profil', 'pin']], 'https://www.netflix.com'),
]
export const extras: [string, FieldKind][] = [
  ['Clé de récupération', 'secret'], ['Codes de secours', 'multiline'], ['Phrase secrète', 'multiline'], ['Code PIN', 'pin'], ['Question secrète', 'text'],
  ['Réponse secrète', 'secret'], ['E-mail', 'email'], ['Téléphone', 'phone'], ['Autre mot de passe', 'secret'], ['Autre champ', 'text'],
]
export const field = ([label, kind]: [string, FieldKind]): Field => ({ id: crypto.randomUUID(), label, kind, value: '' })
export const hidden = (f: Field) => ['secret', 'pin', 'multiline'].includes(f.kind)
export const blank = (from: Template): Entry => ({
  id: '', title: from.url ? from.name : '', username: '', password: '', url: from.url ?? '', notes: '', totp_secret: '', category: 'Personnel', favorite: false,
  updated_at: 0, folder: null, item_type: from.type, attachments: [], fields: from.fields.map(field),
})
export const partsOf = (e: Entry): Part[] => {
  const base = basics.find((b) => b.type === (e.item_type || 'login'))?.parts ?? ['username', 'password']
  const has: Record<Part, boolean> = { username: !!e.username, password: !!e.password, otp: !!e.totp_secret, url: !!e.url, files: e.attachments.length > 0, notes: !!e.notes }
  return (['username', 'password', 'otp', 'url', 'files', 'notes'] as Part[]).filter((p) => base.includes(p) || has[p])
}
