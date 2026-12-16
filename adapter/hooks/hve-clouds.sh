# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
# Shared by the port's hooks; sourced, not run. Expects $input (the hook event) and $here.

# json_str <key>: first string value of <key> in $input, unescaped.
json_str() {
  local raw
  raw="$(printf '%s' "$input" | tr '\n' ' ' |
    grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1)" || true
  [ -n "$raw" ] || return 0
  raw="${raw#*:}"; raw="${raw#"${raw%%[![:space:]]*}"}"; raw="${raw#\"}"; raw="${raw%\"}"
  raw="${raw//\\\\/$'\x01'}"; raw="${raw//\\\"/\"}"; raw="${raw//\\\//\/}"
  printf '%s' "${raw//$'\x01'/\\}"
}

# clouds_present <project>: true when any cloud descriptor folder holds a .json file.
clouds_present() {
  local d f
  for d in "$here/../clouds" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hve-squad/clouds" "${1:-.}/.claude/hve-squad/clouds"; do
    for f in "$d"/*.json; do [ -f "$f" ] && return 0; done
  done
  return 1
}
