#!/usr/bin/env bash
#
# __SCRIPT_NAME__ — __DESCRIPTION__
#
# Usage:
#   __SCRIPT_NAME__ [options] <args>
#
# Examples:
#   __SCRIPT_NAME__ --verbose input.txt
#   __SCRIPT_NAME__ -h
#
# Globals:
#   (none)
#
# Author: __AUTHOR__
# License: Apache-2.0

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_NAME
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

# Dependency check injected by scaffold.sh
__DEPENDENCIES_CODE__

# -- Constants ---------------------------------------------------------------
# readonly OUTPUT_DIR="${SCRIPT_DIR}/output"

# -- Logging helpers (all to STDERR) -----------------------------------------
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

# -- Cleanup -----------------------------------------------------------------
tmpdir=""
cleanup() {
  [[ -n "${tmpdir:-}" ]] && rm -rf "${tmpdir}"
}
trap cleanup EXIT
trap 'err "Error on line $LINENO (exit code: $?)"' ERR

# -- Usage -------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options] <args>

__DESCRIPTION__

Options:
  -h, --help        Show this help message and exit
  -v, --verbose     Enable verbose (set -x) output
  -V, --version     Print version and exit

Examples:
  ${SCRIPT_NAME} --verbose input.txt
  ${SCRIPT_NAME} -h
EOF
}

# -- Functions ---------------------------------------------------------------
#######################################
# Process a single input file.
# Globals:
#   None
# Arguments:
#   $1 - input file path
# Outputs:
#   Writes results to stdout
# Returns:
#   0 on success, non-zero on error
#######################################
process_file() {
  local input="$1"
  [[ -f "$input" ]] || die "Not a file: $input"

  # TODO: implement the actual processing
  log "Processing: $input"
}

#######################################
# Main entry point.
# Globals:
#   SCRIPT_NAME, SCRIPT_DIR
# Arguments:
#   Command-line arguments ($@)
# Outputs:
#   Whatever the script does
# Returns:
#   0 on success, non-zero on error
#######################################
main() {
  local verbose=0
  local positional=()

  while (( $# )); do
    case "$1" in
      -h|--help)
        usage; exit 0 ;;
      -v|--verbose)
        verbose=1; set -x; shift ;;
      -V|--version)
        echo "${SCRIPT_NAME} v1.0.0"; exit 0 ;;
      --)
        shift; while (( $# )); do positional+=("$1"); shift; done; break ;;
      -*)
        err "Unknown option: $1"; usage; exit 2 ;;
      *)
        positional+=("$1") ;;
    esac
    shift || true
  done

  # Validate args
  if (( ${#positional[@]} == 0 )); then
    err "Missing required argument"
    usage
    exit 2
  fi

  # Run dependency check (if any deps declared)
  if declare -F check_dependencies >/dev/null 2>&1; then
    check_dependencies
  fi

  # Set up temp dir
  tmpdir="$(mktemp -d)"

  # Process each positional arg
  local arg
  for arg in "${positional[@]}"; do
    process_file "$arg"
  done

  log "Done."
}

# -- Run main (only when executed, not when sourced) -------------------------
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
