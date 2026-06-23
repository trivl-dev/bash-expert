#!/usr/bin/env bash
#
# run_lint.sh — Run bash -n, shellcheck, and shfmt on shell scripts.
# Outputs a JSON findings report alongside the human-readable summary.
#
# Usage:
#   run_lint.sh <file-or-dir> [<file-or-dir>...]
#   run_lint.sh --severity=warning file.sh
#   run_lint.sh --json file.sh   # JSON only, no human output
#
# Output files:
#   /tmp/lint-<basename>-<pid>.json   machine-readable findings
#   stdout                            human-readable summary
#
# Exit codes:
#   0  no findings (or only info-level)
#   1  findings detected
#   2  usage error

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

readonly SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# -- Defaults -----------------------------------------------------------------
SEVERITY="style"          # shellcheck --severity: error, warning, info, style
JSON_ONLY=0
OUTPUT_DIR="${TMPDIR:-/tmp}"

# -- Logging helpers ---------------------------------------------------------
log()  { (( JSON_ONLY )) || printf '[INFO]    %s\n' "$*" >&2; }
warn() { (( JSON_ONLY )) || printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 2; }

# -- Usage -------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options] <file-or-dir>...

Run bash -n, shellcheck, and shfmt on shell scripts.

Options:
  -h, --help              Show this help and exit
  -s, --severity LEVEL    shellcheck severity: error|warning|info|style (default: style)
  -j, --json              Output JSON only (no human-readable summary)
  -o, --output-dir DIR    Where to write JSON findings (default: /tmp)

Examples:
  ${SCRIPT_NAME} script.sh
  ${SCRIPT_NAME} --severity=warning scripts/
  ${SCRIPT_NAME} --json . > findings.json
EOF
}

# -- Parse args --------------------------------------------------------------
files=()
while (( $# )); do
  case "$1" in
    -h|--help)    usage; exit 0 ;;
    -s|--severity) shift; SEVERITY="${1:-style}" ;;
    --severity=*) SEVERITY="${1#*=}" ;;
    -j|--json)    JSON_ONLY=1 ;;
    -o|--output-dir) shift; OUTPUT_DIR="${1:-/tmp}" ;;
    --output-dir=*) OUTPUT_DIR="${1#*=}" ;;
    --)           shift; while (( $# )); do files+=("$1"); shift; done; break ;;
    -*)           err "Unknown option: $1"; usage; exit 2 ;;
    *)            files+=("$1") ;;
  esac
  shift || true
done

