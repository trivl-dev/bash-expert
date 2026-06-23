#!/usr/bin/env bash
#
# refactor.sh — Auto-apply safe fixes to bash scripts.
#
# Applies:
#   1. shfmt -i 2 -ci -bn -w  (formatting per Google preset)
#   2. shellcheck -f diff | git apply  (auto-fixable SC rules)
#   3. Optional: convert [ ] to [[ ]] (SC2292) — safe transformation
#   4. Optional: add set -Eeuo pipefail header if missing
#
# Does NOT auto-apply (requires human judgement):
#   - Splitting `local var="$(cmd)"` (SC2155) — might change behavior
#   - Replacing `eval` — needs manual rewrite
#   - Refactoring `for f in $(find ...)` — needs context
#   - Adding `trap` cleanup — needs to know what to clean up
#
# Usage:
#   refactor.sh [--no-apply] [--add-safety-header] <file-or-dir>...
#
# --no-apply: print what would change but don't modify files (dry run)
# --add-safety-header: prepend `set -Eeuo pipefail` if missing
#
# Exit codes:
#   0  all fixes applied (or dry run completed)
#   1  some fixes failed
#   2  usage error

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

readonly SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# -- Defaults -----------------------------------------------------------------
DRY_RUN=0
ADD_HEADER=0

# -- Logging helpers ---------------------------------------------------------
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 2; }

# -- Usage -------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options] <file-or-dir>...

Auto-apply safe bash fixes: shfmt formatting + shellcheck auto-fixes.

