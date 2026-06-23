#!/usr/bin/env bash
#
# __SCRIPT_NAME__ — __DESCRIPTION__
#
# Usage:
#   __SCRIPT_NAME__ [args...]
#
# Globals: (none)

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

# -- Main --------------------------------------------------------------------
main() {
  # TODO: implement
  echo "Hello from ${0##*/}"
}

main "$@"
