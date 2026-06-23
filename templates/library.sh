#!/usr/bin/env bash
#
# __SCRIPT_NAME__ — __DESCRIPTION__
#
# This is a library file. Source it from another script:
#   source "$(dirname "${BASH_SOURCE[0]}")/__SCRIPT_NAME__"
#
# Do NOT execute this file directly — it has no main().
#
# Author: __AUTHOR__
# License: Apache-2.0

# Use strict mode when this library is sourced
set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

# -- Constants (exported so callers can use them) ----------------------------
readonly __LIB_VERSION__="1.0.0"

# -- Logging helpers (all to STDERR) -----------------------------------------
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

#######################################
# Check whether a command is available on PATH.
# Globals:
#   None
# Arguments:
#   $1 - command name to check
# Outputs:
#   None
# Returns:
#   0 if found, 1 if not
#######################################
has_command() {
  local cmd="$1"
  command -v "$cmd" >/dev/null 2>&1
}

#######################################
# Prompt user for yes/no confirmation.
# Globals:
#   None
# Arguments:
#   $1 - prompt text (default: "Continue?")
# Outputs:
#   None
# Returns:
#   0 if user answered yes, 1 if no
#######################################
confirm() {
  local prompt="${1:-Continue?}"
  local reply
  read -r -n 1 -p "${prompt} [y/N] " reply
  echo
  [[ "$reply" =~ ^[Yy]$ ]]
}

#######################################
# Sanitize a string for use as a filename.
# Removes characters that are not alphanumeric, dot, dash, or underscore.
# Globals:
#   None
# Arguments:
#   $1 - input string
# Outputs:
#   Sanitized string to stdout
# Returns:
#   0 always
#######################################
sanitize_filename() {
  local input="$1"
  printf '%s' "$input" | tr -cd '[:alnum:]._-'
}

#######################################
# Run a command with retry on failure.
# Globals:
#   None
# Arguments:
#   $1 - max attempts
#   $2 - delay between attempts (seconds)
#   $3... - command and args
# Outputs:
#   Command output
# Returns:
#   0 if command eventually succeeds, 1 if all attempts fail
#######################################
retry() {
  local max_attempts="$1"
  local delay="$2"
  shift 2

  local attempt=1
  while (( attempt <= max_attempts )); do
    log "Attempt ${attempt}/${max_attempts}: $*"
    if "$@"; then
      log "Success on attempt ${attempt}"
      return 0
    fi
    (( attempt++ ))
    (( attempt <= max_attempts )) && sleep "$delay"
  done

  err "Failed after ${max_attempts} attempts: $*"
  return 1
}

#######################################
# Get the directory of the calling script (useful when this library is sourced).
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   Absolute path to the directory of the script that sourced this library
# Returns:
#   0 always
#######################################
caller_dir() {
  local caller_source="${BASH_SOURCE[2]:-${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}}"
  (cd "$(dirname "$caller_source")" && pwd)
}

# -- Library loaded ----------------------------------------------------------
# log "Loaded __SCRIPT_NAME__ v${__LIB_VERSION__}"
