#!/bin/bash
# Claude Notifier — installation / mise à jour
#   curl -fsSL https://raw.githubusercontent.com/lebruntom/claude-notifier/main/install.sh | bash
set -euo pipefail
REPO="lebruntom/claude-notifier"
APP_DIR="$HOME/Applications"; APP="$APP_DIR/Claude Notifier.app"
N="$HOME/.claude/notifier"; HOOK="$N/hook.sh"; SETTINGS="$HOME/.claude/settings.json"

command -v jq >/dev/null || { echo "✗ jq est requis (inclus dans macOS 15+, sinon : brew install jq)"; exit 1; }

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
mkdir -p "$N"; cp "$APP/Contents/Resources/hook.sh" "$HOOK"; chmod +x "$HOOK"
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

open "$APP"
V=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
echo "✓ Claude Notifier $V installé."
echo "  • Autorise l'Accessibilité quand macOS le demande."
echo "  • Redémarre tes sessions Claude Code pour activer les hooks."
