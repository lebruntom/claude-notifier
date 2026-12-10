import Cocoa
import SwiftUI
import Combine
import Carbon.HIToolbox
import ApplicationServices
import ServiceManagement

// MARK: - Claude palette
let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)   // #D97757
let cream        = Color(red: 0.96, green: 0.95, blue: 0.92)
let amber        = Color(red: 0.93, green: 0.69, blue: 0.36)
let sage         = Color(red: 0.56, green: 0.72, blue: 0.51)
let rust         = Color(red: 0.80, green: 0.36, blue: 0.30)
let muted        = Color(red: 0.62, green: 0.60, blue: 0.56)
let nsOrange     = NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1)
let editorBundles: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92"]
let base = NSHomeDirectory() + "/.claude/notifier"

// MARK: - Language (English by default, French when the Mac is set to French)
let isFR: Bool = {
  if let o = ProcessInfo.processInfo.environment["CN_LANG"] { return o == "fr" }
  return (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")
}()
func L(_ en: String, _ fr: String) -> String { isFR ? fr : en }
let repo = "lebruntom/claude-notifier"
let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

// MARK: - Model
struct Todo: Decodable, Equatable, Hashable { let c: String; let s: String }
struct FileChange: Identifiable, Equatable { let path: String; let add: String; let del: String; let isNew: Bool; var id: String { path } }

struct Session: Decodable, Identifiable, Equatable {
  let id: String; let state: String; let cwd: String; let ts: Double
  var message: String?; var since: Double?; var task: String?; var activity: String?
  var thought: String?; var started: Double?; var tools: Int?
  var requestId: String?; var detail: String?; var changes: String?
  var replyId: String?; var replyUntil: Double?
  var todoDone: Int?; var todoTotal: Int?; var todos: [Todo]?
  var transcript: String?
  var project: String { (cwd as NSString).lastPathComponent }
  var alertKey: String { "\(id)|\(state)|\(Int(since ?? ts))|\(requestId ?? "")" }
  /// Still active: working now, or waiting for its own background tasks (Claude resumes by itself).
  var isWorking: Bool { state == "working" || state == "background" }
  var isBackground: Bool { state == "background" }
  var isPermission: Bool { state == "waiting" && requestId != nil }
  var canReply: Bool { state == "done" && replyId != nil && (replyUntil ?? 0) > Date().timeIntervalSince1970 }
}

final class Store: ObservableObject {
  @Published var sessions: [Session] = []
  @Published var alerts: [Session] = []
  @Published var hovering = false
  @Published var dnd = false
  @Published var drafts: [String: String] = [:]
  @Published var pinned = false
  @Published var folded = false
  @Published var peek = false
  @Published var detailID: String?
  @Published var toast: String?
  @Published var files: [String: [FileChange]] = [:]
  var onDetail: (Session?) -> Void = { _ in }
  var onOpenFile: (Session, String) -> Void = { _, _ in }
  @Published var focusTarget: String?
  @Published var bump = 0
  @Published var queued: [String: String] = [:]
  @Published var quickReplies: [String] = []
  var onReply: (Session, String) -> Void = { _, _ in }
  var onQueue: (Session, String?) -> Void = { _, _ in }
  func draft(_ id: String) -> Binding<String> { Binding(get: { self.drafts[id] ?? "" }, set: { self.drafts[id] = $0 }) }
  var notchH: CGFloat = 0, notchW: CGFloat = 0, menuBarH: CGFloat = 0
  /// Resting state: the floating mini pill.
  var mini: Bool { !hovering && detailID == nil && !peek && !pinned }
  /// Space between the top of the screen and the floating mini pill (below the menu bar).
  var miniTop: CGFloat { menuBarH + 6 }
  var onOpen: (Session) -> Void = { _ in }
  var onDecide: (Session, String) -> Void = { _, _ in }
  var working: [Session] { sessions.filter(\.isWorking) }
  var visible: Bool { !working.isEmpty || !alerts.isEmpty || toast != nil }
  var expanded: Bool { detailID != nil || hovering || (!dnd && !folded && alerts.count > 1) }
}

// MARK: - Claude spark
let rayLengths: [CGFloat] = [1, 0.72, 0.92, 0.68, 0.98, 0.75, 0.9, 0.7, 1, 0.74, 0.88, 0.7]
func sparkRays(_ r: CGRect, _ add: (CGPoint, CGPoint) -> Void) {
  let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
  for (i, l) in rayLengths.enumerated() {
    let a = CGFloat(i) / CGFloat(rayLengths.count) * .pi * 2 - .pi / 2
    add(CGPoint(x: c.x + cos(a) * R * 0.16, y: c.y + sin(a) * R * 0.16),
        CGPoint(x: c.x + cos(a) * R * l * 0.9, y: c.y + sin(a) * R * l * 0.9))
  }
}
struct Spark: Shape {
  func path(in r: CGRect) -> Path { var p = Path(); sparkRays(r) { p.move(to: $0); p.addLine(to: $1) }; return p }
}
struct SparkView: View {
  var color: Color = claudeOrange; var active: Bool; var size: CGFloat = 16
  var body: some View {
    TimelineView(.animation(minimumInterval: nil, paused: !active)) { tl in
      let t = tl.date.timeIntervalSinceReferenceDate
      Spark().stroke(color, style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round))
        .frame(width: size, height: size)
        .rotationEffect(.degrees(active ? (t * 70).truncatingRemainder(dividingBy: 360) : 0))
        .scaleEffect(active ? 1 + 0.1 * sin(t * 3.2) : 1)
    }
  }
}
func sparkImage(color: NSColor?, size: CGFloat = 16) -> NSImage {
  let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
    let p = NSBezierPath(); sparkRays(r.insetBy(dx: 1, dy: 1)) { p.move(to: $0); p.line(to: $1) }
    p.lineWidth = 1.9; p.lineCapStyle = .round; (color ?? .black).setStroke(); p.stroke(); return true }
  img.isTemplate = color == nil; return img
}

// MARK: - Views
/// Last complete sentences of a long thought, so it never starts mid-word.
func lastSentences(_ t: String, max: Int = 230) -> String {
  guard t.count > max else { return t }
  let tail = String(t.suffix(max))
  for sep in [". ", "! ", "? ", " : ", "; "] {
    if let r = tail.range(of: sep) { return String(tail[r.upperBound...]) }
  }
  if let r = tail.firstIndex(of: " ") { return "…" + tail[tail.index(after: r)...] }
  return tail
}

func ago(_ t: Double) -> String {
  let s = Int(Date().timeIntervalSince1970 - t)
  return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60) min" : "\(s / 3600) h"
}

