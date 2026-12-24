# PassApp sur iPhone

- Fiches libres : identifiant, mot de passe, code à usage unique, clé de récupération, codes de secours, PIN, note, fichiers. Les services connus arrivent avec leurs champs (`Models/Templates.swift`).
- Fichiers et photos : un fichier chiffré AES-256-GCM par pièce jointe. Photos et PDF se lisent depuis la mémoire. Word, Excel et les autres passent par Aperçu d'Apple, avec une copie protégée effacée à la fermeture.
- Face ID est actif par défaut, sauf refus.

## Ce que l'installation hors App Store empêche

- Remplir les mots de passe dans les autres apps demande le droit « AutoFill Credential Provider », donc un compte développeur payant. L'extension de `CredentialProvider` est une ébauche, absente de l'app.
- L'app Mots de passe d'Apple ne propose son propre mot de passe fort que si l'app est reliée à un site web, ce qui demande aussi ce compte. PassApp propose donc le sien et le copie dans les deux champs. Un mot de passe collé ou rempli d'un coup va lui aussi dans les deux.
