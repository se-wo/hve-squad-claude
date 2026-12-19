#!/usr/bin/env bash
# Makes the coordinator finish every squad turn mechanically, as
# skills/squad/references/coordinator-runtime.md (section 5) requires:
# write the handoff from a payload file, then prove it with
# Test-SquadTurnCompletion.ps1 against that same file.
#
#   PreToolUse  Bash  Write-SquadHandoff.ps1 without -PayloadPath
#                     -> deny: the inline form leaves no proof file
#   PreToolUse  Bash  deleting the payload file of an unproven turn
#                     -> deny: the proof needs that file
#   PostToolUse Agent a squad stage (roster agent in team.md, not the Scribe) returned
#                     -> its handoff is owed before the next stage
#   PreToolUse  Agent another squad stage while a returned stage has no
#                     handoff -> deny (at most twice). Write-SquadHandoff.ps1
#                     credits only deliverables written after the previous
#                     handoff, so a handoff written after the next dispatch is
#                     refused. Interactive: one handoff per wave, covering
#                     every returned unit. Autopilot allows one record per
#                     handoff, so a second stage is also held while one is
#                     still running: stages run one at a time there.
#                     Re-dispatching a returned stage and the cold Scribe
#                     path stay allowed.
#   PostToolUse Bash  Write-SquadHandoff.ps1 -PayloadPath <file> whose
#                     receipt says "written" -> remember the turn as owed;
#                     context note with the exact completion command.
#                     A refused handoff leaves nothing owed.
#   PostToolUse Bash  Test-SquadTurnCompletion.ps1 -ProofPath <file> with
#                     "verified": true in its output -> the turn is proven
#                     (also when chained after the handoff in one command)
#   Stop, SubagentStop with an unproven turn
#                     -> block, naming the command (at most twice per turn,
#                        so a hook problem can never trap the session)
#
# State lives per session and agent context under $TMPDIR/hve-squad-turns/.
# Any internal failure produces no output.
set -uo pipefail
input="$(cat)"

json_str() {
  local raw
  raw="$(printf '%s' "$input" | tr '\n' ' ' |
    grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1)" || true
  [ -n "$raw" ] || return 0
  raw="${raw#*:}"; raw="${raw#"${raw%%[![:space:]]*}"}"; raw="${raw#\"}"; raw="${raw%\"}"
  raw="${raw//\\\\/$'\x01'}"; raw="${raw//\\\"/\"}"; raw="${raw//\\\//\/}"
  printf '%s' "${raw//$'\x01'/\\}"
}
esc() { local r="${1//\\/\\\\}"; r="${r//\"/\\\"}"; printf '%s' "${r//$'\n'/\\n}"; }
# Value of a PowerShell parameter in a command line, quotes removed.
param_value() {
  printf '%s' "$2" | grep -oE -- "-$1[[:space:]]+(\"[^\"]+\"|'[^']+'|[^[:space:];&|]+)" | head -1 |
    sed -E "s/^-$1[[:space:]]+//; s/^[\"']//; s/[\"']\$//"
}

event="$(json_str hook_event_name)"
session="$(json_str session_id | tr -cd 'A-Za-z0-9_-')"
agent="$(json_str agent_id | tr -cd 'A-Za-z0-9_-')"
[ -n "$session" ] || exit 0
state="${TMPDIR:-/tmp}/hve-squad-turns/$session"
mkdir -p "$state" 2>/dev/null || exit 0
owed="$state/${agent:-main}.owed"; blocks="$state/${agent:-main}.blocks"
returned="$state/${agent:-main}.returned"; held="$state/${agent:-main}.held"
inflight="$state/${agent:-main}.inflight"
cmd="$(json_str command)"
tool="$(json_str tool_name)"
cwd="$(json_str cwd)"
# A squad stage: a roster agent of this plugin (team.md, primary or alternate), dispatched
# by the coordinator's own context. Not the Scribe, which takes the cold path, and not
# lane workers outside the roster.
stage="$(json_str subagent_type)"
case "$stage" in hve-squad:squad-scribe) stage="" ;; hve-squad:*) ;; *) stage="" ;; esac
[ -z "$agent" ] || stage=""
if [ -n "$stage" ]; then
  top="$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null || printf '%s' "${cwd:-.}")"
  team="$top/.copilot-tracking/squad/team.md"
  autopilot=""
  grep -qE '"mode"[[:space:]]*:[[:space:]]*"autopilot"' "$top/.copilot-tracking/squad/state.json" 2>/dev/null && autopilot=1
  if [ -f "$team" ]; then
    awk -F'|' '/^\|/ && $4 !~ /Agent Name|---/ { print $4 "," $5 }' "$team" | tr ',' '\n' |
      sed -E 's/^[[:space:]]+|[[:space:]]+$//g; s/[[:space:]]+/-/g' | tr 'A-Z' 'a-z' |
      grep -qxF "${stage#hve-squad:}" || stage=""
  else stage=""; fi