struct PillButton: View {
  let title: String; let key: String?; let color: Color; let filled: Bool; let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Text(title).font(.system(size: 11, weight: .semibold))
        if let key { Text(key).font(.system(size: 10)).opacity(0.6) }
      }
      .padding(.horizontal, 10).padding(.vertical, 5)
      .foregroundColor(filled ? .black : color)
      .background(Capsule().fill(filled ? color : color.opacity(0.15)))
    }.buttonStyle(.plain)
  }
}

struct ComposeField: View {
  @ObservedObject var s: Store
  @FocusState private var focused: Bool
  let id: String; let placeholder: String; let color: Color; let send: (String) -> Void
  var body: some View {
    HStack(spacing: 6) {
      TextField("", text: s.draft(id), prompt: Text(placeholder).foregroundColor(muted))
        .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(cream)
        .tint(claudeOrange).focused($focused).onSubmit { submit() }
        .onAppear { if s.focusTarget == id { DispatchQueue.main.async { focused = true } } }
        .onChange(of: s.focusTarget) { _, v in focused = (v == id) }
      Button(action: submit) {
        Image(systemName: "arrow.up.circle.fill").font(.system(size: 17))
          .foregroundColor((s.drafts[id] ?? "").isEmpty ? muted : color)
      }.buttonStyle(.plain)
    }
    .padding(.horizontal, 10).padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.08)))
    .overlay(RoundedRectangle(cornerRadius: 9).stroke(color.opacity(0.35), lineWidth: 1))
  }
  func submit() {
    let t = (s.drafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    s.drafts[id] = nil; send(t)
  }
}

struct ReplyBox: View {
  @ObservedObject var s: Store; let x: Session
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        ForEach(s.quickReplies, id: \.self) { q in
          PillButton(title: q, key: nil, color: claudeOrange, filled: false) { s.onReply(x, q) }
        }
        Spacer(minLength: 0)
        TimelineView(.periodic(from: .now, by: 1)) { _ in
          let r = max(0, Int((x.replyUntil ?? 0) - Date().timeIntervalSince1970))
          Text(String(format: "%d:%02d", r / 60, r % 60)).font(.system(size: 10, design: .monospaced)).foregroundColor(muted)
        }
      }
      ComposeField(s: s, id: x.id, placeholder: L("Reply to Claude…", "Répondre à Claude…"), color: claudeOrange) { s.onReply(x, $0) }
    }.padding(.leading, 21)
  }
}

struct QueueBox: View {
  @ObservedObject var s: Store; let x: Session
  var body: some View {
    Group {
      if let q = s.queued[x.id] {
        HStack(spacing: 6) {
          Image(systemName: "text.badge.plus").foregroundColor(claudeOrange)
          Text(L("Next: \(q)", "Ensuite : \(q)")).font(.system(size: 11)).foregroundColor(cream.opacity(0.8)).lineLimit(2)
          Spacer(minLength: 0)
          Button { s.onQueue(x, nil) } label: { Image(systemName: "xmark.circle.fill").foregroundColor(muted) }.buttonStyle(.plain)
        }
      } else if s.hovering {
        ComposeField(s: s, id: "q-" + x.id, placeholder: L("Next instruction (sent when done)…", "Consigne suivante (envoyée à la fin)…"), color: claudeOrange) { s.onQueue(x, $0) }
      }
    }.padding(.leading, 21)
  }
}

struct RowView: View {
  @ObservedObject var s: Store
  let x: Session; let alert: Bool
  var color: Color { x.state == "waiting" ? amber : x.state == "done" ? sage : claudeOrange }
  var status: String {
    switch x.state {
    case "waiting": return x.message ?? L("Waiting for you", "Attend ta réponse")
    case "done": return L("Done", "Terminé") + ((x.changes ?? "").isEmpty ? "" : " · \(x.changes!)")
    default: return x.activity ?? L("Thinking…", "Réfléchit…") }
  }
  var compact: Bool { x.isWorking && !s.expanded }
  var timeText: String {
    x.isWorking ? ago(x.started ?? x.ts) + (x.tools.map { " · \($0) \(L("tool", "outil"))\($0 > 1 ? "s" : "")" } ?? "")
                : (x.state == "waiting" ? L("for ", "depuis ") + ago(x.since ?? x.ts) : (isFR ? "il y a " + ago(x.since ?? x.ts) : ago(x.since ?? x.ts) + " ago"))
  }
  var subline: String? {
    switch x.state {
    case "waiting": return x.isPermission ? nil : (x.message ?? L("Waiting for you", "Attend ta réponse"))
    case "done": return (x.changes ?? "").isEmpty ? nil : x.changes
    default: return nil }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 3 : 6) {
      HStack(spacing: 8) {
        Group {
          if x.isWorking { SparkView(color: x.isBackground ? muted : claudeOrange, active: true, size: 14) }
          else { Image(systemName: x.state == "waiting" ? "hand.raised.fill" : "checkmark.circle.fill")
                   .font(.system(size: 13)).foregroundColor(color) }
        }.frame(width: 16)
        Text(x.project).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundColor(cream)
        if x.isWorking {
          Text(x.activity ?? L("Thinking…", "Réfléchit…")).font(.system(size: 12)).foregroundColor(cream.opacity(0.7))
            .lineLimit(1).truncationMode(.tail)
        } else {
          Text(x.state == "waiting" ? (x.isPermission ? L("Permission", "Autorisation") : L("Waiting", "En attente")) : L("Done", "Terminé"))
            .font(.system(size: 10, weight: .semibold)).foregroundColor(color)
            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(color.opacity(0.18)))
        }
        Spacer(minLength: 4)
        if !compact {
          Button { s.onDetail(x) } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10, weight: .semibold))
              .foregroundColor(muted).frame(width: 20, height: 20).background(Circle().fill(Color.white.opacity(0.07)))
          }.buttonStyle(.plain).help(L("Expand to read and reply", "Agrandir pour lire et répondre"))
        }
        TimelineView(.periodic(from: .now, by: 1)) { _ in
          Text(timeText).font(.system(size: 10, design: .monospaced)).foregroundColor(muted)
        }
      }
      if x.isWorking, let t = x.todoTotal, t > 0 {
        ProgressLine(done: x.todoDone ?? 0, total: t).padding(.leading, 24)
      }
      VStack(alignment: .leading, spacing: 6) {
        if !compact, let task = x.task, !task.isEmpty {
          Text(task).font(.system(size: 11, weight: .medium)).foregroundColor(cream.opacity(0.55)).lineLimit(1)
        }
        if let sub = subline {
          Label(sub, systemImage: x.state == "done" ? "doc.text" : "bubble.left")
            .font(.system(size: 11)).foregroundColor(cream.opacity(0.8)).lineLimit(2)
        }
        if x.isPermission, let d = x.detail {
          Text(d).font(.system(size: 11, design: .monospaced)).foregroundColor(cream)
            .lineLimit(4).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
          HStack(spacing: 6) {
            PillButton(title: L("Allow", "Autoriser"), key: s.hovering ? "⏎" : nil, color: sage, filled: true) { s.onDecide(x, "allow") }
            PillButton(title: L("Deny", "Refuser"), key: s.hovering ? "⎋" : nil, color: rust, filled: false) { s.onDecide(x, "deny") }
            PillButton(title: L("Open VS Code", "Ouvrir VSCode"), key: nil, color: cream, filled: false) { s.onDecide(x, "ask"); s.onOpen(x) }
          }
        } else if let th = x.thought, !th.isEmpty {
          if x.state == "done" && s.hovering {
            ScrollView { Text(th).font(.system(size: 11)).foregroundColor(cream.opacity(0.8))
              .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
            .frame(maxHeight: 140)
          } else {
            Text(x.isWorking ? lastSentences(th) : th).font(.system(size: 11)).italic().foregroundColor(muted)
              .lineLimit(compact ? 1 : (x.state == "done" ? 3 : 2)).truncationMode(.tail)
          }
        }
        if x.canReply { ReplyBox(s: s, x: x).padding(.leading, -24) }
        if x.isWorking && !compact { QueueBox(s: s, x: x).padding(.leading, -24) }
      }.padding(.leading, 24)
    }
    .padding(.horizontal, compact ? 4 : 12).padding(.vertical, compact ? 2 : 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
      .fill(compact ? Color.clear : (alert ? color.opacity(0.13) : Color.white.opacity(0.05))))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
      .stroke(alert && !compact ? color.opacity(0.45) : .clear, lineWidth: 1))
    .contentShape(Rectangle())
    .onTapGesture { if !x.isPermission { s.onOpen(x) } }
  }
}

