#!/usr/bin/env bash
#
# review.sh — Generate a markdown review report for bash script(s).
# Combines run_lint.sh output with manual Google-style-guide checks.
#
# Usage:
#   review.sh <file-or-dir> [<file-or-dir>...] > review.md
#   review.sh --severity=warning file.sh > review.md
#
# Output: markdown report on stdout

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

readonly SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# -- Defaults -----------------------------------------------------------------
SEVERITY="style"

# -- Logging helpers ---------------------------------------------------------
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 2; }

# -- Usage -------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options] <file-or-dir>...

Generate a markdown review report for bash scripts.

Options:
  -h, --help              Show this help and exit
  -s, --severity LEVEL    shellcheck severity: error|warning|info|style (default: style)

Examples:
  ${SCRIPT_NAME} script.sh > review.md
  ${SCRIPT_NAME} scripts/ > review.md
EOF
}

# -- Parse args --------------------------------------------------------------
files=()
while (( $# )); do
  case "$1" in
    -h|--help)    usage; exit 0 ;;
    -s|--severity) shift; SEVERITY="${1:-style}" ;;
    --severity=*) SEVERITY="${1#*=}" ;;
    --)           shift; while (( $# )); do files+=("$1"); shift; done; break ;;
    -*)           err "Unknown option: $1"; usage; exit 2 ;;
    *)            files+=("$1") ;;
  esac
  shift || true
done