fi
# Absolute form of a path the command gave relative to the working folder.
abs_path() { case "$1" in /*|[A-Za-z]:[\\/]*) printf '%s' "$1" ;; *) printf '%s/%s' "${cwd:-.}" "$1" ;; esac; }

case "$event" in
  PreToolUse)
    if [ "$tool" = Agent ] || [ "$tool" = Task ]; then
      # The cold Scribe path takes over a refused handoff: nothing is held any more.
      case "$(json_str subagent_type)" in hve-squad:squad-scribe) rm -f "$returned" "$held" "$inflight"; exit 0 ;; esac
      [ -n "$stage" ] || exit 0
      why=""
      if [ -s "$returned" ] && ! grep -qxF "$stage" "$returned"; then
        list="$(paste -sd, "$returned" | sed 's/,/, /g')"
        if [ -n "$autopilot" ]; then
          how="Autopilot records one handoff per stage (one historyRecords entry each), so write and prove each returned stage's handoff in turn."
        else
          how="Write one payload whose historyRecords cover every unit of the wave that returned, with payload.since set to when the wave started if they ran in parallel; one handoff per parallel unit is refused."
        fi
        why="Squad stage(s) $list returned, but no handoff was written for them. Write the handoff and prove it before you dispatch $stage (coordinator-runtime.md, sections 4 and 5). Write-SquadHandoff.ps1 credits only deliverables written after the previous handoff, so a handoff written after the next dispatch is refused. $how If a stage failed without a deliverable, re-dispatch it or report the failure."
      elif [ -n "$autopilot" ] && [ -s "$inflight" ] && ! grep -qxF "$stage" "$inflight"; then
        why="Autopilot: $(paste -sd, "$inflight" | sed 's/,/, /g') is still running. Autopilot records one handoff per stage, and Write-SquadHandoff.ps1 credits only deliverables written after the previous handoff, so a parallel stage's handoff would be refused. Dispatch $stage after that stage returned and its handoff is written and proven."
      fi
      if [ -z "$why" ]; then
        grep -qxF "$stage" "$inflight" 2>/dev/null || echo "$stage" >> "$inflight"
        exit 0
      fi
      n="$(cat "$held" 2>/dev/null || echo 0)"
      if [ "$n" -ge 2 ]; then rm -f "$returned" "$held" "$inflight"; exit 0; fi
      echo $((n + 1)) > "$held"
      printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(esc "$why")"
      exit 0
    fi
    # Deleting the payload of an unproven turn makes the proof impossible.
    if [ -s "$owed" ] && printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:](])(rm|del|unlink|Remove-Item|ri)([[:space:]]|$)'; then
      while IFS=$'\t' read -r f t _; do
        b="$(basename "$f")"
        case "$cmd" in *"$b"*)
          reason="$f is the proof file of unproven turn $t. Prove the turn first (squad-ps Test-SquadTurnCompletion.ps1 ... -ProofPath $f -ExpectedTurn $t), then delete it."
          printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(esc "$reason")"
          exit 0 ;;
        esac
      done < "$owed"
    fi
    case "$cmd" in *Write-SquadHandoff.ps1*) ;; *) exit 0 ;; esac
    case "$cmd" in *-PayloadPath*) exit 0 ;; esac
    reason="Write the handoff from a payload file, not with inline parameters: save the writer payload (runId, historyRecords, stateAdvance.activeRoles, usage) as JSON, run squad-ps Write-SquadHandoff.ps1 -SquadRoot <root> -PayloadPath <file> -Quiet, then prove the turn with squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot <repo> -SquadRoot <root> -ProofPath <same file> -ExpectedTurn <receipt turn> (coordinator-runtime.md, section 5)."
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(esc "$reason")"
    ;;
  PostToolUse)
    if [ "$tool" = Agent ] || [ "$tool" = Task ]; then
      # A background dispatch has not returned yet; only a finished stage owes a handoff.
      printf '%s' "$input" | grep -qE 'run_in_background\\?"[[:space:]]*:[[:space:]]*true' && exit 0
      [ -n "$stage" ] || exit 0
      if [ -f "$inflight" ]; then grep -vxF "$stage" "$inflight" > "$inflight.tmp"; mv "$inflight.tmp" "$inflight"; fi
      grep -qxF "$stage" "$returned" 2>/dev/null || echo "$stage" >> "$returned"
      exit 0
    fi
    # One command can both write a handoff and prove it (a && b); handle both.
    case "$cmd" in
      *Write-SquadHandoff.ps1*-PayloadPath*)
        # Only a handoff the writer accepted opens a turn; a refused one leaves nothing to prove.
        printf '%s' "$input" | grep -qE 'status\\?"[[:space:]]*:[[:space:]]*\\?"written' || exit 0
        rm -f "$returned" "$held"
        file="$(param_value PayloadPath "$cmd")"
        root="$(param_value SquadRoot "$cmd")"
        repo="$(json_str cwd)"
        [ -n "$repo" ] && repo="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$repo")"
        turn="$(printf '%s' "$input" | grep -oE 'turn\\?"[[:space:]]*:[[:space:]]*[0-9]+' | head -1 | grep -oE '[0-9]+$')"
        if [ -n "$file" ]; then
          printf '%s\t%s\t%s\t%s\t%s\n' "$file" "${turn:-?}" "${root:-.copilot-tracking/squad}" "${repo:-<repo>}" "$(abs_path "$file")" >> "$owed"
          case "$cmd" in *Test-SquadTurnCompletion.ps1*) ;; *)
            note="Turn ${turn:-?} is not complete until it is proven. Run now: squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot ${repo:-<repo>} -SquadRoot ${root:-<root>} -ProofPath $file -ExpectedTurn ${turn:-<receipt turn>}"
            printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$(esc "$note")" ;;
          esac
        fi
        ;;
    esac
    case "$cmd" in
      *Test-SquadTurnCompletion.ps1*-ProofPath*)
        # A turn counts as proven only when the proof says so: a chained
        # command can succeed while the proof inside it failed.
        printf '%s' "$input" | grep -qE 'verified\\?"[[:space:]]*:[[:space:]]*true' || exit 0
        file="$(param_value ProofPath "$cmd")"; [ -n "$file" ] && [ -f "$owed" ] || exit 0
        base="$(basename "$file")"
        awk -F'\t' -v b="$base" '{ n = split($1, p, "/"); if (p[n] != b) print }' "$owed" > "$owed.tmp" && mv "$owed.tmp" "$owed"
        [ -s "$owed" ] || rm -f "$owed" "$blocks"
        ;;
    esac
    ;;
  Stop|SubagentStop)
    [ -s "$owed" ] || exit 0
    n="$(cat "$blocks" 2>/dev/null || echo 0)"
    if [ "$n" -ge 2 ]; then rm -f "$owed" "$blocks"; exit 0; fi
    echo $((n + 1)) > "$blocks"
    list="$(awk -F'\t' '{ printf "squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot %s -SquadRoot %s -ProofPath %s -ExpectedTurn %s; ", ($4 == "" ? "<repo>" : $4), $3, $1, $2 }' "$owed")"
    reason="A squad handoff was written but its turn is not proven yet. Run before finishing: $list Report a failure instead of finishing as complete."
    gone="$(awk -F'\t' '$5 != "" { print $5 "\t" $1 "\t" $2 }' "$owed" | while IFS=$'\t' read -r a f t; do [ -e "$a" ] || printf '%s (turn %s), ' "$f" "$t"; done)"
    gone="${gone%, }"
    [ -z "$gone" ] || reason="$reason The proof file $gone no longer exists: rewrite it with exactly the payload that handoff used, or report that turn as unproven."
    printf '{"decision":"block","reason":"%s"}\n' "$(esc "$reason")"
    ;;
esac
exit 0