struct ProgressLine: View {
  let done: Int; let total: Int
  var body: some View {
    HStack(spacing: 7) {
      GeometryReader { g in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.10))
          Capsule().fill(LinearGradient(colors: [claudeOrange.opacity(0.7), claudeOrange], startPoint: .leading, endPoint: .trailing))
            .frame(width: max(4, g.size.width * CGFloat(done) / CGFloat(max(total, 1))))
        }
      }.frame(height: 3)
      Text("\(done)/\(total)").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundColor(muted)
    }
    .animation(spring, value: done)
  }
}

func md(_ t: String) -> AttributedString {
  (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t)
}

struct SectionTitle: View {
  let t: String
  var body: some View { Text(t.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundColor(muted) }
}

struct DetailView: View {
  @ObservedObject var s: Store; let x: Session
  @FocusState private var focused: Bool
  var color: Color { x.state == "waiting" ? amber : x.state == "done" ? sage : claudeOrange }
  var draftKey: String { "d-" + x.id }
  var canWrite: Bool { x.canReply || x.isWorking }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 8) {
        if x.isWorking { SparkView(color: x.isBackground ? muted : claudeOrange, active: true, size: 16) }
        else { Image(systemName: x.state == "waiting" ? "hand.raised.fill" : "checkmark.circle.fill").foregroundColor(color) }
        Text(x.project).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(cream)
        Text(x.isWorking ? (x.activity ?? L("Thinking…", "Réfléchit…")) : x.state == "waiting" ? L("Waiting", "En attente") : L("Done", "Terminé"))
          .font(.system(size: 11, weight: .semibold)).foregroundColor(color)
          .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(color.opacity(0.18))).lineLimit(1)
        Spacer()
        PillButton(title: L("Open VS Code", "Ouvrir VSCode"), key: nil, color: cream, filled: false) { s.onOpen(x) }
        Button { s.onDetail(nil) } label: {
          Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(muted)
            .frame(width: 24, height: 24).background(Circle().fill(Color.white.opacity(0.08)))
        }.buttonStyle(.plain).help(L("Close (⎋)", "Fermer (⎋)"))
      }
      if let task = x.task, !task.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          SectionTitle(t: L("Request", "Demande"))
          Text(task).font(.system(size: 12)).foregroundColor(cream.opacity(0.8)).textSelection(.enabled)
        }
      }
      if let todos = x.todos, !todos.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          HStack { SectionTitle(t: L("Steps", "Étapes")); Spacer(); ProgressLine(done: x.todoDone ?? 0, total: todos.count).frame(width: 160) }
          ForEach(todos, id: \.self) { t in
            HStack(spacing: 7) {
              Image(systemName: t.s == "completed" ? "checkmark.circle.fill" : t.s == "in_progress" ? "circle.dotted" : "circle")
                .font(.system(size: 11)).foregroundColor(t.s == "completed" ? sage : t.s == "in_progress" ? claudeOrange : muted)
              Text(t.c).font(.system(size: 12)).foregroundColor(t.s == "completed" ? muted : cream)
                .strikethrough(t.s == "completed", color: muted)
            }
          }
        }
      }
      if x.isPermission, let d = x.detail {
        VStack(alignment: .leading, spacing: 6) {
          SectionTitle(t: L("Permission request", "Demande d'autorisation"))
          ScrollView { Text(d).font(.system(size: 12, design: .monospaced)).foregroundColor(cream)
            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
            .frame(maxHeight: 160).padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
          HStack(spacing: 6) {
            PillButton(title: L("Allow", "Autoriser"), key: "⏎", color: sage, filled: true) { s.onDecide(x, "allow"); s.onDetail(nil) }
            PillButton(title: L("Deny", "Refuser"), key: nil, color: rust, filled: false) { s.onDecide(x, "deny"); s.onDetail(nil) }
          }
        }
      }
      if let th = x.thought, !th.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          SectionTitle(t: x.isWorking ? L("Current reasoning", "Réflexion en cours") : L("Last message", "Dernier message"))
          ScrollView {
            Text(md(th)).font(.system(size: 12.5)).lineSpacing(3).foregroundColor(cream.opacity(0.9))
              .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
          }
          .frame(maxHeight: 280).padding(12)
          .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
        }
      }
      if let files = s.files[x.id], !files.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          HStack { SectionTitle(t: L("Changed files", "Fichiers modifiés")); Spacer()
            if let c = x.changes, !c.isEmpty { Text(c).font(.system(size: 10, design: .monospaced)).foregroundColor(muted) } }
          ScrollView {
            VStack(spacing: 2) {
              ForEach(files) { f in
                Button { s.onOpenFile(x, f.path) } label: {
                  HStack(spacing: 8) {
                    Text(f.isNew ? "A" : "M").font(.system(size: 10, weight: .bold, design: .monospaced))
                      .foregroundColor(f.isNew ? sage : amber).frame(width: 14)
                    Text(f.path).font(.system(size: 11.5, design: .monospaced)).foregroundColor(cream)
                      .lineLimit(1).truncationMode(.head)
                    Spacer()
                    if !f.isNew {
                      Text("+\(f.add)").font(.system(size: 10.5, design: .monospaced)).foregroundColor(sage)
                      Text("−\(f.del)").font(.system(size: 10.5, design: .monospaced)).foregroundColor(rust)
                    }
                  }
                  .padding(.horizontal, 8).padding(.vertical, 4)
                  .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.03)))
                  .contentShape(Rectangle())
                }.buttonStyle(.plain).help(L("Open in VS Code", "Ouvrir dans VSCode"))
              }
            }
          }.frame(maxHeight: 150)
        }
      }
      if canWrite {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            SectionTitle(t: x.canReply ? L("Reply", "Répondre") : L("Next instruction (sent when done)", "Consigne suivante (envoyée à la fin)"))
            Spacer()
            if x.canReply {
              TimelineView(.periodic(from: .now, by: 1)) { _ in
                let r = max(0, Int((x.replyUntil ?? 0) - Date().timeIntervalSince1970))
                Text(String(format: "%d:%02d", r / 60, r % 60)).font(.system(size: 10, design: .monospaced)).foregroundColor(muted)
              }
            }
          }
          ZStack(alignment: .topLeading) {
            if (s.drafts[draftKey] ?? "").isEmpty {
              Text(x.canReply ? L("Write your reply… (⌘⏎ to send)", "Écris ta réponse… (⌘⏎ pour envoyer)") : L("What Claude should do next… (⌘⏎)", "Ce que Claude devra faire ensuite… (⌘⏎)"))
                .font(.system(size: 12.5)).foregroundColor(muted).padding(.horizontal, 5).padding(.vertical, 8)
            }
            TextEditor(text: s.draft(draftKey))
              .font(.system(size: 12.5)).foregroundColor(cream).tint(claudeOrange)
              .scrollContentBackground(.hidden).focused($focused)
          }
          .frame(height: 96).padding(6)
          .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(claudeOrange.opacity(0.4), lineWidth: 1))
          HStack(spacing: 5) {
            if x.canReply {
              ForEach(s.quickReplies, id: \.self) { q in
                PillButton(title: q, key: nil, color: claudeOrange, filled: false) { s.onReply(x, q) }
              }
            }
            Spacer()
            PillButton(title: x.canReply ? L("Send", "Envoyer") : L("Schedule", "Programmer"), key: "⌘⏎", color: claudeOrange, filled: true) { send() }
          }
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
      }
    }
    .padding(14)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.04)))
  }
  func send() {
    let t = (s.drafts[draftKey] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    s.drafts[draftKey] = nil
    if x.canReply { s.onReply(x, t) } else if x.isWorking { s.onQueue(x, t) }
    s.onDetail(nil)
  }
}

