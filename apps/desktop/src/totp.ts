/** Lecture des liens otpauth:// ; les codes eux-mêmes sont calculés par le cœur Rust. */

// Extraction des métadonnées d'une URL otpauth://totp/
export function parseOtpAuthUri(uri: string): {
  secret?: string
  issuer?: string
  account?: string
} | null {
  if (!uri.toLowerCase().startsWith('otpauth://totp/')) return null
  try {
    const url = new URL(uri)
    // Un code à 8 chiffres ou toutes les 60 secondes garde son lien entier
    const special = /[?&](digits=(?!6)|period=(?!30\b)|algorithm=(?!sha1\b))/i.test(uri)
    const secret = special ? uri : url.searchParams.get('secret') || undefined
    let issuer = url.searchParams.get('issuer') || undefined
    let account: string | undefined

    // Le chemin d'accès contient souvent 'issuer:account' ou juste 'account'
    const path = decodeURIComponent(url.pathname.replace(/^\/\/?totp\/?/i, ''))
    if (path.includes(':')) {
      const parts = path.split(':')
      if (!issuer) issuer = parts[0]?.trim()
      account = parts.slice(1).join(':').trim()
    } else {
      account = path.trim()
    }

    return { secret, issuer, account }
  } catch {
    return null
  }
}
