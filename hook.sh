#!/bin/bash
# Claude Notifier hook: writes per-session state to ~/.claude/notifier/sessions
# and, for PermissionRequest, waits for a decision made from the island.
N="$HOME/.claude/notifier"; DIR="$N/sessions"; DEC="$N/decisions"; REP="$N/replies"; QUE="$N/queued"
mkdir -p "$DIR" "$DEC" "$REP" "$QUE"
REPLY_WAIT=180
LG=$(cat "$N/lang" 2>/dev/null || echo en)   # written by the app: en | fr
IN=$(cat)
EVT=$(jq -r '.hook_event_name // empty' <<<"$IN")
SID=$(jq -r '.session_id // empty' <<<"$IN"); [ -z "$SID" ] && exit 0
CWD=$(jq -r '.cwd // empty' <<<"$IN")
F="$DIR/$SID.json"
[ "$EVT" = SessionEnd ] && { rm -f "$F"; exit 0; }
OLD='{}'; [ -f "$F" ] && OLD=$(cat "$F")
# Self-heal: a corrupted state file must never block the session forever.
jq -e 'type == "object"' >/dev/null 2>&1 <<<"$OLD" || OLD='{}'
# Hooks run in parallel (e.g. several agents launched at once): each process uses its own temp file.
TMP="$F.$$.tmp"