struct CountChip: View {
  let n: Int; let label: String; let color: Color
  var body: some View {
    HStack(spacing: 4) {
      Text("\(n)").font(.system(size: 11, weight: .bold, design: .rounded))
      Text(label).font(.system(size: 11, weight: .medium))
    }
    .foregroundColor(color).padding(.horizontal, 8).padding(.vertical, 3)
    .background(Capsule().fill(color.opacity(0.15)))
  }
}

/// One black shape for both states: it grows from the mini pill into the full island.
func pillShape(_ mini: Bool) -> RoundedRectangle { RoundedRectangle(cornerRadius: mini ? 15 : 22, style: .continuous) }

let islandShape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 24,
                                         bottomTrailingRadius: 24, topTrailingRadius: 0, style: .continuous)

/// Resting state: tiny and discreet — spark, status dot, counter.
struct MiniPill: View {
  @ObservedObject var s: Store
  var color: Color {
    s.alerts.first.map { $0.state == "waiting" ? amber : sage }
      ?? (s.working.allSatisfy(\.isBackground) && !s.working.isEmpty ? muted : claudeOrange)
  }
  var count: Int { s.alerts.isEmpty ? s.working.count : s.alerts.count }
  var body: some View {
    HStack(spacing: 8) {
      SparkView(color: color, active: !s.working.isEmpty, size: 15)
      Circle().fill(color).frame(width: 7, height: 7)
      Spacer(minLength: 0)
      if s.dnd { Image(systemName: "moon.fill").font(.system(size: 9)).foregroundColor(muted) }
      Text("\(count)").font(.system(size: 11, weight: .bold, design: .rounded))
        .foregroundColor(s.alerts.isEmpty ? cream.opacity(0.85) : .black)
        .frame(width: 20, height: 20)
        .background(Circle().fill(s.alerts.isEmpty ? Color.white.opacity(0.12) : color))
    }
    .padding(.horizontal, 11).frame(width: 170, height: 30)
  }
}

struct IslandView: View {
  @ObservedObject var s: Store
  var body: some View {
    ZStack(alignment: .top) {
      if s.mini { MiniPill(s: s).transition(.opacity) } else { FullIsland(s: s).transition(.opacity) }
    }
    .background(pillShape(s.mini).fill(.black))
    .overlay(pillShape(s.mini).stroke(Color.white.opacity(0.10), lineWidth: 1))
    .clipShape(pillShape(s.mini))
  }
}

struct FullIsland: View {
  @ObservedObject var s: Store
  var alertIDs: Set<String> { Set(s.alerts.map(\.id)) }
  var rows: [Session] {
    if (s.dnd || s.folded) && !s.hovering { return [] }
    let rest = s.working.filter { !alertIDs.contains($0.id) }
    if s.expanded { return s.alerts + rest }
    return [s.alerts.first ?? s.working.first].compactMap { $0 }
  }
  var headerColor: Color { s.alerts.first.map { $0.state == "waiting" ? amber : sage } ?? claudeOrange }
  var detail: Session? { s.detailID.flatMap { id in s.sessions.first { $0.id == id } } }
  var width: CGFloat { detail != nil ? 720 : s.expanded ? 520 : (rows.isEmpty ? 280 : 440) }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        SparkView(color: headerColor, active: !s.working.isEmpty, size: 15)
        if s.notchH == 0 {
          Text("Claude Code").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(cream)
        }
        if s.dnd { Image(systemName: "moon.fill").font(.system(size: 10)).foregroundColor(muted) }
        Spacer()
        if !s.alerts.isEmpty { CountChip(n: s.alerts.count, label: L("to review", "à voir"), color: headerColor) }
        if !s.working.isEmpty { CountChip(n: s.working.count, label: L("running", "en cours"), color: cream.opacity(0.75)) }
        if !s.alerts.isEmpty && s.expanded {
          Text(L("⌥⌘J reply · ⌥⌘K jump", "⌥⌘J répondre · ⌥⌘K aller")).font(.system(size: 10, design: .monospaced)).foregroundColor(muted)
        }
      }
      .frame(height: 26).padding(.top, 8)
      if let d = detail {
        DetailView(s: s, x: d).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
      } else {
        ForEach(rows) { x in
          RowView(s: s, x: x, alert: alertIDs.contains(x.id))
            .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
        }
      }
    }
    .padding(.horizontal, 14).padding(.bottom, rows.isEmpty && detail == nil ? 6 : 12)
    .frame(width: width, alignment: .leading)
  }
}

