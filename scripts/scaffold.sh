#!/usr/bin/env bash
#
# scaffold.sh — Generate a new bash script from a template.
#
# Usage:
#   scaffold.sh --name <filename> [--desc <description>] [--deps <csv>]
#               [--template simple|cli|library] [--author <name>]
#
# Examples:
#   scaffold.sh -n backup.sh -d "Backup directory to tarball"
#   scaffold.sh -n deploy.sh -d "Deploy to prod" --deps "aws,git" -t cli
#   scaffold.sh -n utils.sh -t library

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

readonly SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
readonly TEMPLATES_DIR="${SKILL_DIR}/templates"

# -- Defaults -----------------------------------------------------------------
TEMPLATE="cli"
SCRIPT_BASENAME=""
DESCRIPTION=""
DEPS=""
AUTHOR="$(id -un 2>/dev/null || echo "unknown")"

# -- Logging helpers ---------------------------------------------------------
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 2; }

# -- Usage -------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} --name <filename> [options]

Generate a new bash script from a Google-style-compliant template.

Required:
  -n, --name <filename>     Output filename (e.g. backup.sh)

Options:
  -h, --help                Show this help and exit
  -d, --desc <text>         One-line description (becomes the file header)
  -t, --template <type>     Template type: simple|cli|library (default: cli)
  --deps <csv>              Comma-separated dependency commands (e.g. "aws,git")
  --author <name>           Author name (default: current user)

Templates:
  simple    Minimal script (< 30 lines, no args, no error handling)
  cli       Full CLI script with main(), usage(), arg parsing (default)
  library   Sourceable library (functions only, no main)

Examples:
  ${SCRIPT_NAME} -n backup.sh -d "Backup directory to tarball"
  ${SCRIPT_NAME} -n deploy.sh -d "Deploy to prod" --deps "aws,git" -t cli
  ${SCRIPT_NAME} -n utils.sh -t library
EOF
}

# -- Parse args --------------------------------------------------------------
while (( $# )); do
  case "$1" in
    -h|--help)      usage; exit 0 ;;
    -n|--name)      shift; SCRIPT_BASENAME="${1:-}" ;;
    --name=*)       SCRIPT_BASENAME="${1#*=}" ;;
    -d|--desc)      shift; DESCRIPTION="${1:-}" ;;
    --desc=*)       DESCRIPTION="${1#*=}" ;;
    -t|--template)  shift; TEMPLATE="${1:-cli}" ;;
    --template=*)   TEMPLATE="${1#*=}" ;;
    --deps)         shift; DEPS="${1:-}" ;;
    --deps=*)       DEPS="${1#*=}" ;;
    --author)       shift; AUTHOR="${1:-}" ;;
    --author=*)     AUTHOR="${1#*=}" ;;
    -*)             err "Unknown option: $1"; usage; exit 2 ;;
    *)              err "Unexpected argument: $1"; usage; exit 2 ;;
  esac
  shift || true
done

# -- Validate ----------------------------------------------------------------
[[ -n "$SCRIPT_BASENAME" ]] || { err "--name is required"; usage; exit 2; }

case "$TEMPLATE" in
  simple|cli|library) ;;
  *) die "Invalid template: $TEMPLATE (must be simple|cli|library)" ;;
esac

# Map template to file
case "$TEMPLATE" in
  simple)  TEMPLATE_FILE="${TEMPLATES_DIR}/simple-script.sh" ;;
  cli)     TEMPLATE_FILE="${TEMPLATES_DIR}/cli-script.sh" ;;
  library) TEMPLATE_FILE="${TEMPLATES_DIR}/library.sh" ;;
esac

[[ -f "$TEMPLATE_FILE" ]] || die "Template not found: $TEMPLATE_FILE"

# -- Output path -------------------------------------------------------------
# If filename is just "backup", add .sh
[[ "$SCRIPT_BASENAME" == *.sh ]] || SCRIPT_BASENAME="${SCRIPT_BASENAME}.sh"

# Don't overwrite existing files
if [[ -e "$SCRIPT_BASENAME" ]]; then
  die "File already exists: $SCRIPT_BASENAME (refusing to overwrite)"
fi

# -- Substitute placeholders -------------------------------------------------
# Build the dependency checker code if --deps was given
deps_code=""
if [[ -n "$DEPS" ]]; then
  # Split CSV into an array (trim whitespace per element)
  IFS=',' read -ra dep_array <<< "$DEPS"
  cleaned_deps=()
  for dep in "${dep_array[@]}"; do
    dep="${dep## }"   # trim leading space
    dep="${dep%% }"   # trim trailing space
    [[ -n "$dep" ]] && cleaned_deps+=("\"${dep}\"")
  done

  # Join deps with spaces (manually, since IFS=$'\n\t' would join with \n)
  deps_joined=""
  for d in "${cleaned_deps[@]}"; do
    [[ -n "$deps_joined" ]] && deps_joined+=" "
    deps_joined+="$d"
  done

  # Build the deps_code using a heredoc
  deps_code=$(cat <<EOF

# -- Dependency checks --------------------------------------------------------
DEPENDENCIES=(${deps_joined})

check_dependencies() {
  local missing=()
  for dep in "\${DEPENDENCIES[@]}"; do
    if ! command -v "\$dep" >/dev/null 2>&1; then
      missing+=("\$dep")
    fi
  done
  if (( \${#missing[@]} )); then
    die "Missing dependencies: \${missing[*]}"
  fi
}
EOF
)
  deps_code+=$'\n'
fi

# Read template
content="$(<"$TEMPLATE_FILE")"

# Replace placeholders.
# NOTE: bash parameter expansion ${var//pat/rep} treats '&' in rep as the
# matched pattern, so we cannot use it directly for replacements that may
# contain '&' (like our deps_code which has 2>&1). Use the %% / # split
# approach instead, which does not interpret '&' specially.
replace_placeholder() {
  local content="$1"
  local placeholder="$2"
  local replacement="$3"
  local before after

  # Loop until no more placeholders (replace ALL occurrences)
  while [[ "$content" == *"$placeholder"* ]]; do
    before="${content%%"$placeholder"*}"
    after="${content#*"$placeholder"}"
    content="${before}${replacement}${after}"
  done

  printf '%s' "$content"
}

# If description was empty, use a placeholder
desc_value="$DESCRIPTION"
if [[ -z "$desc_value" ]]; then
  desc_value="TODO: Write a one-line description here"
fi

content="$(replace_placeholder "$content" "__SCRIPT_NAME__" "$SCRIPT_BASENAME")"
content="$(replace_placeholder "$content" "__DESCRIPTION__" "$desc_value")"
content="$(replace_placeholder "$content" "__AUTHOR__" "$AUTHOR")"
content="$(replace_placeholder "$content" "__DEPENDENCIES_CODE__" "$deps_code")"

# -- Write file ---------------------------------------------------------------
printf '%s\n' "$content" > "$SCRIPT_BASENAME"
chmod +x "$SCRIPT_BASENAME"

log "Created: $SCRIPT_BASENAME (template: $TEMPLATE)"
log "Next steps:"
log "  1. Edit $SCRIPT_BASENAME and fill in the TODO sections"
log "  2. Run lint:    bash ${SCRIPT_DIR}/run_lint.sh $SCRIPT_BASENAME"
log "  3. Run review:  bash ${SCRIPT_DIR}/review.sh $SCRIPT_BASENAME > review.md"

exit 0
