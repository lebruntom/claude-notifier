#!/bin/bash
# Claude Notifier — désinstallation
set -euo pipefail
SETTINGS="$HOME/.claude/settings.json"
pkill -x ClaudeNotifier 2>/dev/null || true
rm -rf "$HOME/Applications/Claude Notifier.app" "$HOME/.claude/notifier"
if [ -f "$SETTINGS" ] && command -v jq >/dev/null; then
  cp "$SETTINGS" "$SETTINGS.bak-claude-notifier"
  jq 'if .hooks then .hooks |= with_entries(.value |= (map(.hooks |= map(select((.command // "") | test("notifier/hook\\.sh$") | not))) | map(select(.hooks | length > 0)))) else . end' \
    "$SETTINGS.bak-claude-notifier" > "$SETTINGS"
fi
echo "✓ Claude Notifier désinstallé (hooks retirés de $SETTINGS)."
