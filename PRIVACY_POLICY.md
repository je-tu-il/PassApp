# Privacy Policy — PassApp

**Last updated:** 2026  
**Bundle Identifier:** `com.jetuil.passapp`  
**Contact:** support@jetuil.app

---

## English

### 1. Zero Data Collection
PassApp is a local-first, offline encrypted password manager. **We do not collect, store, transmit, or sell any personal data.** PassApp contains no third-party analytics SDKs, no crash-reporting telemetry, and no advertising or tracking frameworks (`NSPrivacyTracking = false`, `NSPrivacyCollectedDataTypes = []`).

### 2. Local Encryption & Security
All vault entries, passwords, 2FA (TOTP) secrets, notes, and attachments are stored exclusively on your device and encrypted using:
- **AES-256-GCM** authenticated encryption
- **PBKDF2-HMAC-SHA256** key derivation (600,000 iterations) with a cryptographically random 16-byte salt
- **iOS Complete File Protection** (`NSFileProtectionComplete`)

Your master password never leaves your device and cannot be recovered by the developer.

### 3. Device Permissions
- **Face ID / Touch ID (`NSFaceIDUsageDescription`):** Optional biometric unlock using the iOS Keychain (`kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet`). Biometric data is handled strictly by iOS Secure Enclave and is never accessible to PassApp.
- **Camera (`NSCameraUsageDescription`):** Used solely on demand to scan `otpauth://` QR codes for two-factor authentication. No photos or video frames are saved or transmitted.
- **UserDefaults (`CA92.1`):** Used strictly for local app preferences (accent theme, interface language, biometric toggle preference).

### 4. Encrypted Backups
When you choose **Export Encrypted Backup** in Settings, PassApp shares a copy of your already-encrypted vault file (`PassApp-Vault-*.passapp`) using the standard iOS Share Sheet so you can safely back it up to iCloud Drive, Files, or another device. Plaintext secrets are never exported in that backup file.

### 5. In-App Purchases
Optional PassApp Pro purchases (`com.jetuil.passapp.pro.lifetime` and `com.jetuil.passapp.pro.monthly`) are processed exclusively by Apple via StoreKit 2. We never receive your payment details.

---

## Français

### 1. Zéro collecte de données
PassApp est un gestionnaire de mots de passe local et hors ligne. **Nous ne collectons, ne stockons, ne transmettons et ne vendons aucune donnée personnelle.** PassApp n'intègre aucun SDK d'analyse, aucune télémétrie et aucun traceur publicitaire (`NSPrivacyTracking = false`, `NSPrivacyCollectedDataTypes = []`).

### 2. Chiffrement local et sécurité
Vos identifiants, mots de passe, codes 2FA (TOTP), notes et pièces jointes sont stockés exclusivement sur votre appareil et chiffrés avec :
- **AES-256-GCM** (chiffrement authentifié)
- **PBKDF2-HMAC-SHA256** (600 000 itérations) avec sel aléatoire de 16 octets
- **Protection complète des fichiers iOS** (`completeFileProtection`)

Votre mot de passe principal ne quitte jamais votre appareil et personne ne peut le récupérer à votre place.

### 3. Autorisations de l'appareil
- **Face ID / Touch ID :** Déverrouillage biométrique facultatif via le Trousseau iOS local uniquement.
- **Appareil photo :** Utilisé uniquement à la demande pour lire les QR codes 2FA (`otpauth://`). Aucune image n'est conservée ni transmise.
- **UserDefaults (`CA92.1`) :** Préférences locales d'affichage uniquement (couleur, langue, préférence biométrique).

### 4. Sauvegardes chiffrées
Lorsque vous utilisez **Exporter une sauvegarde chiffrée** dans les Réglages, PassApp partage uniquement une copie déjà chiffrée du coffre via la feuille de partage iOS.

### 5. Achats intégrés
Les achats facultatifs PassApp Pro sont traités exclusivement par Apple via StoreKit 2.
