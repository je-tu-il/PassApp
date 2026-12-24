# PassApp dans le navigateur

L'extension relie les pages à l'application PassApp installée sur l'ordinateur. Elle ne garde aucun mot de passe : elle demande, l'application répond quand elle est déverrouillée.

- Sous un champ de connexion, les comptes du site sont proposés (`Bas`, puis `Entrée`).
- `Ctrl Maj L` remplit directement le premier.
- Les codes à usage unique sont remplis aussi.
- Après une connexion, un nouveau compte ou un mot de passe changé est proposé à l'enregistrement.

## Installer

Brave, Chrome, Edge : page des extensions, « Mode développeur », puis glisser ce dossier. PassApp l'ouvre depuis Réglages, Navigateurs.

Firefox : `about:debugging#/runtime/this-firefox`, « Charger un module temporaire », puis `manifest.json`. Firefox l'oublie à chaque redémarrage tant que l'extension n'est pas signée par Mozilla.

Ensuite : icône PassApp, **Relier**, puis accepter dans l'application.

## Comment ça marche

`content.js` (la page) → `background.js` → PassApp par la messagerie native du navigateur. L'adresse du site vient du navigateur, jamais de la page. Chaque navigateur a sa clé, acceptée une fois dans PassApp et révocable dans ses réglages.
