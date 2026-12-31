# App Store Metadata — PassApp

- **Bundle ID:** `com.jetuil.passapp`
- **Version:** `1.0.0` (Build `2`)
- **Primary Category:** Utilities
- **Secondary Category:** Productivity
- **Age Rating:** 4+
- **Privacy Nutrition Label:** Data Not Collected

---

## English (en-US)

- **App Name:** PassApp — Offline Vault
- **Subtitle (30 chars max):** Local Password & 2FA Manager
- **Promotional Text (170 chars max):**
  Keep your passwords, 2FA codes, and private documents locked in a 100% local AES-256-GCM vault with Face ID and encrypted backups. Zero cloud, zero tracking.
- **Keywords (100 chars max):**
  password,vault,offline,2fa,totp,authenticator,local,encrypted,faceid,passkey,security,backup,notes
- **Description:**
  PassApp is a calm, fast, 100% local password manager and 2FA authenticator built for people who want total ownership of their digital keys—with no forced cloud subscription and zero tracking.

  **Why PassApp?**
  - **100% Local & Offline:** Your vault lives on your iPhone, encrypted with AES-256-GCM and PBKDF2-HMAC-SHA256 (600,000 iterations).
  - **Built-in 2FA / TOTP Codes:** Scan QR codes with your camera and copy live one-time codes with a single tap.
  - **Face ID & Touch ID:** Instant biometric unlock backed by the iOS Keychain, plus automatic lock whenever you leave the app.
  - **Encrypted Vault Backup:** Export an encrypted backup copy anytime via iOS Share Sheet so you never lose your vault.
  - **Easy Import:** Bring your existing logins from CSV/JSON exports in seconds.
  - **Private Notes & Encrypted Files:** Store Wi-Fi codes, recovery keys, ID cards, and encrypted attachments safely.
  - **Bilingual FR / EN Interface:** Switch cleanly between French and English anytime in Settings.

  **PassApp Pro (Optional):**
  - Lifetime unlock (€9.99 one-time) or Monthly (€1.99/month) via Apple StoreKit 2.
  - Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period in your Apple Account Settings.

---

## Français (fr-FR)

- **Nom de l'app :** PassApp — Coffre Hors Ligne
- **Sous-titre (30 car. max) :** Mots de passe & 2FA en local
- **Texte promotionnel (170 car. max) :**
  Gardez vos mots de passe, codes 2FA et documents privés dans un coffre local chiffré AES-256-GCM avec Face ID et sauvegarde chiffrée. Zéro cloud, zéro pistage.
- **Mots-clés (100 car. max) :**
  mot de passe,coffre,2fa,totp,hors ligne,local,chiffré,faceid,sécurité,sauvegarde,notes,gestionnaire
- **Description :**
  PassApp est un gestionnaire de mots de passe et d'authentification 2FA simple, rapide et 100 % local, conçu pour garder le contrôle total de vos accès sans cloud imposé ni pistage.

  **Points forts :**
  - **100 % local et chiffré :** Coffre protégé sur votre iPhone en AES-256-GCM + PBKDF2-HMAC-SHA256 (600 000 itérations).
  - **Codes 2FA (TOTP) intégrés :** Scannez un QR code et copiez vos codes temporaires en un geste.
  - **Face ID et Touch ID :** Déverrouillage instantané via le Trousseau iOS et verrouillage automatique dès que vous quittez l'app.
  - **Sauvegarde chiffrée :** Exportez votre coffre chiffré en un clic pour ne jamais perdre vos accès.
  - **Import simplifié :** Importez rapidement vos mots de passe depuis votre ancien gestionnaire.
  - **Notes privées et pièces jointes chiffrées :** Conservez codes Wi-Fi, clés de récupération et documents sensibles.
  - **Interface bilingue FR / EN :** Changez de langue instantanément dans les Réglages.

  **PassApp Pro (facultatif) :**
  - Déblocage à vie (9,99 € en une fois) ou abonnement mensuel (1,99 €/mois) via Apple StoreKit 2.
  - L'abonnement se renouvelle automatiquement sauf résiliation au moins 24 h avant la fin de la période en cours dans les réglages de votre compte Apple.

---

## Export Compliance Note (Encryption)

- `Info.plist` sets `ITSAppUsesNonExemptEncryption = false`.
- **Justification:** PassApp exclusively uses Apple's standard OS cryptographic frameworks (`CryptoKit` AES-GCM and `CommonCrypto` PBKDF2) solely for local personal data protection and authentication (exempt under US EAR 740.17(b) / standard OS encryption). No custom or proprietary cryptographic algorithms are implemented.
- **Note for France App Store distribution:** Verify whether French ANSSI encryption declaration is required if distributing strong symmetric encryption software in France, or document standard Apple OS encryption exemption in App Store Connect Export Compliance questionnaire.

---

## StoreKit 2 Products & Pricing

| Product ID | Type | Price (EUR) | Description |
| --- | --- | --- | --- |
| `com.jetuil.passapp.pro.lifetime` | Non-Consumable | €9.99 | PassApp Pro — Lifetime |
| `com.jetuil.passapp.pro.monthly` | Auto-Renewable Subscription | €1.99 / mo | PassApp Pro — Monthly |

---

## Apple Search Ads (ASA) Strategy

- **Exact Match High-Intent Keywords (FR & EN):**
  - `offline password manager`, `local password vault`, `no cloud password manager`, `2fa password manager`
  - `gestionnaire mot de passe hors ligne`, `coffre mot de passe local`, `coffre fort mot de passe`
- **Competitor / Discovery Ad Group (Broad Match):**
  - `keepass ios`, `bitwarden offline`, `1password alternative`, `totp authenticator`
- **Target CPA & Funnel:**
  - Optimize for Day-0 Lifetime conversion (€9.99) via high-trust privacy screenshots ("100% Local · Zero Cloud · AES-256-GCM · Encrypted Backup").
  - Keep initial CPT bids conservative (€0.40–€0.85) focusing on France, Switzerland, Belgium, Canada, and US privacy-focused queries.
