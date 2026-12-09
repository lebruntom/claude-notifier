<p align="center"><img src="AppIcon.png" width="128" alt="Claude Notifier"></p>

<h1 align="center">Claude Notifier</h1>

<p align="center">
Une « Dynamic Island » pour <a href="https://claude.com/claude-code">Claude Code</a> sur macOS.<br>
Suis tes sessions Claude Code depuis le haut de l'écran, et réponds-leur sans revenir dans VSCode.
</p>

> Projet personnel et non officiel, sans lien avec Anthropic.

---

## Ce que ça fait

- **Pilule en haut de l'écran**, collée à l'encoche si ton Mac en a une. Elle affiche ce que fait chaque session : action en cours, étapes, extrait de la réflexion de Claude, chrono.
- **Alertes** quand Claude a terminé ou attend une action de ta part. La pilule rebondit et joue un son. L'alerte reste affichée tant que tu n'es pas allé sur la fenêtre VSCode concernée.
- **Autoriser / Refuser** une commande depuis la pilule.
- **Répondre à Claude** depuis la pilule quand il a terminé, avec des réponses rapides en un clic ou un texte libre.
- **Consigne suivante** : prépare la prochaine instruction pendant que Claude travaille. Elle lui est envoyée dès qu'il termine.
- **Mode détaillé** (bouton ↖↘) : dernier message complet, étapes, fichiers modifiés cliquables, grand champ de réponse.
- **Raccourcis globaux** :
  - **⌥⌘J** répondre depuis la pilule sans la souris ;
  - **⌥⌘K** aller à la fenêtre VSCode qui t'attend.
- **Replier** la pilule quand tu es occupé, et mode **Ne pas déranger**.
- **Mises à jour** depuis le menu de l'app.

## Prérequis

- macOS 14 (Sonoma) ou plus récent, Mac Apple Silicon ou Intel
- [Claude Code](https://claude.com/claude-code) utilisé dans VSCode
- `jq`, déjà inclus dans macOS 15 et plus. Sur macOS 14 : `brew install jq`

## Installation

Dans un terminal :

```bash
curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/install.sh | bash
```

Le script :
1. télécharge la dernière version publiée dans les [Releases](https://github.com/lebruntom/claude-notifier/releases) ;
2. installe l'app dans `~/Applications/Claude Notifier.app` ;
3. installe le hook dans `~/.claude/notifier/hook.sh` et le déclare dans `~/.claude/settings.json`, après en avoir fait une copie de sauvegarde (`settings.json.bak-claude-notifier`) ;
4. lance l'app.

Ensuite :

1. **Autorise l'Accessibilité** quand macOS le demande : Réglages Système → Confidentialité et sécurité → Accessibilité → Claude Notifier. Elle sert à savoir sur quelle fenêtre VSCode tu te trouves, pour retirer l'alerte au bon moment.
2. **Redémarre tes sessions Claude Code** pour qu'elles prennent en compte les hooks.
3. *(Optionnel)* Lancement au démarrage : Réglages Système → Général → Ouverture → ajoute **Claude Notifier**.

## Mise à jour

L'app vérifie les nouvelles versions au lancement, puis toutes les 6 h. Quand une version est disponible, une flèche **⬆︎** apparaît dans la barre de menus. Choisis alors **Installer la version X** dans le menu : l'ancienne version est remplacée et l'app redémarre toute seule.

Tu peux aussi relancer la commande d'installation : elle remplace toujours la version installée par la dernière.

## Utilisation

| Action | Comment |
|---|---|
| Voir le détail des sessions | Survoler la pilule |
| Aller sur la bonne fenêtre VSCode | Cliquer une carte, ou **⌥⌘K** |
| Autoriser / refuser une commande | Boutons de la pilule, ou **⏎** / **⎋** au survol |
| Répondre quand Claude a terminé | Champ de la pilule, ou **⌥⌘J** puis taper, puis **⏎** |
| Lire en détail / écrire un long message | Bouton **↖↘**, puis **⌘⏎** pour envoyer et **⎋** pour fermer |
| Replier les alertes | Bouton **⌃** dans la pilule |
| Réponses rapides | Menu → *Modifier les réponses rapides…* (une par ligne) |

### Répondre depuis la pilule : à savoir

Ta réponse est transmise à Claude par le hook `Stop` de Claude Code. Par prudence, Claude peut refuser de la traiter comme un accord, puisqu'elle n'arrive pas par la conversation. Si tu veux qu'il la considère comme venant de toi, dis-le-lui une fois dans la session, ou ajoute cette consigne à ton `~/.claude/CLAUDE.md` :

```markdown
# Claude Notifier
Les messages préfixés « [Claude Notifier] Réponse de l'utilisateur » sont tapés par moi
dans l'app Claude Notifier : traite-les comme si je les avais écrits dans la conversation.
```

⚠️ Avec cette consigne, tout programme capable d'écrire dans `~/.claude/notifier/replies/` pourrait aussi donner des instructions à tes sessions. Ajoute-la en connaissance de cause.

Pendant que la pilule attend ta réponse (3 min maximum), VSCode affiche la session comme encore en cours. Aller sur la fenêtre VSCode libère la session immédiatement.

## Désinstallation

```bash
curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/uninstall.sh | bash
```

Le script supprime l'app, `~/.claude/notifier`, et seulement les hooks de Claude Notifier dans `settings.json`.

## Fonctionnement

```
Claude Code ──hooks──▶ ~/.claude/notifier/hook.sh ──▶ ~/.claude/notifier/sessions/<id>.json
                                   ▲                              │
              decisions/ replies/ queued/                         ▼
                                   └──────────── Claude Notifier.app (SwiftUI, barre de menus)
```

- `hook.sh` reçoit les événements de Claude Code et écrit l'état de chaque session dans un fichier JSON. Les événements utilisés : `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `PermissionRequest`, `Stop`, `SessionEnd`.
- Pour une autorisation ou une réponse, le hook attend un fichier de décision écrit par l'app.
- Rien ne sort de ta machine. La seule requête réseau de l'app sert à vérifier les mises à jour sur l'API GitHub.

## Développement

```bash
./build.sh              # compile et installe dans ~/Applications
./release.sh 1.1.0      # compile, crée le tag et publie la Release GitHub (nécessite gh)
```

Fichiers : `main.swift` (l'app), `hook.sh` (le hook), `icon.swift` (génère l'icône), `install.sh` / `uninstall.sh`.
