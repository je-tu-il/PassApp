const pick = (max: number) => {
  const limit = Math.floor(2 ** 32 / max) * max, box = new Uint32Array(1)
  do crypto.getRandomValues(box); while (box[0] >= limit)
  return box[0] % max
}
/** Au moins une lettre de chaque sorte, sans caractères qui se confondent */
export function strong(length = 20) {
  const groups = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '!@#$%&*-_=+?'], all = groups.join('')
  const letters = groups.map((g) => g[pick(g.length)])
  while (letters.length < length) letters.push(all[pick(all.length)])
  for (let i = letters.length - 1; i > 0; i--) { const j = pick(i + 1); [letters[i], letters[j]] = [letters[j], letters[i]] }
  return letters.join('')
}
/** Facile à retenir : quatre mots inventés, environ 73 bits de hasard */
export const easy = () => Array.from({ length: 4 }, () => {
  const word = Array.from({ length: 3 }, () => 'bdfgjklmnprstv'[pick(14)] + 'aeiou'[pick(5)]).join('')
  return word[0].toUpperCase() + word.slice(1)
}).join('-')

const COMMON = /^(password|motdepasse|azerty|qwerty|admin|welcome|bienvenue|soleil|loulou|doudou|marseille|iloveyou|jetaime|abc|123)/i
/** 0 faible, 1 moyen, 2 solide */
export function strength(p: string) {
  const kinds = [/[a-z]/, /[A-Z]/, /\d/, /[^a-zA-Z0-9]/].filter((r) => r.test(p)).length, different = new Set(p).size
  if (p.length < 9 || different < 6 || COMMON.test(p) && p.length < 16) return 0
  return p.length >= 14 && (kinds >= 2 || p.length >= 20) ? 2 : 1
}
