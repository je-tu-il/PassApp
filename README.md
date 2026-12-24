# 🔐 PassApp — Gestionnaire de Mots de Passe Local-First & Multiplateforme

[![Release](https://img.shields.io/github/v/release/je-tu-il/PassApp?color=blue&label=Version)](https://github.com/je-tu-il/PassApp/releases/latest)
[![Build & Release](https://github.com/je-tu-il/PassApp/actions/workflows/build.yml/badge.svg)](https://github.com/je-tu-il/PassApp/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Plateformes-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20iOS-orange.svg)](https://github.com/je-tu-il/PassApp/releases/latest)

> **PassApp** est un coffre-fort de mots de passe souverain, rapide et moderne. Vos identifiants restent **100% sur votre appareil**, chiffrés avec les standards les plus stricts de la cryptographie moderne. Aucun compte en ligne obligatoire, aucun abonnement, zéro tracking.

---

## 🚀 Téléchargement Direct & Installation (Pour tous)

Rendez-vous sur la page des [**Dernières Versions (Releases)**](https://github.com/je-tu-il/PassApp/releases/latest) et téléchargez le fichier correspondant à votre appareil :

| Système | Fichier à télécharger | Guide d'installation simple |
| :--- | :--- | :--- |
| 🪟 **Windows** | `PassApp_*_x64-setup.exe` ou `.msi` | Double-cliquez sur l'installateur et laissez-vous guider. L'application apparaîtra dans votre menu Démarrer. |
| 🍏 **macOS** | `PassApp_*_universal.dmg` | Ouvrez le `.dmg` et glissez l'icône **PassApp** dans votre dossier **Applications**. |
| 🐧 **Linux** | `PassApp_*_amd64.AppImage` ou `.deb` | Pour l'AppImage : clic-droit → Propriétés → Autoriser l'exécution, puis double-cliquez. Pour Debian/Ubuntu : `sudo dpkg -i PassApp_*.deb`. |
| 📱 **iOS (iPhone/iPad)** | `PassApp-AltStore.ipa` | Installez via [AltStore](https://altstore.io/), [SideStore](https://sidestore.io/) ou [Sideloadly](https://sideloadly.io/). |

---

## ✨ Ce que fait l'application de bureau

- **Remplit les sites** dans Brave, Chrome, Edge et Firefox : le compte est proposé sous le champ, avec le code à usage unique. Les nouveaux comptes sont proposés à l'enregistrement. L'extension ne garde aucun mot de passe, elle les demande à l'application.
- **Remplit les autres logiciels** : `Ctrl Alt P` ouvre une petite fenêtre, `Entrée` tape l'identifiant et le mot de passe. Si ce raccourci est déjà pris, PassApp en choisit un autre et l'affiche dans ses réglages.
- **Windows Hello** : ouvrir avec le visage, le doigt ou le code du PC.
- **Fiches** : comptes, notes, fichiers, cartes, Wi-Fi, identités, serveurs. Recherche, dossiers, favoris, et une liste des mots de passe faibles ou répétés.
- **Import** depuis Chrome, Brave, Edge, Firefox, Bitwarden, KeePass, 1Password. **Export** lisible par PassApp sur iPhone.
- **Synchronisation** par un dossier partagé (Syncthing, OneDrive, iCloud). Le fichier y reste chiffré.
- **Chiffrement** : AES-256-GCM, clé tirée du mot de passe maître par Argon2id (64 Mo, 3 passes). Copies effacées du presse-papiers après 30 secondes.

### Relier le navigateur

1. Dans PassApp : **Réglages**, puis **Navigateurs**. Les étapes y sont écrites, avec un bouton qui ouvre le dossier de l'extension.
2. Dans le navigateur, clique sur l'icône PassApp, puis **Relier**, et accepte dans PassApp.

Un mot de passe n'est donné qu'au site pour lequel il est enregistré, et jamais à une page `http` s'il vient d'un site `https`.

---

## 🛠️ Architecture Technique

PassApp repose sur un monorepo modulaire hautement performant :

```text
PassApp/
├── apps/
│   ├── desktop/       # Application Tauri v2 + React / TypeScript / Vite
│   ├── extension/     # Extension de navigateur WebExtensions (Chrome/Firefox)
│   └── ios/           # Application native iOS SwiftUI + Credential Provider
├── crates/
│   ├── crypto-core/   # Noyau cryptographique Rust (AES-GCM, Argon2id, SHA-256)
│   └── sync-core/     # Moteur de synchronisation local et fusion de versions
├── packages/
│   └── contracts/     # Définition des types et schémas TypeScript partagés
└── docs/              # Spécifications détaillées et décisions d'architecture
```

---

## 💻 Développement Local

### Prérequis
- [Node.js](https://nodejs.org/) (v20+)
- [Rust & Cargo](https://rustup.rs/) (stable)
- Sur Linux : `libwebkit2gtk-4.1-dev`, `libgtk-3-dev`, `libayatana-appindicator3-dev`

### Démarrage de l'application Desktop
```bash
# Dépendances de l'interface
cd apps/desktop
npm install

# Lancement en mode développement (Tauri + Vite)
npm run tauri dev

# Avec un coffre d'essai, sans toucher au vrai (PowerShell)
$env:PASSAPP_DIR = "$env:TEMP\\passapp-essai"; npm run tauri dev
```

### Tests des modules Rust
```bash
cargo test --workspace
```

---

## 📄 Licence

Ce projet est sous licence **MIT** — vous êtes libre de l'utiliser, le modifier et le distribuer. Voir le fichier [LICENSE](LICENSE) pour plus de détails.