# Latest thinking / text from the transcript
TH=""
T=$(jq -r '.transcript_path // empty' <<<"$IN")
if [ -n "$T" ] && [ -f "$T" ] && [[ "$EVT" =~ ^(PreToolUse|Stop|PermissionRequest)$ ]]; then
  TH=$(tail -n 40 "$T" | jq -rs '[.[] | select(.type=="assistant") | .message.content[]?
        | select(.type=="text" or .type=="thinking") | (.text // .thinking // "") | select(length>0)]
        | last // "" | gsub("[ \\t]+";" ") | .[0:8000]' 2>/dev/null)
fi

RID=""; [ "$EVT" = PermissionRequest ] && RID=$(uuidgen)
# Background tasks still running (commands with run_in_background, async agents):
# launched IDs minus IDs that already got a <task-notification>. Claude will resume by itself.
BG=0
if [ "$EVT" = Stop ] && [ -n "$T" ] && [ -f "$T" ]; then
  LAUNCHED=$( { grep -o '"backgroundTaskId":"[^"]*"' "$T" | cut -d'"' -f4
                grep 'async_launched' "$T" | jq -r 'select(.type=="user") | .toolUseResult.agentId // empty' 2>/dev/null; } | sort -u )
  DONE=$(grep -o '<task-id>[^<]*</task-id>' "$T" | sed 's/<[^>]*>//g' | sort -u)
  NOW=$(date +%s)
  # Without a notification, only count tasks that are really still alive:
  # - commands: their .output file is still held open by a process (lost tasks have none);
  # - async agents (no output file): launched less than 2 h ago.
  for id in $(comm -23 <(printf '%s\n' "$LAUNCHED") <(printf '%s\n' "$DONE")); do
    P=$(grep -o "Output is being written to: [^ ]*/$id\.output" "$T" | head -1 | sed 's/.*to: //')
    if [ -n "$P" ]; then
      lsof -t -- "$P" >/dev/null 2>&1 && BG=$((BG + 1))
    else
      L=$(grep "\"agentId\":\"$id\"" "$T" | grep async_launched | head -1 \
          | jq -r '.timestamp // empty | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601' 2>/dev/null)
      [ -n "$L" ] && [ $((NOW - L)) -lt 7200 ] && BG=$((BG + 1))
    fi
  done
fi

# No reply window while background tasks run: a blocked hook would delay their completion notice.
RPID=""; [ "$EVT" = Stop ] && [ "$BG" -eq 0 ] && RPID=$(uuidgen)

# End-of-task change summary
CH=""
if [ "$EVT" = Stop ] && [ -n "$CWD" ] && git -C "$CWD" rev-parse --git-dir >/dev/null 2>&1; then
  FW=$([ "$LG" = fr ] && echo 'fichier(s)' || echo 'file(s)')
  CH=$(git -C "$CWD" diff --shortstat HEAD 2>/dev/null | sed -e 's/^ *//' -e "s/ files\{0,1\} changed/ $FW/" -e 's/ \([0-9]*\) insertions\{0,1\}(+)/ +\1/' -e 's/ \([0-9]*\) deletions\{0,1\}(-)/ −\1/')
  U=$(git -C "$CWD" ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
  [ "$U" != 0 ] && CH="${CH}${CH:+ · }${U} $([ "$LG" = fr ] && echo 'nouveau(x)' || echo new)"
fi

jq -c --argjson old "$OLD" --arg th "$TH" --arg rid "$RID" --arg ch "$CH" --arg rpid "$RPID" --argjson wait $REPLY_WAIT --arg tp "$T" --arg lg "$LG" --argjson bg "$BG" '
def base: (. // "") | split("/") | last;
def t($en; $fr): if $lg == "fr" then $fr else $en end;
def act: .tool_name as $t | (.tool_input // {}) as $i |
  if   $t=="Edit" or $t=="MultiEdit" then t("Editing \($i.file_path|base)"; "Modifie \($i.file_path|base)")
  elif $t=="Write"     then t("Writing \($i.file_path|base)"; "Écrit \($i.file_path|base)")
  elif $t=="Read"      then t("Reading \($i.file_path|base)"; "Lit \($i.file_path|base)")
  elif $t=="Bash"      then ($i.description // $i.command // "Terminal")
  elif $t=="Grep"      then t("Searching “\($i.pattern)”"; "Cherche « \($i.pattern) »")
  elif $t=="Glob"      then t("Finding \($i.pattern)"; "Cherche \($i.pattern)")
  elif $t=="Task" or $t=="Agent" then "Agent · \($i.description // "")"
  elif $t=="WebFetch"  then t("Reading \($i.url)"; "Lit \($i.url)")
  elif $t=="WebSearch" then t("Searching the web for “\($i.query)”"; "Recherche « \($i.query) »")
  elif $t=="TodoWrite" then t("Planning steps"; "Planifie les étapes")
  elif ($t|startswith("mcp__")) then ($t|split("__")|"\(.[2]) · \(.[1])")
  else $t end;
def detail: (.tool_input // {}) as $i |
  if $i.command then $i.command elif $i.file_path then $i.file_path elif $i.url then $i.url
  else ($i|tojson) end | .[0:600];
. as $in | $in.hook_event_name as $e | now as $now |
if $e=="Notification" and (($in.notification_type // "")=="idle_prompt" or (($in.message // "")|test("waiting for your input"))) then empty else
(if   $e=="UserPromptSubmit" or $e=="PreToolUse" or $e=="PostToolUse" then "working"
 elif $e=="Stop" then (if $bg > 0 then "background" else "done" end)
 elif $e=="Notification" or $e=="PermissionRequest" then "waiting"
 else null end) as $s |
if $s==null then empty else
  ($old + {id:$in.session_id, cwd:$in.cwd, state:$s, ts:$now})
  | .since = (if $old.state==$s then ($old.since // $now) else $now end)
  | if $s != "waiting" then del(.requestId, .detail) else . end
  | if $s != "done" then del(.replyId, .replyUntil) else . end
  | if $e=="UserPromptSubmit" then
      .task=(if (.task // "") != "" then .task else (($in.prompt // "")|gsub("\\s+";" ")|.[0:600]) end) | .started=$now | .tools=0
      | .activity=t("Thinking…"; "Réfléchit…") | .thought="" | .message="" | .changes=""
      | (if (.todoTotal // 0) > 0 and (.todoDone // 0) >= .todoTotal then del(.todoTotal, .todoDone, .todoCurrent, .todos) else . end)
    elif $e=="PreToolUse" then .activity=($in|act) | .tools=((.tools // 0)+1) | .message=""
      | if $in.tool_name=="TodoWrite" and ($in.tool_input.todos|type)=="array" then
          ($in.tool_input.todos) as $t
          | .todos=($t|map({c:(.content // ""), s:(.status // "pending")}))
          | .todoTotal=($t|length) | .todoDone=([$t[]|select(.status=="completed")]|length)
          | .todoCurrent=(([$t[]|select(.status=="in_progress")][0] // {}) | (.activeForm // .content // ""))
          | .activity=(if .todoCurrent != "" then .todoCurrent else .activity end)
        else . end
    elif $e=="PostToolUse" then .message=""
    elif $e=="Stop" and $bg > 0 then
      .activity=t("Waiting for \($bg) background task\(if $bg > 1 then "s" else "" end)";
                  "Attend \($bg) tâche\(if $bg > 1 then "s" else "" end) en arrière-plan") | .message=""
    elif $e=="Stop" then .activity=t("Done"; "Terminé") | .message="" | .changes=$ch | .replyId=$rpid | .replyUntil=($now+$wait)
    elif $e=="PermissionRequest" then .message=t("Permission: \($in|act)"; "Autorisation : \($in|act)") | .requestId=$rid | .detail=($in|detail)
    else (if .requestId then . else .message=($in.message // t("Waiting for you"; "Attend ta réponse")) end) end
  | if $th != "" then .thought=$th else . end
  | if $tp != "" then .transcript=$tp else . end
end end' <<<"$IN" > "$TMP" && [ -s "$TMP" ] && mv "$TMP" "$F"
rm -f "$TMP"

# Reply from the island at end of task: block the stop and feed the text as next instruction
reply() {
  jq --arg t "$1" --arg lg "$LG" '.state="working" | .activity=(if $lg == "fr" then "Réfléchit…" else "Thinking…" end) | .started=now | .since=now
     | .ts=now | .tools=0 | .thought="" | .changes="" | del(.replyId, .replyUntil)' "$F" > "$TMP" && mv "$TMP" "$F"
  jq -nc --arg r "$1" --arg lg "$LG" '{decision:"block", reason:((if $lg == "fr"
     then "[Claude Notifier] Réponse de l'\''utilisateur, tapée par lui dans la pilule Claude Notifier sur son Mac : "
     else "[Claude Notifier] User reply, typed by the user in the Claude Notifier pill on their Mac: " end) + $r)}'
  exit 0
}
if [ -n "$RPID" ]; then
  Q="$QUE/$SID.txt"
  if [ -s "$Q" ]; then TXT=$(cat "$Q"); rm -f "$Q"; reply "$TXT"; fi
  END=$((SECONDS + REPLY_WAIT)); RF="$REP/$RPID.json"
  while [ $SECONDS -lt $END ]; do
    if [ -f "$RF" ]; then
      TXT=$(jq -r '.text // empty' "$RF"); rm -f "$RF"
      [ -n "$TXT" ] && reply "$TXT"
      break
    fi
    [ "$(jq -r '.replyId // empty' "$F" 2>/dev/null)" != "$RPID" ] && exit 0
    sleep 0.3
  done
  jq 'del(.replyId, .replyUntil)' "$F" > "$TMP" && mv "$TMP" "$F"
  exit 0
fi

# Remote decision from the island (allow / deny / ask = fall back to VS Code dialog)
if [ -n "$RID" ]; then
  END=$((SECONDS + 590)); D="$DEC/$RID.json"
  while [ $SECONDS -lt $END ]; do
    if [ -f "$D" ]; then
      B=$(jq -r '.behavior // empty' "$D"); rm -f "$D"
      case "$B" in
        allow|deny) jq -nc --arg b "$B" '{hookSpecificOutput:{hookEventName:"PermissionRequest",
                      decision:({behavior:$b} + (if $b=="deny" then {message:"Refusé depuis Claude Notifier"} else {} end))}}';;
      esac
      exit 0
    fi
    # Answered elsewhere (state moved on) → stop waiting
    [ "$(jq -r '.requestId // empty' "$F" 2>/dev/null)" != "$RID" ] && exit 0
    sleep 0.3
  done
fi
exit 0
