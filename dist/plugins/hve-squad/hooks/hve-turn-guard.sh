#!/usr/bin/env bash
# Makes the coordinator finish every squad turn mechanically, as
# skills/squad/references/coordinator-runtime.md (section 5) requires:
# write the handoff from a payload file, then prove it with
# Test-SquadTurnCompletion.ps1 against that same file.
#
#   PreToolUse  Bash  Write-SquadHandoff.ps1 without -PayloadPath
#                     -> deny: the inline form leaves no proof file
#   PostToolUse Bash  Write-SquadHandoff.ps1 -PayloadPath <file>
#                     -> remember the turn as owed; context note with the
#                        exact completion command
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
cmd="$(json_str command)"

case "$event" in
  PreToolUse)
    case "$cmd" in *Write-SquadHandoff.ps1*) ;; *) exit 0 ;; esac
    case "$cmd" in *-PayloadPath*) exit 0 ;; esac
    reason="Write the handoff from a payload file, not with inline parameters: save the writer payload (runId, historyRecords, stateAdvance.activeRoles, usage) as JSON, run squad-ps Write-SquadHandoff.ps1 -SquadRoot <root> -PayloadPath <file> -Quiet, then prove the turn with squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot <repo> -SquadRoot <root> -ProofPath <same file> -ExpectedTurn <receipt turn> (coordinator-runtime.md, section 5)."
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(esc "$reason")"
    ;;
  PostToolUse)
    # One command can both write a handoff and prove it (a && b); handle both.
    case "$cmd" in
      *Write-SquadHandoff.ps1*-PayloadPath*)
        file="$(param_value PayloadPath "$cmd")"
        root="$(param_value SquadRoot "$cmd")"
        repo="$(json_str cwd)"
        [ -n "$repo" ] && repo="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$repo")"
        turn="$(printf '%s' "$input" | grep -oE 'turn\\?"[[:space:]]*:[[:space:]]*[0-9]+' | head -1 | grep -oE '[0-9]+$')"
        if [ -n "$file" ]; then
          printf '%s\t%s\t%s\t%s\n' "$file" "${turn:-?}" "${root:-.copilot-tracking/squad}" "${repo:-<repo>}" >> "$owed"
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
    printf '{"decision":"block","reason":"%s"}\n' "$(esc "$reason")"
    ;;
esac
exit 0