/// Fixed-size transparent canvas: only SwiftUI animates, the window never resizes.
struct RootView: View {
  @ObservedObject var s: Store
  @State private var bounce: CGFloat = 1
  var glowColor: Color { s.alerts.first.map { $0.state == "waiting" ? amber : sage } ?? claudeOrange }
  var breathing: Bool { !s.working.isEmpty || !s.alerts.isEmpty }
  var body: some View {
    VStack(spacing: 0) {
      if let t = s.toast, s.working.isEmpty && s.alerts.isEmpty {
        HStack(spacing: 8) {
          SparkView(color: sage, active: false, size: 14)
          Text(t).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(cream)
        }
        .padding(.horizontal, 16).frame(height: 30)
        .background(Capsule().fill(.black)).shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .padding(.top, s.miniTop)
        .transition(.scale(scale: 0.5, anchor: .top).combined(with: .opacity))
      } else if s.visible || s.hovering {
        IslandView(s: s)
          .background(
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !breathing)) { tl in
              let t = tl.date.timeIntervalSinceReferenceDate
              pillShape(s.mini).fill(glowColor).blur(radius: 14)
                .opacity(breathing ? (0.22 + 0.18 * sin(t * 2.1)) * (s.folded ? 0.35 : 1) : 0)
            }
          )
          .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
          .scaleEffect(bounce, anchor: .top)
          .padding(.top, s.miniTop)
          .onChange(of: s.bump) { _, _ in
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { bounce = 1.07 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
              withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { bounce = 1 } }
          }
          .transition(.scale(scale: 0.5, anchor: .top).combined(with: .opacity))
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}

// MARK: - Island panel
final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
final class FirstClickHost<V: View>: NSHostingView<V> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)

final class Island {
  let store: Store; let panel: KeyPanel; let host: FirstClickHost<RootView>; let sizer: NSHostingController<IslandView>
  let canvas = NSSize(width: 800, height: 980)
  var screen: NSScreen { NSScreen.screens.first ?? NSScreen.main! }
  init(store: Store) {
    self.store = store
    panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
    panel.appearance = NSAppearance(named: .darkAqua); panel.isOpaque = false; panel.backgroundColor = .clear
    panel.hasShadow = false; panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    host = FirstClickHost(rootView: RootView(s: store)); host.sizingOptions = []
    sizer = NSHostingController(rootView: IslandView(s: store))
    panel.contentView = host
    let sc = screen; store.notchH = sc.safeAreaInsets.top
    store.menuBarH = max(0, sc.frame.maxY - sc.visibleFrame.maxY)
    if let l = sc.auxiliaryTopLeftArea, let r = sc.auxiliaryTopRightArea { store.notchW = sc.frame.width - l.width - r.width }
    layout()
  }
  func layout() {
    let f = screen.frame
    let target = NSRect(x: f.midX - canvas.width / 2, y: f.maxY - canvas.height, width: canvas.width, height: canvas.height)
    if panel.frame != target { panel.setFrame(target, display: true) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
  /// Screen rect actually covered by the pill (clicks elsewhere pass through).
  func hitRect() -> NSRect {
    guard store.visible || store.hovering else { return .zero }
    let size = sizer.sizeThatFits(in: NSSize(width: canvas.width, height: canvas.height)), f = panel.frame
    // The pill floats below the menu bar: the empty strip above it must not catch the mouse.
    return NSRect(x: f.midX - size.width / 2, y: f.maxY - store.miniTop - size.height, width: size.width, height: size.height)
  }
}

// MARK: - Global hotkey (Carbon, no extra permission)
var hotkeyAction: (UInt32) -> Void = { _ in }
func registerHotkey() {
  var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
  InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
    var hk = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &hk)
    hotkeyAction(hk.id); return noErr }, 1, &spec, nil, nil)
  for (key, id) in [(kVK_ANSI_J, 1), (kVK_ANSI_K, 2)] {
    var ref: EventHotKeyRef?
    RegisterEventHotKey(UInt32(key), UInt32(cmdKey | optionKey), EventHotKeyID(signature: 0x434C4E54, id: UInt32(id)),
                        GetApplicationEventTarget(), 0, &ref)
  }
}