(( ${#files[@]} )) || { usage; exit 2; }

case "$SEVERITY" in
  error|warning|info|style) ;;
  *) die "Invalid severity: $SEVERITY (must be error|warning|info|style)" ;;
esac

# -- Collect script paths ----------------------------------------------------
collect_scripts() {
  local input
  for input in "$@"; do
    if [[ -d "$input" ]]; then
      # Find .sh, .bash files, plus files with bash shebang
      while IFS= read -r -d '' f; do
        scripts+=("$f")
      done < <(find "$input" \( -name '*.sh' -o -name '*.bash' \) -type f -print0 2>/dev/null || true)
      # Also find files with bash shebang but no extension
      while IFS= read -r -d '' f; do
        [[ "$f" == *.sh || "$f" == *.bash ]] && continue
        scripts+=("$f")
      done < <(find "$input" -type f -print0 2>/dev/null | while IFS= read -r -d '' f; do
        head -c 20 "$f" 2>/dev/null | grep -qE '^#! */usr/bin/(env )?bash' && printf '%s\0' "$f"
      done)
    elif [[ -f "$input" ]]; then
      scripts+=("$input")
    else
      warn "Not a file or directory: $input"
    fi
  done
}

scripts=()
collect_scripts "${files[@]}"

if ! (( ${#scripts[@]} )); then
  log "No shell scripts found."
  printf '{"summary":{"total_files":0,"findings":[]}}\n'
  exit 0
fi

log "Linting ${#scripts[@]} script(s) with severity=${SEVERITY}"

# -- Check tool availability -------------------------------------------------
have_shellcheck=0
have_shfmt=0
have_bash=1   # we're running in bash, so yes

command -v python3 >/dev/null 2>&1 || die "python3 not installed. Required for JSON parsing."

command -v shellcheck >/dev/null 2>&1 && have_shellcheck=1
command -v shfmt >/dev/null 2>&1 && have_shfmt=1

(( have_shellcheck )) || warn "shellcheck not installed — skipping static analysis"
(( have_shfmt ))      || warn "shfmt not installed — skipping format check"

# -- JSON output helpers -----------------------------------------------------
json_escape() {
  # Escape a string for JSON: backslash, quote, control chars
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

# -- Per-script checks -------------------------------------------------------
total_findings=0

check_script() {
  local script="$1"
  local basename
  basename="$(basename "$script")"
  local script_findings=0

  (( JSON_ONLY )) || printf '\n=== %s ===\n' "$script"

  # 1. bash -n (syntax check)
  local syntax_err
  if ! syntax_err="$(bash -n "$script" 2>&1)"; then
    script_findings=$(( script_findings + 1 ))
    total_findings=$(( total_findings + 1 ))
    
    printf '{"file":"%s","line":0,"tool":"bash -n","code":"SYNTAX","severity":"critical","message":"%s","fix":"Fix syntax error"},\n' \
      "$(json_escape "$script")" "$(json_escape "$syntax_err")" >> "${OUTPUT_FILE}.tmp"
      
    if ! (( JSON_ONLY )); then
      printf '%s\n' "$syntax_err" | head -20
    fi
  fi

  # 2. shellcheck
  if (( have_shellcheck )); then
    local sc_output
    sc_output="$(shellcheck -P SCRIPTDIR -x --severity="$SEVERITY" --format=json "$script" 2>/dev/null || true)"
    if [[ -n "$sc_output" && "$sc_output" != "[]" ]]; then
      # Parse JSON output (array of {file, line, endLine, column, endColumn, level, code, message})
      local count
      count="$(printf '%s' "$sc_output" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    # Handle both array form and {"comments":[...]} form
    if isinstance(data, dict) and "comments" in data:
        data = data["comments"]
    if isinstance(data, list):
        print(len(data))
    else:
        print(0)
except Exception:
    print(0)
' 2>/dev/null || echo 0)"

      if (( count > 0 )); then
        script_findings=$(( script_findings + count ))
        total_findings=$(( total_findings + count ))

        (( JSON_ONLY )) || printf 'shellcheck: %d finding(s)\n' "$count"

        # Append each finding to JSON
        printf '%s' "$sc_output" | python3 -c '
import json, sys
data = json.load(sys.stdin)
# Handle both array form and {"comments":[...]} form
if isinstance(data, dict) and "comments" in data:
    data = data["comments"]
for f in data:
    print(json.dumps({
        "file": f.get("file", ""),
        "line": f.get("line", 0),
        "end_line": f.get("endLine", 0),
        "column": f.get("column", 0),
        "tool": "shellcheck",
        "code": "SC" + str(f.get("code", 0)),
        "severity": f.get("level", "info"),
        "message": f.get("message", "")
    }))
' 2>/dev/null | while IFS= read -r line; do
          # Append to global json_findings via temp file
          printf '%s,\n' "$line" >> "${OUTPUT_FILE}.tmp"
        done
      else
        (( JSON_ONLY )) || printf 'shellcheck: clean\n'
      fi
    else
      (( JSON_ONLY )) || printf 'shellcheck: clean\n'
    fi
  fi

  # 3. shfmt -d (format diff)
  if (( have_shfmt )); then
    local shfmt_output
    if ! shfmt -i 2 -ci -bn -d "$script" > /dev/null 2>"${OUTPUT_FILE}.shfmt"; then
      local shfmt_msg
      shfmt_msg="$(cat "${OUTPUT_FILE}.shfmt" 2>/dev/null || true)"
      if [[ -n "$shfmt_msg" ]]; then
        # shfmt diff output — count hunks
        local hunk_count
        hunk_count="$(printf '%s' "$shfmt_msg" | grep -c '^@@' || true)"
        script_findings=$(( script_findings + hunk_count ))
        total_findings=$(( total_findings + hunk_count ))
        (( JSON_ONLY )) || printf 'shfmt: %d formatting issue(s)\n' "$hunk_count"

        printf '{"file":"%s","line":0,"tool":"shfmt","code":"FORMAT","severity":"style","message":"%s","fix":"Run: shfmt -i 2 -ci -bn -w %s"},\n' \
          "$(json_escape "$script")" "$(json_escape "$(printf '%s' "$shfmt_msg" | head -c 500)")" "$(json_escape "$script")" \
          >> "${OUTPUT_FILE}.tmp"
      fi
    else
      (( JSON_ONLY )) || printf 'shfmt: clean\n'
    fi
    rm -f "${OUTPUT_FILE}.shfmt"
  fi

  (( JSON_ONLY )) || printf 'Total findings for %s: %d\n' "$basename" "$script_findings"
}

# -- Run checks --------------------------------------------------------------
OUTPUT_FILE="${OUTPUT_DIR}/lint-$$-findings.tmp"
: > "${OUTPUT_FILE}.tmp"

for script in "${scripts[@]}"; do
  check_script "$script"
done

# -- Write JSON output -------------------------------------------------------
# Remove trailing comma and close array
if [[ -s "${OUTPUT_FILE}.tmp" ]]; then
  # Trim trailing comma+newline
  sed -i '$ s/,$//' "${OUTPUT_FILE}.tmp"
  json_findings="$(cat "${OUTPUT_FILE}.tmp")"
else
  json_findings=""
fi
rm -f "${OUTPUT_FILE}.tmp"

# Final JSON
first_script_name="$(basename "${scripts[0]}")"
readonly JSON_REPORT="${OUTPUT_DIR}/lint-${first_script_name%.*}-$$.json"

# Build the JSON content once, write to both file and (optionally) stdout
json_content="$(
  printf '{\n'
  printf '  "summary": {\n'
  printf '    "total_files": %d,\n' "${#scripts[@]}"
  printf '    "total_findings": %d,\n' "$total_findings"
  printf '    "severity": "%s",\n' "$SEVERITY"
  printf '    "tools": {\n'
  printf '      "bash_n": true,\n'
  if (( have_shellcheck )); then printf '      "shellcheck": true,\n'; else printf '      "shellcheck": false,\n'; fi
  if (( have_shfmt ));      then printf '      "shfmt": true\n';      else printf '      "shfmt": false\n';      fi
  printf '    }\n'
  printf '  },\n'
  printf '  "findings": [%s]\n' "$json_findings"
  printf '}\n'
)"

# Write to file (always)
printf '%s' "$json_content" > "$JSON_REPORT"

# Also print to stdout when --json mode is on
if (( JSON_ONLY )); then
  printf '%s\n' "$json_content"
fi

# -- Human summary -----------------------------------------------------------
if ! (( JSON_ONLY )); then
  printf '\n=== Summary ===\n'
  printf 'Files checked:    %d\n' "${#scripts[@]}"
  printf 'Total findings:   %d\n' "$total_findings"
  if (( have_shellcheck )); then sc_status="yes"; else sc_status="no"; fi
  if (( have_shfmt ));      then sf_status="yes"; else sf_status="no"; fi
  printf 'Tools available:  bash -n (yes), shellcheck (%s), shfmt (%s)\n' "$sc_status" "$sf_status"
  printf 'JSON report:      %s\n' "$JSON_REPORT"
fi

(( total_findings == 0 )) && exit 0 || exit 1
