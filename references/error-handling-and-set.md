# Error Handling, `set`, and `trap` — Deep Reference

> Google's guide is silent on `set -euo pipefail` and `trap`. This file takes
> a position and explains why. Read this whenever you write or review error
> handling.

## Table of Contents

1. [The safe bash header](#1-the-safe-bash-header)
2. [`set` options — complete table](#2-set-options--complete-table)
3. [`set -e` — what it does and what it doesn't](#3-set--e--what-it-does-and-what-it-doesnt)
4. [`set -u` and the empty-default idiom](#4-set--u-and-the-empty-default-idiom)
5. [`pipefail` and `PIPESTATUS`](#5-pipefail-and-pipestatus)
6. [`set -E` and `inherit_errexit`](#6-set--e-and-inherit_errexit)
7. [`trap` patterns](#7-trap-patterns)
8. [Exit codes](#8-exit-codes)
9. [Error messages to STDERR](#9-error-messages-to-stderr)
10. [Checking return values](#10-checking-return-values)
11. [Common pitfalls](#11-common-pitfalls)

---

## 1. The safe bash header

Every non-trivial script should start with:

```bash
#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true
```

### What each line does

| Line                                    | Purpose                                                |
|-----------------------------------------|--------------------------------------------------------|
| `set -e`                                | Exit immediately if any command exits non-zero         |
| `set -E`                                | ERR trap inherits into functions and subshells         |
| `set -u`                                | Treat unset variables as errors                        |
| `set -o pipefail`                       | Pipeline fails if any command in it fails              |
| `IFS=$'\n\t'`                           | Reset IFS — defense against word-split on spaces       |
| `shopt -s inherit_errexit`              | Propagate `set -e` into `$(...)` (bash 4.4+)           |

### Why these matter

Without `set -e`, a script continues after a failing command. A typo like
`rm -rf "$MISSPELLED_VAR"` silently becomes `rm -rf /` if the var is empty.
With `set -u`, that typo is caught at expansion time.

Without `pipefail`, `false | true` returns 0 (success). The most common
production bug in shell scripts is a pipeline whose first stage failed but
whose last stage succeeded.

---

## 2. `set` options — complete table

| Short | Long form              | Semantics                                                                                   |
|-------|------------------------|---------------------------------------------------------------------------------------------|
| `-e`  | `set -o errexit`       | Exit immediately if any command exits non-zero. **Caveat:** disabled inside `(( ))` tests; `set -e; i=0; (( i++ ))` exits because `(( i++ ))` returns 1 when `i` was 0. |
| `-u`  | `set -o nounset`       | Treat unset variables as an error when expanding. Use `${var:-default}` to allow unset.     |
| `-o pipefail` | —              | A pipeline returns non-zero if **any** command in it fails (default: last command's status) |
| `-E`  | `set -o errtrace`      | ERR trap inherits into functions, subshells, and command substitutions. Pairs with `trap … ERR` |
| `-x`  | `set -o xtrace`        | Print commands after expansion, before execution (debug). Disable with `set +x`            |
| `-f`  | `set -o noglob`        | Disable pathname expansion (globbing)                                                       |
| `-C`  | `set -o noclobber`     | Prevent `>` from overwriting existing files (use `>\|` to force)                            |
| `-o posix` | —                  | POSIX mode (changes some bashisms)                                                          |
| `--`  | —                      | End of options; remaining args become positional                                            |

### Setting and unsetting

```bash
set -e              # enable
set +e              # disable

set -euo pipefail   # enable multiple
set +euo pipefail   # disable multiple

# Temporarily disable for one command:
set +e
risky_command_that_may_fail
set -e

# Or use the if pattern (preferred — doesn't change global state):
if ! risky_command; then
  err "risky_command failed"
  exit 1
fi
```

---

## 3. `set -e` — what it does and what it doesn't

### What triggers exit

- Any simple command (not in a condition) that returns non-zero
- The last command of a pipeline (if `pipefail` is off)
- A command substitution `$(...)` whose command fails (bash 4.4+ with `inherit_errexit`)

### What does NOT trigger exit

These constructs disable `set -e` for the commands inside them:

1. Commands in `if` / `elif` / `while` / `until` conditions
2. Commands in `&&` / `||` lists (other than the last)
3. Pipelines (unless `set -o pipefail` is set) — only the **last** command's exit matters
4. Commands prefixed with `!`
5. Commands inside `(( ))` arithmetic tests

### The `(( i++ ))` trap

```bash
set -e
i=0
(( i++ ))    # exits the shell!
```

**Why.** `(( i++ ))` returns the **old** value of `i` as its exit status. If
`i` was 0, the expression evaluates to 0, which is falsy, so `(( ))` returns
1 (failure), and `set -e` triggers.

**Fix.** Use one of:
```bash
(( ++i ))            # pre-increment — returns new value, always ≥ 1
i=$(( i + 1 ))       # assignment form — always succeeds
(( i++ )) || true    # explicit "failure is OK"
```

### The `local var=$(cmd)` trap

```bash
set -e
my_func() {
  local var="$(failing_command)"   # $? is the exit code of 'local', always 0
  echo "got here even though cmd failed"
}
```

**Why.** `local` is itself a command that always succeeds. The exit code of
the command substitution is lost.

**Fix.**
```bash
my_func() {
  local var
  var="$(failing_command)"   # $? is now the exit code of failing_command
  echo "won't get here if cmd fails (with set -e)"
}
```

ShellCheck rule: **SC2155**.

### When to NOT use `set -e`

- You have many commands whose failure is expected and you handle each individually
- The script is interactive and you want to keep going after errors
- You're wrapping commands that return non-zero for non-error reasons (e.g. `grep` returning 1 when no match)

In these cases, omit `-e` but keep `-uo pipefail` and check return values
explicitly with `if ! cmd; then ...`.

---

## 4. `set -u` and the empty-default idiom

`set -u` causes unset variables to error out at expansion time. This catches
typos like `$FOOO` instead of `$FOO`.

### The empty-default idiom

```bash
# BAD — fails under set -u if VAR is unset
echo "$VAR"

# GOOD — empty default
echo "${VAR:-}"

# GOOD — actual default
config="${CONFIG_FILE:-/etc/myapp/config}"

# GOOD — assign if unset
: "${VERBOSE:=0}"
```

### The `[[ -v VARNAME ]]` test (bash 4.2+)

```bash
# OLD way
if [[ -z "${VAR:-}" ]]; then echo "unset or empty"; fi

# NEW way — distinguishes unset from empty
if [[ ! -v VAR ]]; then echo "unset"; fi
if [[ -z "${VAR:-}" && -v VAR ]]; then echo "set but empty"; fi
```

### Special variables that are "set" by bash

These are safe to reference under `set -u` even if you haven't set them:

- `$?`, `$#`, `$@`, `$*`, `$$`, `$!`, `$0`, `$-`, `$_`
- `${BASH_SOURCE[@]}`, `${FUNCNAME[@]}`, `${BASH_LINENO[@]}`
- `${PIPESTATUS[@]}`, `${BASH_REMATCH[@]}`

But `${arr[@]}` on an **empty array** under `set -u` errors on bash < 4.4. Use
`${arr[@]+"${arr[@]}"}` as a portable guard, or require bash ≥ 4.4.

---

## 5. `pipefail` and `PIPESTATUS`

### Without `pipefail`

```bash
false | echo "success"
echo $?   # 0 — only the last command's exit status counts
```

### With `pipefail`

```bash
set -o pipefail
false | echo "success"
echo $?   # 1 — pipeline fails if any command fails
```

### `PIPESTATUS` — inspect each stage

`${PIPESTATUS[@]}` holds the exit codes of the last pipeline's commands. Read
it **immediately** — any subsequent command (including `[`) overwrites it.

```bash
tar -cf - ./* | ( cd "${DIR}" && tar -xf - )
return_codes=( "${PIPESTATUS[@]}" )
if (( return_codes[0] != 0 )); then err "tar create failed"; fi
if (( return_codes[1] != 0 )); then err "tar extract failed"; fi
```

### Common pattern: capture a command's output AND its exit code

```bash
# BAD — $? is echo's exit code, not cmd's
output="$(cmd)"
echo "$output"
echo "exit: $?"

# GOOD — capture in one step
output="$(cmd)"
status=$?
echo "$output"
echo "exit: $status"

# GOOD — pipefail-safe: check before using output
if ! output="$(cmd 2>&1)"; then
  err "cmd failed: $output"
  exit 1
fi
```

---

## 6. `set -E` and `inherit_errexit`

### `set -E` (errtrace)

Without `-E`, an ERR trap set at the top level does **not** fire when a
command inside a function fails. With `-E`, it does.

```bash
set -eEuo pipefail
trap 'err "Error on line $LINENO (exit: $?)"' ERR

my_func() {
  failing_command    # ERR trap fires here only with -E
}
```

### `shopt -s inherit_errexit` (bash 4.4+)

Without this, `set -e` does **not** propagate into `$(...)` command
substitutions.

```bash
set -e
output="$(false)"     # without inherit_errexit: continues
                       # with inherit_errexit: exits
```

Always add `shopt -s inherit_errexit 2>/dev/null || true` after `set -e`.
The `2>/dev/null || true` makes it work on bash < 4.4 (the option doesn't
exist there).

---

## 7. `trap` patterns

### Cleanup on EXIT (always runs — success or failure)

```bash
tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

# Use tmpdir...
```

The EXIT trap runs on:
- Normal exit (`exit 0`, end of script)
- `set -e` triggered exit
- Interrupted by signal (SIGINT, SIGTERM) — *if you also `trap` those signals*

### ERR trap (fires only on failure, requires `set -e`)

```bash
set -eE
trap 'err "Failed on line $LINENO (exit: $?)"' ERR
```

### Signal traps

```bash
trap 'err "Interrupted"; cleanup; exit 130' INT TERM
```

### Multi-purpose trap

```bash
tmpdir="$(mktemp -d)"

cleanup() {
  [[ -n "${tmpdir:-}" ]] && rm -rf "${tmpdir}"
}

trap cleanup EXIT
trap 'err "Interrupted by signal"; cleanup; exit 130' INT TERM
trap 'err "Error on line $LINENO (exit: $?)"' ERR
```

### Accumulating multiple temp files for cleanup

```bash
CLEANUP_FILES=()

cleanup() {
  if (( ${#CLEANUP_FILES[@]} )); then
    rm -f "${CLEANUP_FILES[@]}" 2>/dev/null
  fi
}
trap cleanup EXIT

# Later:
CLEANUP_FILES+=( "$(mktemp)" )
CLEANUP_FILES+=( "$(mktemp)" )
```

### Guarding trap bodies against `set -u`

Variables referenced in traps may be unset when the trap fires early. Use
`${var:-}` defaults:

```bash
trap 'rm -rf "${tmpdir:-}"' EXIT   # safe even if tmpdir is unset
```

---

## 8. Exit codes

### Standard exit codes

| Code | Meaning                                            |
|------|----------------------------------------------------|
| 0    | Success                                            |
| 1    | General failure                                    |
| 2    | Misuse of shell builtin (bad option, syntax error) |
| 126  | Command invoked cannot execute (permission)        |
| 127  | Command not found                                  |
| 128  | Invalid exit argument                              |
| 128+N| Killed by signal N (e.g. 130 = SIGINT, 137 = SIGKILL) |
| 130  | Script terminated by Ctrl-C                        |
| 255  | Exit status out of range                           |

### Define your own

```bash
# At top of script
readonly E_USAGE=2
readonly E_DEPENDENCY=3
readonly E_INPUT=4

# Use them
if [[ -z "$1" ]]; then
  err "Missing required argument"
  exit $E_USAGE
fi
```

### Use `die` for fatal errors

```bash
die() {
  err "$*"
  exit 1
}

# Usage:
[[ -d "$target" ]] || die "Not a directory: $target"
```

---

## 9. Error messages to STDERR

**Rule.** All error messages go to STDERR.

```bash
err() {
  printf '[%s] [ERROR] %s\n' "$(date +'%Y-%m-%dT%H:%M:%S%z')" "$*" >&2
}
```

The `>&2` redirect is what sends the message to stderr. Without it, the
message goes to stdout and pollutes pipelines.

### Logging helpers

```bash
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }
```

### Colors (optional, respect NO_COLOR)

```bash
if [[ -n "${NO_COLOR:-}" ]] || [[ ! -t 2 ]]; then
  RED='' GREEN='' YELLOW='' BLUE='' NC=''
else
  RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' BLUE=$'\033[34m' NC=$'\033[0m'
fi

err()  { printf '%s[ERROR]%s %s\n'   "${RED}"    "${NC}" "$*" >&2; }
warn() { printf '%s[WARNING]%s %s\n' "${YELLOW}" "${NC}" "$*" >&2; }
log()  { printf '%s[INFO]%s %s\n'    "${BLUE}"   "${NC}" "$*" >&2; }
```

---

## 10. Checking return values

### The `if ! cmd` pattern (preferred)

```bash
if ! mv "${file_list[@]}" "${dest_dir}/"; then
  err "Unable to move ${file_list[*]} to ${dest_dir}"
  exit 1
fi
```

### The `$?` pattern (use sparingly)

```bash
mv "${file_list[@]}" "${dest_dir}/"
status=$?
if (( status != 0 )); then
  err "mv failed with exit ${status}"
  exit 1
fi
```

**Caveat.** Capture `$?` immediately — any subsequent command (including
`err`) overwrites it.

### The `|| die` one-liner

```bash
[[ -d "$target" ]] || die "Not a directory: $target"
command -v aws >/dev/null || die "aws CLI is required"
```

### `PIPESTATUS` for pipelines

```bash
tar -cf - ./* | ( cd "$DIR" && tar -xf - )
return_codes=( "${PIPESTATUS[@]}" )
(( return_codes[0] == 0 )) || die "tar create failed"
(( return_codes[1] == 0 )) || die "tar extract failed"
```

### Don't use `if cmd; then :; else exit 1; fi`

The `if ! cmd; then` form is cleaner:

```bash
# BAD
if mv "$file" "$dest"; then :; else err "mv failed"; exit 1; fi

# GOOD
if ! mv "$file" "$dest"; then err "mv failed"; exit 1; fi
```

---

## 11. Common pitfalls

### Forgetting `set -e` causes silent data loss

```bash
# Without set -e, a failing cp continues to the rm — DATA LOSS
cp "$src" "$backup"
rm "$src"          # runs even if cp failed!
```

### Forgetting `pipefail` hides pipeline failures

```bash
# Without pipefail, false | true succeeds
false | grep "pattern" file.txt
# $? is grep's exit code (1 if no match, 0 if match)
# You never see that `false` failed
```

### Forgetting `set -u` lets typos through

```bash
# Without set -u, $FOO typo silently expands to empty
rm -rf "$FOO/"     # if FOO is unset, becomes rm -rf /
```

### `set -e` doesn't fire inside `(( ))` or `[[ ]]`

```bash
set -e
if [[ -f "$file" ]]; then
  failing_command   # set -e DOES fire here (we're inside an if body, not condition)
fi

# But here, set -e does NOT fire (we're in a condition):
if failing_command; then
  echo "won't see this if cmd fails — but script continues!"
fi
```

### Trap ordering matters

```bash
# BAD — ERR trap defined before set -e; might not fire as expected
trap 'err "fail"' ERR
set -e

# GOOD — set first, then trap
set -eE
trap 'err "fail"' ERR
```

### `trap` in functions

```bash
my_func() {
  trap 'rm -f /tmp/foo' EXIT   # this OVERRIDES the script's EXIT trap!
  ...
}
```

Don't set traps inside functions unless you mean to override the global one.
Use `trap -p` to inspect current traps.

---

## Quick checklist

- [ ] `set -Eeuo pipefail` in the body, never in shebang
- [ ] `IFS=$'\n\t'` after the `set` line
- [ ] `shopt -s inherit_errexit 2>/dev/null || true`
- [ ] `trap cleanup EXIT` for any temp files/dirs
- [ ] `trap 'err "..."' ERR` for error logging (with `set -E`)
- [ ] All error messages to STDERR via `>&2`
- [ ] `if ! cmd; then ...` for explicit failure handling
- [ ] `${var:-default}` for unset-safe expansion
- [ ] `(( ++i ))` or `i=$(( i + 1 ))` instead of `(( i++ ))` under `set -e`
- [ ] `local var; var="$(cmd)"` (split, not `local var="$(cmd)"`)

---

*End of error handling reference.*
