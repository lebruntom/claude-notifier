#!/bin/bash
# Publie une nouvelle version : ./release.sh 1.1.0
set -euo pipefail; cd "$(dirname "$0")"
V="${1:?usage : ./release.sh <version>  (ex. 1.1.0)}"
[ -z "$(git status --porcelain -- . ':!VERSION')" ] || { echo "✗ Commit tes changements avant de publier."; exit 1; }
echo "$V" > VERSION
rm -rf dist; OUT="$PWD/dist" ./build.sh
ditto -c -k --keepParent "dist/Claude Notifier.app" "dist/ClaudeNotifier-$V.zip"
git add VERSION && git commit -m "release: v$V" && git tag "v$V"
git push && git push origin "v$V"
gh release create "v$V" "dist/ClaudeNotifier-$V.zip" --title "Claude Notifier $V" --generate-notes
echo "✓ v$V publiée. Les utilisateurs la verront dans le menu « Mettre à jour »."
