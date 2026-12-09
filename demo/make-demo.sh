#!/bin/bash
# Renders demo/demo.mp4 and demo/demo.gif from the real island views (fake data, English UI).
# Usage: demo/make-demo.sh [--stills]
set -euo pipefail; cd "$(dirname "$0")"
B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
python3 - "$B/main.swift" <<'PY'
import sys
s = open('../main.swift').read()
s = s[:s.index('let app = NSApplication.shared')]          # drop app launch
s = s.replace('''      TextField("", text: s.draft(id), prompt: Text(placeholder).foregroundColor(muted))
        .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(cream)
        .tint(claudeOrange).focused($focused).onSubmit { submit() }
        .onAppear { if s.focusTarget == id { DispatchQueue.main.async { focused = true } } }
        .onChange(of: s.focusTarget) { _, v in focused = (v == id) }''',
'''      HStack(spacing: 1) {
        Text((s.drafts[id] ?? "").isEmpty ? placeholder : s.drafts[id]!).font(.system(size: 12))
          .foregroundColor((s.drafts[id] ?? "").isEmpty ? muted : cream)
        if !(s.drafts[id] ?? "").isEmpty { Rectangle().fill(claudeOrange).frame(width: 1.5, height: 14) }
        Spacer(minLength: 0)
      }''')  # ImageRenderer can't draw AppKit text fields
en = {'"Réfléchit…"':'"Thinking…"', '"en cours"':'"running"', '"à voir"':'"to review"', '"Terminé"':'"Done"',
      '"En attente"':'"Waiting"', '"Autorisation"':'"Permission"', '"Autoriser"':'"Allow"', '"Refuser"':'"Deny"',
      '"Ouvrir VSCode"':'"Open VS Code"', '"Répondre à Claude…"':'"Reply to Claude…"',
      '"Consigne suivante (envoyée à la fin)…"':'"Next instruction (sent when done)…"', '"depuis "':'"for "',
      '"il y a "':'""', 'outil\\(':'tool\\(', '"⌥⌘J répondre · ⌥⌘K aller"':'"⌥⌘J reply · ⌥⌘K jump"',
      '"Attend ta réponse"':'"Waiting for you"', '"Ensuite : \\(q)"':'"Next: \\(q)"'}
for a, b in en.items(): s = s.replace(a, b)
open(sys.argv[1], 'w').write(s + open('Targets.swift').read() + open('Demo.swift').read())
PY
swiftc -O "$B/main.swift" -o "$B/demo" 2>&1 | grep -E "error" || true
"$B/demo" "$PWD" "$@"