// MARK: - App
final class App: NSObject, NSApplicationDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let dir = base + "/sessions", decDir = base + "/decisions", repDir = base + "/replies", queDir = base + "/queued"
  let quickFile = base + "/quick-replies.txt"
  let store = Store(); var island: Island!
  var acked = Set<String>(), shownAt: [String: Date] = [:], reminded = Set<String>()
  var collapseWork: DispatchWorkItem?
  var updateVersion: String?, pendingAutoUpdate = false
  var lastInterruptCheck: [String: Date] = [:]
  var autoUpdate: Bool { UserDefaults.standard.bool(forKey: "autoUpdate") }
  var first = true, bag = Set<AnyCancellable>(), jumpIndex = 0, prevApp: NSRunningApplication?

  func applicationDidFinishLaunching(_ n: Notification) {
    try? (isFR ? "fr" : "en").write(toFile: base + "/lang", atomically: true, encoding: .utf8)
    for d in [dir, decDir, repDir, queDir] { try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
    _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    store.dnd = UserDefaults.standard.bool(forKey: "dnd")
    island = Island(store: store)
    store.onOpen = { [weak self] in self?.openCwd($0.cwd) }
    store.onDecide = { [weak self] in self?.decide($0, $1) }
    store.onReply = { [weak self] in self?.reply($0, $1) }
    store.onQueue = { [weak self] s, t in self?.queue(s, t) }
    store.onDetail = { [weak self] in self?.openDetail($0) }
    store.onOpenFile = { s, path in
      let p = Process(); p.launchPath = "/usr/bin/open"
      p.arguments = ["-a", "Visual Studio Code", (s.cwd as NSString).appendingPathComponent(path)]; try? p.run() }
    if !FileManager.default.fileExists(atPath: quickFile) {
      try? L("Continue\nRun the tests\nCommit\n", "Continue\nLance les tests\nFais un commit\n").write(toFile: quickFile, atomically: true, encoding: .utf8) }
    store.$hovering.dropFirst().sink { [weak self] h in DispatchQueue.main.async { self?.hoverChanged(h) } }.store(in: &bag)
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      if let self, self.store.detailID != nil {
        if Int(e.keyCode) == kVK_Escape { self.openDetail(nil); return nil }
        if Int(e.keyCode) == kVK_Return && e.modifierFlags.contains(.command) { self.sendDetail(); return nil }
        if Int(e.keyCode) == kVK_Return, !(NSApp.keyWindow?.firstResponder is NSText),
           let x = self.store.sessions.first(where: { $0.id == self.store.detailID }), x.isPermission {
          self.decide(x, "allow"); self.openDetail(nil); return nil }
        return e
      }
      let inText = NSApp.keyWindow?.firstResponder is NSText
      if Int(e.keyCode) == kVK_Escape, let self, self.store.pinned, inText || !self.store.alerts.contains(where: \.isPermission) {
        self.unpin(); return nil }
      if inText { return e }
      guard let self, self.store.hovering, let p = self.store.alerts.first(where: \.isPermission) else { return e }
      switch Int(e.keyCode) {
      case kVK_Return: self.decide(p, "allow"); self.unpin(); return nil
      case kVK_Escape: self.decide(p, "deny"); self.unpin(); return nil
      default: return e }
    }
    NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.mouseCheck() }
    NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in self?.mouseCheck(); return e }
    hotkeyAction = { [weak self] id in DispatchQueue.main.async { id == 1 ? self?.focusPill() : self?.jumpToNext() } }
    registerHotkey()
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }; tick()
    UserDefaults.standard.register(defaults: ["autoUpdate": true])
    let last = UserDefaults.standard.string(forKey: "lastVersion")
    if let last, last != appVersion { showToast(L("Updated to v\(appVersion) ✓", "Mis à jour en v\(appVersion) ✓")) }
    UserDefaults.standard.set(appVersion, forKey: "lastVersion")
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.checkUpdates() }
    // Launch at login by default (once); can be turned off from the menu.
    if !UserDefaults.standard.bool(forKey: "loginItemSet") {
      try? SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: "loginItemSet") }
    Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkUpdates() }
  }

  // Take keyboard focus only while hovering a pending permission, then give it back.
  func mouseCheck() {
    let inside = island.hitRect().insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation)
    island.panel.ignoresMouseEvents = !inside
    if store.pinned { return }
    if inside {
      collapseWork?.cancel(); collapseWork = nil
      if !store.hovering { withAnimation(spring) { store.hovering = true } }
    } else if store.hovering && collapseWork == nil {
      if island.panel.isKeyWindow && store.drafts.values.contains(where: { !$0.isEmpty }) { return }
      let w = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.collapseWork = nil
        withAnimation(spring) { self.store.hovering = false }
      }
      collapseWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }
  }

  /// ⌥⌘J: open the pill and put the cursor in the right field, without touching the mouse.
  func focusPill() {
    if store.pinned { unpin(); return }
    guard store.visible else { return }
    if let f = NSWorkspace.shared.frontmostApplication, f != NSRunningApplication.current { prevApp = f }
    store.pinned = true
    withAnimation(spring) { store.hovering = true }
    island.panel.makeKey()
    let target: String?
    if let a = store.alerts.first(where: \.canReply) { target = a.id }
    else if store.alerts.contains(where: \.isPermission) { target = nil }   // ⏎ / ⎋ handle it
    else if let w = store.working.first(where: { store.queued[$0.id] == nil }) { target = "q-" + w.id }
    else { target = nil }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.store.focusTarget = target }
  }
  // MARK: Updates (GitHub releases)
  func checkUpdates() {
    guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
    URLSession.shared.dataTask(with: url) { [weak self] d, _, _ in
      guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
            let tag = j["tag_name"] as? String else { return }
      let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
      DispatchQueue.main.async {
        guard let self else { return }
        self.updateVersion = v.compare(appVersion, options: .numeric) == .orderedDescending ? v : nil
        if self.updateVersion != nil && self.autoUpdate { self.pendingAutoUpdate = true }
        self.tick()
      }
    }.resume()
  }
  @objc func installUpdate() {
    let cmd = "curl -fsSL https://raw.githubusercontent.com/\(repo)/main/install.sh | bash > \(base)/update.log 2>&1"
    let p = Process(); p.launchPath = "/bin/bash"; p.arguments = ["-c", "nohup bash -c '\(cmd)' >/dev/null 2>&1 &"]
    try? p.run()
  }
  @objc func manualCheck() { checkUpdates() }
  @objc func toggleAutoUpdate() { UserDefaults.standard.set(!autoUpdate, forKey: "autoUpdate"); tick() }
  var peekWork: DispatchWorkItem?
  /// Briefly unfold the pill to show a new alert, then go back to the mini pill.
  func peek() {
    peekWork?.cancel()
    withAnimation(spring) { store.peek = true }
    let w = DispatchWorkItem { [weak self] in withAnimation(spring) { self?.store.peek = false } }
    peekWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
  }
  func showToast(_ t: String) {
    withAnimation(spring) { store.toast = t }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation(spring) { self.store.toast = nil } }
  }
  /// Install only when nothing is in progress on the user's side (no alert, no draft, no panel).
  func maybeAutoUpdate() {
    guard pendingAutoUpdate, store.alerts.isEmpty, !store.pinned, store.detailID == nil,
          store.drafts.values.allSatisfy({ $0.isEmpty }), store.queued.isEmpty else { return }
    pendingAutoUpdate = false
    installUpdate()
  }

  // MARK: Interrupted sessions (Claude Code fires no hook on Esc)
  func wasInterrupted(_ path: String) -> Bool {
    guard let h = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? h.close() }
    let end = (try? h.seekToEnd()) ?? 0
    try? h.seek(toOffset: end > 32768 ? end - 32768 : 0)
    guard let d = try? h.readToEnd(), let txt = String(data: d, encoding: .utf8) else { return false }
    for line in txt.split(separator: "\n").reversed() {
      let isUser = line.contains("\"type\":\"user\""), isAssistant = line.contains("\"type\":\"assistant\"")
      guard isUser || isAssistant else { continue }
      return isUser && line.contains("[Request interrupted by user")
    }
    return false
  }
  func markIdle(_ x: Session) {
    let path = "\(dir)/\(x.id).json"
    guard let d = FileManager.default.contents(atPath: path),
          var j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
    let now = Date().timeIntervalSince1970
    j["state"] = "idle"; j["activity"] = L("Interrupted", "Interrompu"); j["ts"] = now; j["since"] = now
    j.removeValue(forKey: "requestId"); j.removeValue(forKey: "replyId")
    if let out = try? JSONSerialization.data(withJSONObject: j) { try? out.write(to: URL(fileURLWithPath: path), options: .atomic) }
  }
  func checkInterrupts(_ ss: [Session]) {
    let now = Date()
    // A background task lost (e.g. VS Code reloaded) never notifies: give up after 2 h of silence.
    for x in ss where x.isBackground && now.timeIntervalSince1970 - x.ts > 7200 { markIdle(x) }
    for x in ss where (x.isWorking || x.state == "waiting") && now.timeIntervalSince1970 - x.ts > 2 {
      if let t = lastInterruptCheck[x.id], now.timeIntervalSince(t) < 2 { continue }
      lastInterruptCheck[x.id] = now
      if let tp = x.transcript, wasInterrupted(tp) { markIdle(x) }
    }
  }
  @objc func toggleLogin() {
    if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() } else { try? SMAppService.mainApp.register() }
    tick()
  }

  func openDetail(_ x: Session?) {
    guard let x else {
      withAnimation(spring) { store.detailID = nil }
      unpin(); return
    }
    if let f = NSWorkspace.shared.frontmostApplication, f != NSRunningApplication.current { prevApp = f }
    store.pinned = true
    withAnimation(spring) { store.detailID = x.id; store.hovering = true }
    island.panel.makeKey()
    loadFiles(x)
  }
  func sendDetail() {
    guard let id = store.detailID, let x = store.sessions.first(where: { $0.id == id }) else { return }
    let t = (store.drafts["d-" + id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    store.drafts["d-" + id] = nil
    if x.canReply { reply(x, t) } else if x.isWorking { queue(x, t) }
    openDetail(nil)
  }
  func git(_ cwd: String, _ args: [String]) -> String {
    let p = Process(), out = Pipe()
    p.launchPath = "/usr/bin/git"; p.arguments = ["-C", cwd] + args; p.standardOutput = out; p.standardError = Pipe()
    guard (try? p.run()) != nil else { return "" }
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(data: d, encoding: .utf8) ?? ""
  }
  func loadFiles(_ x: Session) {
    DispatchQueue.global(qos: .userInitiated).async {
      var list: [FileChange] = []
      for line in self.git(x.cwd, ["diff", "--numstat", "HEAD"]).split(separator: "\n") {
        let c = line.split(separator: "\t", maxSplits: 2).map(String.init)
        if c.count == 3 { list.append(FileChange(path: c[2], add: c[0], del: c[1], isNew: false)) }
      }
      for line in self.git(x.cwd, ["ls-files", "--others", "--exclude-standard"]).split(separator: "\n") {
        list.append(FileChange(path: String(line), add: "", del: "", isNew: true))
      }
      DispatchQueue.main.async { withAnimation(spring) { self.store.files[x.id] = list } }
    }
  }
  func unpin() {
    guard store.pinned else { return }
    if store.detailID != nil { withAnimation(spring) { store.detailID = nil } }
    store.pinned = false; store.focusTarget = nil
    giveBackFocus(); mouseCheck()
  }

  func hoverChanged(_ h: Bool) {
    if h {
      if let f = NSWorkspace.shared.frontmostApplication, f != NSRunningApplication.current { prevApp = f }
      if store.alerts.contains(where: \.isPermission) { island.panel.makeKey() }
    } else if island.panel.isKeyWindow, store.drafts.values.allSatisfy({ $0.isEmpty }) {
      island.panel.resignKey(); prevApp?.activate(); prevApp = nil
    }
  }

  func decide(_ s: Session, _ behavior: String) {
    guard let rid = s.requestId else { return }
    let json = "{\"behavior\":\"\(behavior)\"}"
    FileManager.default.createFile(atPath: "\(decDir)/\(rid).json", contents: json.data(using: .utf8))
    acked.insert(s.alertKey); tick()
  }

  func writeJSON(_ obj: [String: String], _ path: String) {
    if let d = try? JSONSerialization.data(withJSONObject: obj) { FileManager.default.createFile(atPath: path, contents: d) }
  }
  func reply(_ s: Session, _ text: String) {
    guard let rid = s.replyId else { return }
    writeJSON(["text": text], "\(repDir)/\(rid).json")
    acked.insert(s.alertKey); store.drafts[s.id] = nil; unpin(); giveBackFocus(); tick()
  }
  /// Let the session stop normally (user went to VS Code instead).
  func release(_ s: Session) {
    if s.isPermission { decide(s, "ask") }
    if s.canReply, let rid = s.replyId { writeJSON(["text": ""], "\(repDir)/\(rid).json") }
  }
  func queue(_ s: Session, _ text: String?) {
    let path = "\(queDir)/\(s.id).txt"
    if let text { try? text.write(toFile: path, atomically: true, encoding: .utf8) } else { try? FileManager.default.removeItem(atPath: path) }
    unpin(); giveBackFocus(); tick()
  }
  func giveBackFocus() {
    if island.panel.isKeyWindow { island.panel.resignKey(); prevApp?.activate() }
  }

  func jumpToNext() {
    let list = store.alerts
    guard !list.isEmpty else { return }
    let s = list[jumpIndex % list.count]; jumpIndex += 1
    release(s)   // hand control back to VS Code
    openCwd(s.cwd)
  }

  func load() -> [Session] {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
    let now = Date().timeIntervalSince1970
    return files.filter { $0.hasSuffix(".json") }.compactMap { f in
      let path = dir + "/" + f
      guard let d = FileManager.default.contents(atPath: path), let s = try? JSONDecoder().decode(Session.self, from: d) else { return nil }
      if now - s.ts > 12 * 3600 { try? FileManager.default.removeItem(atPath: path); return nil }
      return s }.sorted { $0.ts > $1.ts }
  }

  /// Title of the focused editor window, "" if an editor is frontmost but unreadable, nil otherwise.
  func focusedEditorTitle() -> String? {
    guard let app = NSWorkspace.shared.frontmostApplication, let b = app.bundleIdentifier, editorBundles.contains(b) else { return nil }
    guard AXIsProcessTrusted() else { return "" }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    var w: CFTypeRef?, t: CFTypeRef?
    guard AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &w) == .success, let win = w else { return "" }
    AXUIElementCopyAttributeValue(win as! AXUIElement, kAXTitleAttribute as CFString, &t)
    return (t as? String) ?? ""
  }

  func play(_ name: String) { if !store.dnd { NSSound(named: name)?.play() } }

  func tick() {
    checkInterrupts(load())
    let ss = load(), now = Date(), title = focusedEditorTitle()
    let attention = ss.filter { $0.state == "waiting" || $0.state == "done" }
    if first { attention.forEach { acked.insert($0.alertKey) }; first = false }
    for a in attention where !acked.contains(a.alertKey) && shownAt[a.alertKey] == nil {
      shownAt[a.alertKey] = now
      if let t = title, !t.isEmpty, t.contains(a.project) {
        // Already looking at that window: no popup, no sound; let VS Code show its own dialog.
        release(a); acked.insert(a.alertKey); continue
      }
      play(a.state == "waiting" ? "Glass" : "Hero")
      if !store.dnd { store.bump += 1; peek() }
    }
    // Dismiss once the user has actually been on the matching VS Code window
    if let t = title {
      for a in attention where !acked.contains(a.alertKey) {
        if let t0 = shownAt[a.alertKey], now.timeIntervalSince(t0) > 1.5, t.isEmpty || t.contains(a.project) {
          release(a); acked.insert(a.alertKey) }
      }
    }
    // One gentle reminder for permissions left unanswered for 5 min
    for a in attention where a.isPermission && !acked.contains(a.alertKey) && !reminded.contains(a.alertKey) {
      if let t0 = shownAt[a.alertKey], now.timeIntervalSince(t0) > 300 { reminded.insert(a.alertKey); play("Tink") }
    }
    let alerts = attention.filter { !acked.contains($0.alertKey) }
      .sorted { ($0.state == "waiting" ? 0 : 1, $0.since ?? $0.ts) < ($1.state == "waiting" ? 0 : 1, $1.since ?? $1.ts) }
    if store.alerts.map(\.id) != alerts.map(\.id) { jumpIndex = 0 }
    if alerts.isEmpty && store.folded { store.folded = false }
    if let d = store.detailID, !ss.contains(where: { $0.id == d }) { openDetail(nil) }
    withAnimation(spring) {
      if store.sessions != ss { store.sessions = ss }
      if store.alerts != alerts { store.alerts = alerts }
    }
    var q: [String: String] = [:]
    for f in (try? FileManager.default.contentsOfDirectory(atPath: queDir)) ?? [] where f.hasSuffix(".txt") {
      q[String(f.dropLast(4))] = try? String(contentsOfFile: "\(queDir)/\(f)", encoding: .utf8) }
    if store.queued != q { store.queued = q }
    let qr = ((try? String(contentsOfFile: quickFile, encoding: .utf8)) ?? "").split(separator: "\n")
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(4).map { String($0) }
    if store.quickReplies != qr { store.quickReplies = qr }
    island.layout(); mouseCheck(); maybeAutoUpdate()
    updateMenu(ss, alerts)
  }

  func updateMenu(_ ss: [Session], _ alerts: [Session]) {
    let waiting = alerts.contains { $0.state == "waiting" }, working = ss.filter(\.isWorking).count
    item.button?.image = sparkImage(color: (waiting || working > 0) ? nsOrange : nil)
    item.button?.title = updateVersion != nil && alerts.isEmpty && working == 0 ? " ⬆︎" : alerts.count > 0 ? " \(alerts.count)" : working > 0 ? " \(working)" : ""
    item.button?.imagePosition = .imageLeading
    let m = NSMenu()
    if ss.isEmpty { m.addItem(withTitle: L("No Claude Code sessions", "Aucune session Claude Code"), action: nil, keyEquivalent: "") }
    for s in ss {
      let icon = ["working": "●", "waiting": "✋", "done": "✓", "idle": "⏸", "background": "◐"][s.state] ?? "•"
      let it = NSMenuItem(title: "\(icon)  \(s.project) — \(s.isWorking ? (s.activity ?? L("Thinking…", "Réfléchit…")) : s.state == "waiting" ? L("Waiting", "En attente") : s.state == "idle" ? L("Interrupted", "Interrompu") : L("Done", "Terminé"))",
                          action: #selector(open(_:)), keyEquivalent: "")
      it.target = self; it.representedObject = s.cwd; it.toolTip = [s.cwd, s.task, s.thought].compactMap { $0 }.joined(separator: "\n"); m.addItem(it)
    }
    m.addItem(.separator())
    let j = NSMenuItem(title: L("Go to next session  ⌥⌘K", "Aller à la prochaine session  ⌥⌘K"), action: #selector(jump), keyEquivalent: ""); j.target = self; m.addItem(j)
    let r = NSMenuItem(title: L("Reply from the pill  ⌥⌘J", "Répondre depuis la pilule  ⌥⌘J"), action: #selector(focusFromMenu), keyEquivalent: ""); r.target = self; m.addItem(r)
    let d = NSMenuItem(title: L("Do Not Disturb", "Ne pas déranger"), action: #selector(toggleDnd), keyEquivalent: ""); d.target = self
    d.state = store.dnd ? .on : .off; m.addItem(d)
    let li = NSMenuItem(title: L("Launch at login", "Lancer au démarrage"), action: #selector(toggleLogin), keyEquivalent: ""); li.target = self
    li.state = SMAppService.mainApp.status == .enabled ? .on : .off; m.addItem(li)
    let qm = NSMenuItem(title: L("Edit quick replies…", "Modifier les réponses rapides…"), action: #selector(editQuick), keyEquivalent: ""); qm.target = self; m.addItem(qm)
    let c = NSMenuItem(title: L("Clear finished sessions", "Effacer les sessions terminées"), action: #selector(clear), keyEquivalent: ""); c.target = self; m.addItem(c)
    m.addItem(.separator())
    if let v = updateVersion {
      let u = NSMenuItem(title: L("⬆︎ Install version \(v)", "⬆︎ Installer la version \(v)"), action: #selector(installUpdate), keyEquivalent: ""); u.target = self; m.addItem(u)
    } else {
      let u = NSMenuItem(title: L("Check for updates (v\(appVersion))", "Rechercher les mises à jour (v\(appVersion))"), action: #selector(manualCheck), keyEquivalent: ""); u.target = self; m.addItem(u)
    }
    let au = NSMenuItem(title: L("Automatic updates", "Mises à jour automatiques"), action: #selector(toggleAutoUpdate), keyEquivalent: ""); au.target = self
    au.state = autoUpdate ? .on : .off; m.addItem(au)
    m.addItem(withTitle: L("Quit Claude Notifier", "Quitter Claude Notifier"), action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
    item.menu = m
  }
  @objc func jump() { jumpToNext() }
  @objc func focusFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.focusPill() } }
  @objc func editQuick() { NSWorkspace.shared.open(URL(fileURLWithPath: quickFile)) }
  @objc func toggleDnd() { store.dnd.toggle(); UserDefaults.standard.set(store.dnd, forKey: "dnd"); tick() }
  @objc func open(_ i: NSMenuItem) { if let c = i.representedObject as? String { openCwd(c) } }
  func openCwd(_ c: String) {
    let p = Process(); p.launchPath = "/usr/bin/open"; p.arguments = ["-a", "Visual Studio Code", c]; try? p.run() }
  @objc func clear() {
    for s in load() where s.state == "done" { try? FileManager.default.removeItem(atPath: "\(dir)/\(s.id).json") }; tick() }
}

let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let delegate = App(); app.delegate = delegate; app.run()