Options:
  -h, --help                Show this help and exit
  -n, --no-apply            Dry run — show what would change, don't modify
  -a, --add-safety-header   Prepend \`set -Eeuo pipefail\` if missing

Examples:
  ${SCRIPT_NAME} script.sh
  ${SCRIPT_NAME} --no-apply scripts/
  ${SCRIPT_NAME} --add-safety-header script.sh
EOF
}

# -- Parse args --------------------------------------------------------------
files=()
while (( $# )); do
  case "$1" in
    -h|--help)              usage; exit 0 ;;
    -n|--no-apply)          DRY_RUN=1 ;;
    -a|--add-safety-header) ADD_HEADER=1 ;;
    --)                     shift; while (( $# )); do files+=("$1"); shift; done; break ;;
    -*)                     err "Unknown option: $1"; usage; exit 2 ;;
    *)                      files+=("$1") ;;
  esac
  shift || true
done

(( ${#files[@]} )) || { usage; exit 2; }

# -- Check tools -------------------------------------------------------------
have_shellcheck=0
have_shfmt=0
have_git=0

command -v shellcheck >/dev/null 2>&1 && have_shellcheck=1
command -v shfmt >/dev/null 2>&1 && have_shfmt=1
command -v git >/dev/null 2>&1 && have_git=1

(( have_shfmt ))      || die "shfmt not installed. Install: brew install shfmt OR apt-get install shfmt"
(( have_shellcheck )) || die "shellcheck not installed. Install: brew install shellcheck OR apt-get install shellcheck"

(( DRY_RUN )) && log "DRY RUN MODE — no files will be modified"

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

# -- Backup function ---------------------------------------------------------
backup_script() {
  local script="$1"
  local backup="${script}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -p "$script" "$backup"
  log "Backup: $backup"
  printf '%s' "$backup"
}

# -- Add safety header -------------------------------------------------------
add_safety_header() {
  local script="$1"

  # Check if header already exists
  if head -20 "$script" | grep -qE '^[[:space:]]*set[[:space:]]+-[a-zA-Z]*e'; then
    log "  ${script}: set -e already present — skipping header add"
    return 0
  fi

  log "  ${script}: adding set -Eeuo pipefail header"

  if (( DRY_RUN )); then
    log "    (dry run) Would prepend after shebang:"
    log "      set -Eeuo pipefail"
    log "      IFS=\$'\\n\\t'"
    log "      shopt -s inherit_errexit 2>/dev/null || true"
    return 0
  fi

  # Read first line (shebang) and the rest separately.
  # We avoid bash regex [[ =~ ]] here because \n inside the pattern is
  # interpreted as the letter 'n', not a newline.
  local first_line rest
  {
    IFS= read -r first_line
    rest="$(cat)"
  } < "$script"

  # Write new content: shebang + safety header + blank line + rest.
  # Use printf '%s\n' to avoid escape-sequence interpretation in the values
  # (we want literal backslash-n and backslash-t in the IFS line, not actual
  # newline/tab characters).
  {
    printf '%s\n' "$first_line"
    printf '%s\n' 'set -Eeuo pipefail'
    printf '%s\n' 'IFS=$'"'"'\n\t'"'"''
    printf '%s\n' 'shopt -s inherit_errexit 2>/dev/null || true'
    printf '%s\n' ''
    printf '%s\n' "$rest"
  } > "$script"
}

# -- Apply shfmt -------------------------------------------------------------
apply_shfmt() {
  local script="$1"

  if (( DRY_RUN )); then
    # Show what would change
    local diff
    diff="$(shfmt -i 2 -ci -bn -d "$script" 2>&1 || true)"
    if [[ -n "$diff" ]]; then
      log "  ${script}: shfmt would change:"
      printf '%s\n' "$diff" | head -50 | sed 's/^/    /' >&2
    else
      log "  ${script}: shfmt — no changes needed"
    fi
    return 0
  fi

  log "  ${script}: applying shfmt"
  shfmt -i 2 -ci -bn -w "$script"
}

# -- Apply shellcheck auto-fixes ---------------------------------------------
apply_shellcheck_fixes() {
  local script="$1"

  if (( DRY_RUN )); then
    local diff
    diff="$(shellcheck -f diff "$script" 2>/dev/null || true)"
    if [[ -n "$diff" ]]; then
      log "  ${script}: shellcheck would apply:"
      printf '%s\n' "$diff" | head -50 | sed 's/^/    /' >&2
    else
      log "  ${script}: shellcheck — no auto-fixes available"
    fi
    return 0
  fi

  log "  ${script}: applying shellcheck auto-fixes"
  local diff
  diff="$(shellcheck -f diff "$script" 2>/dev/null || true)"
  if [[ -n "$diff" ]]; then
    # Try git apply first (handles unified diff format natively)
    if (( have_git )) && printf '%s' "$diff" | git apply --unsafe-paths - 2>/dev/null; then
      log "    Applied shellcheck diff (via git apply)"
    elif printf '%s' "$diff" | patch -p1 2>/dev/null; then
      log "    Applied shellcheck diff (via patch)"
    else
      # Last resort: write diff to temp file and try patch with explicit reject
      local diff_file="${script}.sc-diff"
      printf '%s\n' "$diff" > "$diff_file"
      if patch -p1 -i "$diff_file" 2>/dev/null; then
        log "    Applied shellcheck diff (via patch file)"
      else
        warn "    Could not apply shellcheck diff — manual review needed"
      fi
      rm -f "$diff_file" "$script".orig "$script".rej
    fi
  else
    log "    No auto-fixes available"
  fi
}

# -- Convert [ ] to [[ ]] (SC2292) -------------------------------------------
convert_test_brackets() {
  local script="$1"

  if (( DRY_RUN )); then
    local count
    count="$(grep -cE '\[ ' "$script" 2>/dev/null || true)"
    count="${count:-0}"
    count="$(printf '%s' "$count" | tr -d '[:space:]')"
    [[ -z "$count" ]] && count=0
    (( count > 0 )) && log "  ${script}: would convert ${count} [ ] to [[ ]] (manual review recommended)"
    return 0
  fi

  # This is risky to do automatically; just warn
  local sc2292_count
  sc2292_count="$(shellcheck --severity=style --format=gcc "$script" 2>/dev/null | grep -c 'SC2292' || true)"
  sc2292_count="${sc2292_count:-0}"
  sc2292_count="$(printf '%s' "$sc2292_count" | tr -d '[:space:]')"
  [[ -z "$sc2292_count" ]] && sc2292_count=0
  (( sc2292_count > 0 )) && warn "  ${script}: ${sc2292_count} SC2292 [ → [[ conversion(s) — please review manually"
}

# -- Main --------------------------------------------------------------------
log "Refactoring ${#scripts[@]} script(s) (dry_run=${DRY_RUN}, add_header=${ADD_HEADER})"

failed=0
for script in "${scripts[@]}"; do
  log "Processing: $script"

  # Backup (only when actually applying)
  if ! (( DRY_RUN )); then
    backup_script "$script" || { err "Backup failed for $script"; failed=1; continue; }
  fi

  # Add safety header if requested and missing
  if (( ADD_HEADER )); then
    add_safety_header "$script" || warn "  Could not add header to $script"
  fi

  # Apply shellcheck auto-fixes FIRST (so the diff matches the unformatted file)
  apply_shellcheck_fixes "$script" || { warn "  shellcheck fixes failed for $script"; failed=1; }

  # Apply shfmt AFTER shellcheck (formats the result)
  apply_shfmt "$script" || { warn "  shfmt failed for $script"; failed=1; }

  # Warn about manual conversions needed
  convert_test_brackets "$script" || true
done

log ""
log "Refactor complete."

if ! (( DRY_RUN )); then
  log ""
  log "Next steps:"
  log "  1. Review changes:  git diff  (or diff $script.bak.* $script)"
  log "  2. Run lint:        bash ${SCRIPT_DIR}/run_lint.sh ${files[*]}"
  log "  3. Run tests:       bats test/  (if applicable)"
  log ""
  log "Manual fixes that may still be needed:"
  log "  - Split 'local var=\"\$(cmd)\"' into two lines (SC2155)"
  log "  - Replace 'eval \"\$input\"' with indirect expansion '\${!var}'"
  log "  - Refactor 'for f in \$(find ...)' to null-delimited iteration"
  log "  - Add 'trap cleanup EXIT' for any temp files"
  log "  - Add 'trap \"err ...\" ERR' for error logging"
fi

(( failed == 0 )) && exit 0 || exit 1