(( ${#files[@]} )) || { usage; exit 2; }

# -- Collect scripts ---------------------------------------------------------
collect_scripts() {
  local input
  for input in "$@"; do
    if [[ -d "$input" ]]; then
      while IFS= read -r -d '' f; do
        scripts+=("$f")
      done < <(find "$input" \( -name '*.sh' -o -name '*.bash' \) -type f -print0 2>/dev/null || true)
    elif [[ -f "$input" ]]; then
      scripts+=("$input")
    else
      err "Not a file or directory: $input"
    fi
  done
}

scripts=()
collect_scripts "${files[@]}"

(( ${#scripts[@]} )) || { err "No shell scripts found."; exit 2; }

# -- Run lint and read JSON findings -----------------------------------------
LINT_TMP="$(mktemp -d)"
trap 'rm -rf "${LINT_TMP}"' EXIT

LINT_JSON="${LINT_TMP}/findings.json"

# Run lint silently, capture exit code
set +e
bash "${SCRIPT_DIR}/run_lint.sh" --json --severity="$SEVERITY" --output-dir="$LINT_TMP" "${files[@]}" > "$LINT_JSON" 2>/dev/null
lint_exit=$?
set -e

# -- Parse findings with Python ----------------------------------------------
parse_findings() {
  python3 <<'PYEOF'
import json, sys, os

with open(os.environ['LINT_JSON']) as f:
    data = json.load(f)

summary = data.get('summary', {})
findings = data.get('findings', [])

# Group by severity
by_severity = {
    'critical': [],
    'error': [],
    'warning': [],
    'info': [],
    'style': [],
}
for f in findings:
    sev = f.get('severity', 'info').lower()
    if sev not in by_severity:
        sev = 'info'
    by_severity[sev].append(f)

# Group by file
by_file = {}
for f in findings:
    fn = f.get('file', 'unknown')
    if fn not in by_file:
        by_file[fn] = []
    by_file[fn].append(f)

# Output as JSON for the bash script to consume
out = {
    'summary': summary,
    'by_severity': {k: len(v) for k, v in by_severity.items()},
    'by_file': {k: len(v) for k, v in by_file.items()},
    'findings': findings,
    'total': len(findings),
    'critical': by_severity['critical'],
    'errors': by_severity['error'],
    'warnings': by_severity['warning'],
    'infos': by_severity['info'] + by_severity['style'],
}
print(json.dumps(out))
PYEOF
}

export LINT_JSON
PARSED="$(parse_findings)" || die "Failed to parse lint output"

# -- Extract values via Python (one shot) ------------------------------------
get_value() {
  python3 -c "
import json, os, sys
data = json.loads(os.environ['PARSED'])
key = sys.argv[1]
path = key.split('.')
v = data
for p in path:
    if isinstance(v, dict) and p in v:
        v = v[p]
    elif isinstance(v, list) and p.isdigit():
        v = v[int(p)]
    else:
        v = None
        break
if v is None:
    print('0')
elif isinstance(v, (int, float, bool)):
    print(int(v) if isinstance(v, bool) else v)
elif isinstance(v, str):
    print(v)
else:
    print(json.dumps(v))
" "$1"
}

export PARSED
export SCRIPT_DIR
export FILES="${files[*]}"

total_files="$(get_value summary.total_files)"
total_findings="$(get_value summary.total_findings)"
n_critical="$(get_value by_severity.critical)"
n_errors="$(get_value by_severity.error)"
n_warnings="$(get_value by_severity.warning)"
n_infos="$(get_value by_severity.info)"

# Tool availability — get_value returns "1" for true, "0" for false
have_shellcheck="$(get_value summary.tools.shellcheck)"
have_shfmt="$(get_value summary.tools.shfmt)"
# Normalize to 0/1 (in case json returned true/false string)
case "$have_shellcheck" in
  true|True|TRUE|1)  have_shellcheck=1 ;;
  *)                 have_shellcheck=0 ;;
esac
case "$have_shfmt" in
  true|True|TRUE|1)  have_shfmt=1 ;;
  *)                 have_shfmt=0 ;;
esac

# Determine verdict
if (( n_critical > 0 )); then
  verdict="CRITICAL"
elif (( n_errors > 0 )); then
  verdict="NEEDS FIXES"
elif (( n_warnings > 0 )); then
  verdict="PASS (with warnings)"
else
  verdict="PASS"
fi

# -- Generate markdown report -------------------------------------------------
{
  printf '# Bash Review Report\n\n'
  printf '**Generated:** %s  \n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')"
  printf '**Severity threshold:** %s  \n' "$SEVERITY"
  if (( have_shellcheck )); then sc_status="yes"; else sc_status="no"; fi
  if (( have_shfmt ));      then sf_status="yes"; else sf_status="no"; fi
  printf '**Tools:** bash -n (yes), shellcheck (%s), shfmt (%s)  \n\n' "$sc_status" "$sf_status"

  printf '## Summary\n\n'
  printf '| Metric           | Value  |\n'
  printf '|------------------|--------|\n'
  printf '| Files reviewed   | %d     |\n' "$total_files"
  printf '| Total findings   | %d     |\n' "$total_findings"
  printf '| Critical         | %d     |\n' "$n_critical"
  printf '| Errors           | %d     |\n' "$n_errors"
  printf '| Warnings         | %d     |\n' "$n_warnings"
  printf '| Info/Style       | %d     |\n' "$n_infos"
  printf '| **Verdict**      | **%s** |\n\n' "$verdict"

  printf '## Files Reviewed\n\n'
  printf '| File | Findings |\n'
  printf '|------|----------|\n'
  # List files
  python3 -c "
import json, os
data = json.loads(os.environ['PARSED'])
for fn, count in data.get('by_file', {}).items():
    print(f'| \`{fn}\` | {count} |')
"
  printf '\n'

  # Print findings grouped by severity
  print_section() {
    local title="$1"
    local key="$2"
    local emoji="$3"

    local count
    count="$(get_value "by_severity.$key")"
    (( count == 0 )) && return 0

    printf '## %s %s (%d)\n\n' "$emoji" "$title" "$count"
    printf '| # | File | Line | Tool | Code | Severity | Message |\n'
    printf '|---|------|------|------|------|----------|----------|\n'

    python3 -c "
import json, os, sys
data = json.loads(os.environ['PARSED'])
key = sys.argv[1]
findings_map = {
    'critical': data.get('critical', []),
    'error': data.get('errors', []),
    'warning': data.get('warnings', []),
    'info': data.get('infos', []),
    'style': data.get('infos', []),
}
items = findings_map.get(key, [])
for i, f in enumerate(items, 1):
    fn = f.get('file', 'unknown')
    fn_short = fn.split('/')[-1] if '/' in fn else fn
    line = f.get('line', 0)
    tool = f.get('tool', '')
    code = f.get('code', '')
    sev = f.get('severity', '')
    msg = f.get('message', '').replace('|', '\\|').replace('\n', ' ')[:200]
    print(f'| {i} | \`{fn_short}\` | {line} | {tool} | {code} | {sev} | {msg} |')
" "$key"
    printf '\n'
  }

  print_section "Critical" "critical" "🔴"
  print_section "Errors" "error" "🟠"
  print_section "Warnings" "warning" "🟡"
  print_section "Info / Style" "info" "🔵"

  # Manual review checks
  printf '## Manual Review Checklist\n\n'
  printf 'These checks are NOT automatically enforced by shellcheck/shfmt.\n'
  printf 'Review each item against the script(s) manually.\n\n'

  printf '| # | Check                                                       | Status |\n'
  printf '|---|-------------------------------------------------------------|--------|\n'
  printf '| 1 | Shebang is `#!/usr/bin/env bash` or `#!/bin/bash` (not sh)| ? |\n'
  printf '| 2 | `set -Eeuo pipefail` present in body (not shebang)        | ? |\n'
  printf '| 3 | `IFS=$'"'"'\\n\\t'"'"'` set for defense-in-depth                | ? |\n'
  printf '| 4 | `trap cleanup EXIT` for temp files/dirs                   | ? |\n'
  printf '| 5 | `trap '"'"'...'"'"' ERR` for error logging (with `set -E`)         | ? |\n'
  printf '| 6 | Error messages go to STDERR (`>&2`)                       | ? |\n'
  printf '| 7 | `main()` function defined, last line is `main "$@"`      | ? |\n'
  printf '| 8 | All functions have docstring headers (library scripts)    | ? |\n'
  printf '| 9 | No `eval` without written justification                  | ? |\n'
  printf '| 10| No `which` — use `command -v` instead                    | ? |\n'
  printf '| 11| No `for f in $(find ...)` — use `-print0` + `read -d ''` | ? |\n'
  printf '| 12| No `local var="$(cmd)"` — split declaration              | ? |\n'
  printf '| 13| No backticks — use `$(...)`                              | ? |\n'
  printf '| 14| No `[ ]` for new code — use `[[ ]]`                      | ? |\n'
  printf '| 15| Constants are `readonly` UPPER_SNAKE_CASE                | ? |\n'
  printf '| 16| SUID/SGID not set on the script                          | ? |\n'
  printf '| 17| Temp files use `mktemp` (not predictable names)          | ? |\n'
  printf '| 18| Secrets read via `read -s` (not on command line)         | ? |\n'
  printf '| 19| `printf` used instead of `echo -e` for escapes          | ? |\n'
  printf '| 20| File permissions minimal (0750 exec, 0600 secrets)       | ? |\n\n'

  # Detailed findings with fixes
  printf '## Detailed Findings & Suggested Fixes\n\n'

  python3 <<'PYEOF'
import json, os

data = json.loads(os.environ['PARSED'])
findings = data.get('findings', [])

if not findings:
    print('No findings to detail. ✓')
else:
    # Map of SC code -> fix description (plain text, no bash expansion)
    fixes = {
        'SC2086': 'Quote the variable: use `"$var"` instead of `$var`.',
        'SC2046': 'Quote the command substitution: use `"$(cmd)"` instead of `$(cmd)`.',
        'SC2155': 'Split declaration and assignment:\n  ```bash\n  local var\n  var="$(cmd)"\n  ```',
        'SC2006': 'Use `$(...)` instead of backticks: `$(cmd)` not `` `cmd` ``.',
        'SC2210': 'Use `[[ ]]` instead of `[ ]` for bash tests.',
        'SC2230': 'Use `command -v foo` instead of `which foo`.',
        'SC2044': 'Replace `for f in $(find ...)` with:\n  ```bash\n  while IFS= read -r -d \'\' f; do\n    ...\n  done < <(find ... -print0)\n  ```',
        'SC2002': 'Useless cat. Use `cmd file` or `cmd < file` instead of `cat file | cmd`.',
        'SC2039': 'Bashism under #!/bin/sh. Either change shebang to bash, or use POSIX syntax.',
        'SC2061': 'Quote the parameter to -name: `find . -name \'*.txt\'` not `find . -name *.txt`.',
        'SC2035': 'Use `./*glob*` or `-- *glob*` so names with dashes won\'t become options.',
        'SC2154': 'Variable is referenced but not assigned. Check for typos or assign before use.',
        'SC2164': 'Use `cd ... || exit` in case `cd` fails.',
        'SC2181': 'Check exit code directly with `if mycmd;` not indirectly with `$?`.',
        'SC2207': 'Prefer `mapfile` or `read -a` to split command output into an array.',
        'SC2013': 'Don\'t iterate over `ls` output; use globs or `find`.',
        'SC2236': 'Use `-z` instead of `! -n` (or vice versa — pick one form).',
        'SC2196': 'Use `grep -E` instead of deprecated `egrep`.',
        'SC2197': 'Use `grep -F` instead of deprecated `fgrep`.',
        'SC2004': 'Use `$((..))` instead of `${..}` for arithmetic.',
        'SC2007': 'Use `$((..))` instead of deprecated `$[...]`.',
        'SC2268': 'Avoid x-prefix in comparisons: use `[[ "$var" == "val" ]]` not `x"$var" = x"val"`.',
        'SC2284': 'Use `[[ -v VARNAME ]]` to check if variable is set (with `set -u`).',
        'SC2310': 'Set `-o pipefail` to detect pipeline failures.',
        'SC2317': 'Use `command -v` to check for a command\'s existence.',
    }

    for i, f in enumerate(findings, 1):
        fn = f.get('file', 'unknown')
        line = f.get('line', 0)
        tool = f.get('tool', '')
        code = f.get('code', '')
        sev = f.get('severity', '').upper()
        msg = f.get('message', '')

        fix = fixes.get(code, '')
        if not fix:
            if code == 'FORMAT':
                fix = 'Run `shfmt -i 2 -ci -bn -w ' + fn + '` to auto-format.'
            elif code == 'SYNTAX':
                fix = 'Fix the syntax error reported by bash -n.'
            else:
                fix = '(No automated fix suggestion available — see ShellCheck wiki: https://github.com/koalaman/shellcheck/wiki/' + code + ')'

        # Escape pipe chars in messages for markdown table compat
        msg_safe = msg.replace('|', '\\|').replace('\n', ' ')[:300]
        fn_safe = fn.split('/')[-1] if '/' in fn else fn

        print(f'### Finding #{i}: {code} ({sev})')
        print(f'**File:** `{fn_safe}`  ')
        print(f'**Line:** {line}  ')
        print(f'**Tool:** {tool}  ')
        print(f'**Message:** {msg_safe}  ')
        if fix:
            print(f'**Suggested fix:** {fix}')
        print()

# Summary of suggested next steps
import os
script_dir = os.environ.get('SCRIPT_DIR', '.')
files_str = os.environ.get('FILES', '')
print('## Suggested Next Steps')
print()
print('1. Run the refactor script to auto-fix safe issues:')
print(f'   ```bash')
print(f'   bash "{script_dir}/refactor.sh" {files_str}')
print(f'   ```')
print()
print('2. Manually address Critical and Error findings above.')
print()
print('3. Re-run the review to verify all issues are resolved:')
print(f'   ```bash')
print(f'   bash "{script_dir}/review.sh" {files_str} > review-2.md')
print(f'   ```')
print()
print('---')
print()
print('## Reference')
print()
print('- Google Shell Style Guide: https://google.github.io/styleguide/shellguide.html')
print('- ShellCheck wiki: https://github.com/koalaman/shellcheck/wiki')
print('- shfmt: https://github.com/mvdan/sh')
PYEOF

} # end of report block
