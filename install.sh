#!/bin/bash
# Claude Notifier — installation / mise à jour
#   curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/install.sh | bash
set -euo pipefail
REPO="lebruntom/claude-notifier"
APP_DIR="$HOME/Applications"; APP="$APP_DIR/Claude Notifier.app"
N="$HOME/.claude/notifier"; HOOK="$N/hook.sh"; SETTINGS="$HOME/.claude/settings.json"

if ! command -v jq >/dev/null; then
  if command -v brew >/dev/null; then echo "→ Installation de jq (requis)…"; brew install jq >/dev/null
  else echo "✗ jq est requis. Mets macOS à jour (15+) ou installe Homebrew (https://brew.sh) puis relance."; exit 1; fi
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
echo "→ Recherche de la dernière version…"
URL=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
      | jq -r '.assets[] | select(.name | endswith(".zip")) | .browser_download_url' | head -1)
[ -n "$URL" ] || { echo "✗ Aucune version publiée trouvée."; exit 1; }
echo "→ Téléchargement : $URL"
curl -fsSL "$URL" -o "$TMP/app.zip"
ditto -x -k "$TMP/app.zip" "$TMP"

echo "→ Installation dans $APP_DIR"
pkill -x ClaudeNotifier 2>/dev/null || true
mkdir -p "$APP_DIR"; rm -rf "$APP"; ditto "$TMP/Claude Notifier.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo "→ Installation du hook Claude Code"
mkdir -p "$N"; cp "$APP/Contents/Resources/hook.sh" "$HOOK.new"; chmod +x "$HOOK.new"; mv -f "$HOOK.new" "$HOOK"  # atomic: running hooks keep the old file
mkdir -p "$(dirname "$SETTINGS")"; [ -s "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak-claude-notifier"
jq --arg h "$HOOK" '
  def strip: map(.hooks |= map(select((.command // "") | test("notifier/hook\\.sh$") | not)))
             | map(select(.hooks | length > 0));
  .hooks = ((.hooks // {}) | with_entries(.value |= strip))
  | reduce (["UserPromptSubmit",5],["PreToolUse",5],["PostToolUse",5],["Notification",5],
            ["PermissionRequest",600],["Stop",200],["SessionEnd",5]) as [$e,$t] (.;
      .hooks[$e] = ((.hooks[$e] // []) + [{"matcher":"*","hooks":[{"type":"command","command":$h,"timeout":$t}]}]))
' "$SETTINGS.bak-claude-notifier" > "$SETTINGS"

FIRST_INSTALL=1; [ -f "$N/.installed" ] && FIRST_INSTALL=0; touch "$N/.installed"
open "$APP"
V=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
echo ""
echo "✓ Claude Notifier $V est installé et lancé (icône ✳︎ dans la barre de menus)."
if [ "$FIRST_INSTALL" = 1 ]; then
  sleep 2
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
  echo ""
  echo "Deux dernières choses :"
  echo "  1. Dans la fenêtre Réglages qui vient de s'ouvrir, active « Claude Notifier »."
  echo "  2. Ferme et rouvre tes conversations Claude Code dans VSCode."
fi
