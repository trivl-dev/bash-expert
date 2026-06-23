# Google Shell Style Guide — Canonical Rules Reference

> Source: https://google.github.io/styleguide/shellguide.html
> This file distills the guide into actionable rules with GOOD/BAD examples.
> Use it as the authoritative reference when reviewing scripts.

## Table of Contents

1. [File Header & Shebang](#1-file-header--shebang)
2. [Formatting](#2-formatting)
3. [Naming Conventions](#3-naming-conventions)
4. [Quoting](#4-quoting)
5. [Variable Expansion](#5-variable-expansion)
6. [Arrays](#6-arrays)
7. [Loops & Conditionals](#7-loops--conditionals)
8. [Functions](#8-functions)
9. [Command Substitution](#9-command-substitution)
10. [Pipelines & Redirection](#10-pipelines--redirection)
11. [Error Handling](#11-error-handling)
12. [Looping over find Output](#12-looping-over-find-output)
13. [Logging Conventions](#13-logging-conventions)
14. [TODOs and Comments](#14-todos-and-comments)
15. [Strings — printf vs echo](#15-strings--printf-vs-echo)
16. [Calling Commands](#16-calling-commands)
17. [Here-Docs](#17-here-docs)
18. [Arithmetic](#18-arithmetic)
19. [Internal vs External Commands](#19-internal-vs-external-commands)
20. [Common Pitfalls & Anti-Patterns](#20-common-pitfalls--anti-patterns)

---

## 1. File Header & Shebang

**Rule.** Bash is the only permitted scripting language for executables. Use
`#!/bin/bash` (or `#!/usr/bin/env bash` for portability when bash is not in
`/bin`). Set shell options with `set` in the body — never via shebang flags —
so that `bash script_name` doesn't break behavior.

**GOOD**
```bash
#!/bin/bash
#
# Perform hot backups of Oracle databases.

set -euo pipefail
```

**BAD**
```bash
#!/bin/bash -euo pipefail   # flags lost when invoked as `bash script`
#!/bin/sh                     # bash is required
```

**SUID/SGID.** SUID and SGID are forbidden on shell scripts. Use `sudo` for
elevated access.

**File extensions.** Executables should have no extension (strongly preferred) or `.sh`; libraries
**must** have `.sh` and must not be executable.

---

## 2. Formatting

### Indentation
**Rule.** Indent 2 spaces. No tabs. The only exception is the body of `<<-`
tab-indented here-documents.

### Line length
**Rule.** Maximum line length is 80 characters. Long literal strings should
use here-docs or embedded newlines; long URLs/paths may sit alone on a line.

### Pipelines
**Rule.** If a pipeline fits on one line, keep it on one line; otherwise
split with the pipe `|` (or `||`/`&&`) at the **start** of the next line,
indented 2 spaces, using `\` for line continuation.

**GOOD**
```bash
command1 \
  | command2 \
  | command3 \
  | command4
```

### Control flow
**Rule.** Put `; then` and `; do` on the same line as `if`/`for`/`while`/
`until`/`select`; `else` on its own line; `fi`/`done` aligned with the
opening statement. Always include `in "$@"` explicitly in `for` loops even
when optional.

### Case statement
**Rule.** Indent alternatives by 2 spaces; for one-line alternatives use a
space after `)` and before `;;`; for multi-line alternatives put pattern,
actions, and `;;` on separate lines. **Avoid `;&` and `;;&` notations.**
Do **not** prefix patterns with an open parenthesis.

**GOOD**
```bash
case "${expression}" in
  a)
    variable="…"
    some_command "${variable}" "${other_expr}"
    ;;
  *)
    error "Unexpected expression '${expression}'"
    ;;
esac
```

**BAD**
```bash
case "${expression}" in
  (a)            # no leading paren
    variable="…" ;;
  a)             # ;;& and ;;& forbidden
    ...
  ;;&
esac
```

### Variable expansion
**Rule.** Prefer `${var}` over `$var` — with exceptions for single-character
shell specials (`$1`, `$?`, `$#`, `$@`, `$$`, `$!`). Brace-delimit multi-digit
positionals (`${10}`) and any case where adjacency could be ambiguous.

**BAD**
```bash
echo "$10$20$30"   # expanded as "${1}0${2}0${3}0", not "${10}..."
```

**Note.** Using braces in `${var}` is not a form of quoting. Double quotes
must be used as well.

---

## 3. Naming Conventions

### Function names
**Rule.** Lower-case, with underscores to separate words. Separate libraries
with `::`. Parentheses are required; the `function` keyword is optional but
must be used **consistently** within a project. Braces go on the same line
as the function name; no space between name and `()`.

**GOOD**
```bash
my_func() { … }
mypackage::my_func() { … }
```

**BAD**
```bash
function my_func ()  # mixed keyword + parens — pick one style
my_func ()           # space before () — Google says no space
```

### Variable names
**Rule.** Same as for function names — lower-case with underscores. Loop
variables should match the collection name.

### Constants / Environment / readonly
**Rule.** Constants and anything exported to the environment should be
**UPPER_SNAKE_CASE**, declared at the top of the file, with `readonly` or
`export` (preferred over `declare -r`/`-x`).

**GOOD**
```bash
readonly PATH_TO_FILES='/some/path'
declare -xr ORACLE_SID='PROD'
```

Constants may be assigned at runtime (e.g. from a command) but must be made
`readonly` immediately afterward.

### Source filenames
**Rule.** Lowercase, underscores if needed (`make_template`, not
`make-template`).

---

## 4. Quoting

**Rule.** Always quote strings containing variables, command substitutions,
spaces or shell meta characters, unless careful unquoted expansion is required
or it's a shell-internal integer.

Sub-rules verbatim from the guide:
- Use arrays for safe quoting of lists.
- Optionally quote shell-internal readonly integer specials: `$?`, `$#`, `$$`,
  `$!`. Prefer quoting named internal integers like `$PPID` for consistency.
- Never quote literal integers.
- Quote command substitutions, even when you expect integers.
- Prefer quoting words (as opposed to command options or paths).
- Use `"$@"` unless you have a specific reason to use `$*`.

**GOOD**
```bash
flag="$(some_command and its args "$@" 'quoted separately')"
grep -li Hugo /dev/null "$1"
mybinary "${FLAGS[@]}"
```

**BAD**
```bash
mybinary $(get_arguments)   # word-splits, globs
echo "$10$20$30"            # brace confusion
```

**Command substitution.** Use `$(command)` instead of backticks. Nested
backticks require `\` escaping; `$(…)` nests cleanly.

**Arithmetic quoting.** Use `(( … ))` or `$(( … ))`; never `$[ … ]`, `expr`,
or `let`.

---

## 5. Variable Expansion

**Rule.** Use parameter expansion in preference to external tools (`sed`,
`cut`, `expr`); prefer builtins.

**GOOD**
```bash
addition="$(( X + Y ))"
substitution="${string/#foo/bar}"        # replace 'foo' at start
if [[ "${string}" =~ foo:([0-9]+) ]]; then
  extraction="${BASH_REMATCH[1]}"
fi
```

**BAD**
```bash
addition="$(expr "${X}" + "${Y}")"
substitution="$(echo "${string}" | sed -e 's/^foo/bar/')"
```

### Common parameter expansions (extension — Google doesn't enumerate)

| Pattern              | Meaning                                                    |
|----------------------|------------------------------------------------------------|
| `${var:-default}`    | Use `default` if `var` is unset or empty (read-only)       |
| `${var:=default}`    | Assign `default` to `var` if unset or empty                |
| `${var:?error msg}`  | Print error and exit if unset or empty                     |
| `${var:+alt}`        | Use `alt` if `var` is set and non-empty                    |
| `${var#pattern}`     | Remove shortest match of `pattern` from front              |
| `${var##pattern}`    | Remove longest match from front                            |
| `${var%pattern}`     | Remove shortest match from end                             |
| `${var%%pattern}`    | Remove longest match from end                              |
| `${var/pat/repl}`    | Replace first match of `pat` with `repl`                   |
| `${var//pat/repl}`   | Replace all matches                                         |
| `${var^}` / `${var^^}` | Uppercase first char / all chars                         |
| `${var,}` / `${var,,}` | Lowercase first char / all chars                         |
| `${#var}`            | Length of `var`'s value                                    |
| `${!var}`            | Indirect expansion — value of variable whose name is in `var` |

---

## 6. Arrays

**Rule.** Bash arrays should be used to store lists of elements, to avoid
quoting complications — particularly for argument lists. Use **quoted
expansion** `"${array[@]}"`. Do **not** use single strings for multiple
arguments; do **not** use unquoted `$(ls …)` to populate arrays.

**GOOD**
```bash
declare -a flags
flags=(--foo --bar='baz')
flags+=(--greeting="Hello ${name}")
mybinary "${flags[@]}"
```

**BAD**
```bash
flags='--foo --bar=baz'
flags+=' --greeting="Hello world"'   # silently broken
mybinary ${flags}

declare -a files=($(ls /directory))  # word-splits, globs
mybinary $(get_arguments)             # same problem
```

**Rationale.** Arrays are the only safe way to store sequences of arbitrary
strings (including those with whitespace). Do **not** use arrays to fake more
complex data structures — at that point, switch languages.

### Associative arrays (bash 4+)

```bash
declare -A config
config[host]='example.com'
config[port]='443'

for key in "${!config[@]}"; do
  printf '%s = %s\n' "$key" "${config[$key]}"
done
```

### Empty arrays under `set -u`

On bash < 4.4, `"${arr[@]}"` on an empty array errors under `set -u`. Use
`${arr[@]+"${arr[@]}"}` as a portable guard, or require bash ≥ 4.4.

---

## 7. Loops & Conditionals

**Rule.** Prefer `[[ … ]]` over `[ … ]` / `test` / `/usr/bin/[`. `[[ … ]]`
prevents pathname expansion and word splitting, supports pattern matching
(`== f*`) and regex (`=~`). Use `==` (not `=`) for string equality; use
`(( … ))` for numeric comparison (not `<`/`>` inside `[[ ]]`, which is
lexicographical).

**GOOD**
```bash
if [[ "filename" =~ ^[[:alnum:]]+name ]]; then echo "Match"; fi
if [[ "${my_var}" == "some_string" ]]; then … fi
if [[ -z "${my_var}" ]]; then … fi       # prefer -z over == ""
if (( a < b )); then … fi
```

**BAD**
```bash
if [ "filename" == f* ]; then … fi   # pathname expansion; == unsupported in [
if [[ "${my_var}" > 3 ]]; then … fi  # lexicographical, not numeric
if [[ "${my_var}X" == "some_stringX" ]]; then … fi  # filler-char hack
if [[ "${my_var}" ]]; then … fi      # use -n explicitly
```

C-style `for` is fine: `for (( i=0; i<10; i++ )); do … ; done`. `while`/
`until` follow standard syntax with `; do` on the opening line.

### Always include `in "$@"`

Even though `for x; do` is equivalent to `for x in "$@"; do`, Google requires
the explicit form for clarity.

```bash
# GOOD
for arg in "$@"; do
  process "$arg"
done

# BAD (legal but discouraged)
for arg; do
  process "$arg"
done
```

---

## 8. Functions

**Rule.** Declare function-specific variables with `local`. **Declaration and
assignment must be separate statements when the assignment value is provided
by a command substitution**, because `local` masks the substitution's exit
code.

**GOOD**
```bash
my_func2() {
  local name="$1"
  local my_var
  my_var="$(my_func)"
  (( $? == 0 )) || return
}
```

**BAD**
```bash
my_func2() {
  local my_var="$(my_func)"   # $? is the exit code of 'local', always 0
  (( $? == 0 )) || return
}
```

**Function location.** Put all functions together below constants; only `set`
statements, includes, and constant declarations may precede them. A `main`
function is **required** for scripts long enough to contain at least one other
function; the last non-comment line must be `main "$@"`.

**Return vs exit.** Use `return` inside functions; reserve `exit` for
top-level script termination.

### Function documentation block

Any function not "both obvious and short" needs a header. Any function in a
library needs a header regardless. Use the documented block format:

```bash
#######################################
# Cleanup files from the backup directory.
# Globals:
#   BACKUP_DIR
#   ORACLE_SID
# Arguments:
#   None
# Outputs:
#   None
# Returns:
#   0 on success, non-zero on error.
#######################################
cleanup_backup() {
  …
}
```

---

## 9. Command Substitution

**Rule.** Use `$(command)` instead of backticks.

**GOOD**
```bash
var="$(command "$(command1)")"
```

**BAD**
```bash
var="`command \`command1\``"
```

**Rationale.** Nested backticks require escaping; `$(…)` is easier to read
and nests without modification. ShellCheck rule: SC2006.

---

## 10. Pipelines & Redirection

**Rule.** Standard operators: `|`, `>`, `>>`, `2>`, `&>`. Use process
substitution `<(...)` or `readarray` instead of piping into `while`, because
pipelines run the loop body in a subshell and variable mutations do not
propagate.

**GOOD**
```bash
last_line='NULL'
while read -r line; do
  [[ -n "${line}" ]] && last_line="${line}"
done < <(your_command)
echo "${last_line}"

readarray -t lines < <(your_command)
for line in "${lines[@]}"; do … ; done
```

**BAD**
```bash
your_command | while read -r line; do
  last_line="${line}"
done
echo "${last_line}"   # always 'NULL' — subshell exit lost the mutation
```

### Here-docs

- `<<EOF` — expands variables
- `<<'EOF'` — literal (no expansion)
- `<<-EOF` — strips leading **tabs** (the only permitted tab use)

---

## 11. Error Handling

**Rule.** All error messages go to STDERR. Always check return values, either
directly via `if ! cmd` or via `$?` / `PIPESTATUS`.

**GOOD**
```bash
err() {
  echo "[$(date +'%Y-%m-%dT%H:%M:%S%z')]: $*" >&2
}

if ! mv "${file_list[@]}" "${dest_dir}/"; then
  err "Unable to move ${file_list[*]} to ${dest_dir}"
  exit 1
fi
```

### PIPESTATUS

Capture immediately — any subsequent command (including `[`) overwrites it.

```bash
tar -cf - ./* | ( cd "${DIR}" && tar -xf - )
return_codes=( "${PIPESTATUS[@]}" )
if (( return_codes[0] != 0 )); then do_something; fi
```

### Recommended `set` flags (extension — Google doesn't mandate)

```bash
set -Eeuo pipefail
shopt -s inherit_errexit 2>/dev/null || true
```

See `references/error-handling-and-set.md` for the full table of `set` flags
and `trap` patterns.

---

## 12. Looping over find Output

**Rule.** Never iterate `for f in $(find …)` (whitespace-split); use
**null-delimited** iteration with `find -print0` and `read -r -d ''`.

**GOOD**
```bash
while IFS= read -r -d '' file; do
  something_with "${file}"
done < <(find . -type f -print0)

# Or, with readarray/mapfile (bash 4.4+):
mapfile -d '' files < <(find . -type f -print0)
for file in "${files[@]}"; do … ; done
```

**BAD**
```bash
for file in $(find . -type f); do … ; done   # breaks on spaces/newlines
```

### Wildcard expansion

Use an explicit path when doing wildcard expansion of filenames — `./*`,
not `*` — because filenames may begin with `-` and be parsed as options.

---

## 13. Logging Conventions

**Rule.** A function to print out error messages along with other status
information is recommended. Google shows one canonical pattern with timestamp
prefix and `>&2` redirection:

```bash
err() {
  echo "[$(date +'%Y-%m-%dT%H:%M:%S%z')]: $*" >&2
}
```

### Recommended logging helpers (extension)

```bash
log()  { printf '[INFO]    %s\n' "$*" >&2; }
warn() { printf '[WARNING] %s\n' "$*" >&2; }
err()  { printf '[ERROR]   %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }
```

Use `printf` over `echo` for portability — `echo -e` behavior varies across
implementations.

---

## 14. TODOs and Comments

### File header
**Rule.** Every file must have a top-level comment including a brief overview
of its contents. Copyright and author are optional.

### Function comments
**Rule.** Any function not "both obvious and short" needs a header. Any
function in a library needs a header regardless. (See the block format in
§8.)

### Implementation comments
**Rule.** Comment tricky, non-obvious, or important parts only. Don't comment
everything.

### TODOs
**Rule.** Format: `# TODO(name): description (bug ####)`. The string `TODO`
is always uppercase; the name/e-mail/identifier is the person with the best
context — "almost always your name".

**GOOD**
```bash
# TODO(mrmonkey): Handle the unlikely edge cases (bug ####)
```

**BAD**
```bash
# todo: fix later
# TODO: make this better
```

---

## 15. Strings — printf vs echo

**Rule (extension).** Use `printf` for any output requiring escapes or
formatting. Use single quotes for literal text. Google's `err` example uses
`echo`, but `printf` is more portable (echo flags vary across
implementations — `echo -e` is undefined in POSIX).

**GOOD**
```bash
echo 'Hello stranger, and well met. Earn lots of $$$'
echo "Process $$: Done making \$\$\$."
printf 'Failed: %s\n' "$msg" >&2
```

**BAD**
```bash
echo -e "Failed: $msg\n"          # -e is non-portable
echo "Hello $name, you have \$5"  # works but use single quotes if no interpolation
```

---

## 16. Calling Commands

**Rule.** Given the choice between invoking a shell builtin and invoking a
separate process, choose the builtin. Prefer parameter expansion over `sed`,
`$((…))` over `expr`, `[[ =~ ]]` over `grep` for inline tests.

To check whether a command exists, use `command -v foo` (POSIX, builtin) —
**not** `which foo`.

**GOOD**
```bash
if ! command -v aws >/dev/null 2>&1; then
  err "aws CLI is required"; exit 1
fi
```

**BAD**
```bash
if ! which aws >/dev/null 2>&1; then  # which is non-standard, external
  ...
fi
```

**Checking return values.** Always check return values and give informative
return values. Use `if ! cmd` for unpiped commands; use `PIPESTATUS` for
pipelines.

---

## 17. Here-Docs

**Rule.** Use here-documents for long literal strings (per the line-length
section). `<<-` may be used with **tab** indentation (the only permitted tab
use). `<<EOF` performs expansion; `<<'EOF'` is literal.

**GOOD**
```bash
cat <<END
I am an exceptionally long
string.
END

# Embedded newlines also ok:
long_string="I am an exceptionally
long string."

# Tab-indented, no expansion:
cat <<-'EOF'
        literal ${not_expanded} text
EOF
```

---

## 18. Arithmetic

**Rule.** Always use `(( … ))` or `$(( … ))` rather than `let` or `$[ … ]`
or `expr`. Never use `$[ … ]`, `expr`, or `let`. Within `(( … ))`, omit
`${var}` — write `i`, not `${i}`. Add a space after `((` and before `))`.
Declare integer variables with `local -i` or `declare -i` when possible.

**GOOD**
```bash
echo "$(( 2 + 2 )) is 4"
if (( a < b )); then … fi
(( i += 3 ))
local -i hundred="$(( 10 * 10 ))"
```

**BAD**
```bash
i=$[2 * 10]          # deprecated, non-portable
let i="2 + 2"        # subject to globbing/word-splitting
i=$( expr 4 + 4 )    # external process, slow, error-prone quoting
```

**Caveat.** Avoid using `(( … ))` as a standalone statement when its
expression might evaluate to zero — particularly with `set -e` enabled.
`set -e; i=0; (( i++ ))` exits the shell because `(( i++ ))` returns 1 when
`i` was 0. Use `(( ++i ))` or `i=$(( i + 1 ))` instead.

---

## 19. Internal vs External Commands

**Rule.** Prefer the use of builtins such as the Parameter Expansion
functionality provided by bash as it's more efficient, robust, and portable
(especially when compared to things like `sed`).

| Use                                              | Avoid                                                        |
|--------------------------------------------------|--------------------------------------------------------------|
| `addition="$(( X + Y ))"`                        | `addition="$(expr "${X}" + "${Y}")"`                         |
| `substitution="${string/#foo/bar}"`              | `substitution="$(echo "${string}" \| sed -e 's/^foo/bar/')"` |
| `[[ "${string}" =~ foo:([0-9]+) ]]` + `BASH_REMATCH[1]` | `extraction="$(echo "${string}" \| sed -e 's/foo:\([0-9]\)/\1/')"` |
| `${var^^}`                                       | `"$(echo "${var}" \| tr 'a-z' 'A-Z')"`                       |
| `command -v foo`                                 | `which foo`                                                  |
| `grep -E` / `grep -F`                            | `egrep` / `fgrep` (deprecated)                               |
| `mapfile -t arr < <(cmd)`                        | `arr=($(cmd))` (word-splits)                                 |

**Aliases.** Aliases should be avoided in scripts. Functions provide a
superset of functionality.

---

## 20. Common Pitfalls & Anti-Patterns

What Google explicitly forbids:

1. `#!/bin/sh` for new scripts — bash is the only permitted shell.
2. `/bin/bash -flags` in shebang — set options via `set` in the body.
3. SUID/SGID on shell scripts.
4. Tabs for indentation — 2 spaces only (except `<<-` here-doc bodies).
5. Backticks `` `…` `` — use `$(…)`.
6. `[ … ]` for new code — use `[[ … ]]`.
7. `=` for equality — use `==` inside `[[ ]]`.
8. `<`/`>` for numeric comparison in `[[ ]]` — use `(( ))`.
9. Filler characters like `"${var}X" == "valX"` — use `-z`/`-n` or `== ""`.
10. `$[ … ]`, `expr`, `let` for arithmetic — use `(( … ))`.
11. Bare `*` for wildcard expansion — use `./*`.
12. `eval` — "should be avoided" (treat as high-severity finding).
13. Aliases in scripts — use functions.
14. `;&` and `;;&` in `case` statements.
15. Open-parenthesis patterns in `case` — `a)` not `(a)`.
16. `local var="$(cmd)"` — masks exit code; split declaration and assignment.
17. Piping to `while` when variables need to propagate — use process substitution.
18. Strings for argument lists — use arrays.
19. Unquoted `$(ls …)` to populate arrays — word-splits; use `mapfile`/`readarray` or globs.
20. External commands for trivial operations — prefer builtins.
21. Hidden executable code between functions — keep functions together near the top.
22. `for var in $(...)` over command output — splits on whitespace, not lines.

---

## Top 20 ShellCheck Rules Aligned with Google

| #  | Code       | One-line meaning                                                   | Google section            |
|----|------------|--------------------------------------------------------------------|---------------------------|
| 1  | **SC2086** | Double-quote to prevent globbing/word splitting                   | Quoting                   |
| 2  | **SC2046** | Quote this command substitution to prevent word splitting          | Quoting                   |
| 3  | **SC2155** | Declare and assign separately to avoid masking return values       | Use Local Variables       |
| 4  | **SC2034** | Variable appears unused; verify or export it                       | Use Local Variables       |
| 5  | **SC2006** | Use `$(...)` instead of legacy backticks                           | Command Substitution      |
| 6  | **SC2004** | Use `$((..))` instead of `${..}` for arithmetic                    | Arithmetic                |
| 7  | **SC2292** | Use `[[ ]]` instead of `[ ]`                                       | Test, `[ ]`, and `[[ ]]`  |
| 8  | **SC2236** | Use `-z` instead of `! -n` (or vice versa — pick one)              | Testing Strings           |
| 9  | **SC2248** | Double-quote array expansions to prevent globbing                  | Arrays                    |
| 10 | **SC2207** | Prefer `mapfile`/`read -a` to split command output into an array   | Arrays                    |
| 11 | **SC2128** | Expanding an array without an index gives the first element only   | Arrays                    |
| 12 | **SC2013** | Don't iterate over `ls` output; use globs or `find`                | Wildcard Expansion        |
| 13 | **SC2230** | Use `command -v foo` instead of `which foo`                        | Calling Commands          |
| 14 | **SC2310** | Set `-o pipefail` to detect pipeline failures                      | Checking Return Values    |
| 15 | **SC2311** | `set -e` is in effect; failing commands in `$(...)` exit the shell | Arithmetic / set -e       |
| 16 | **SC2268** | Avoid x-prefix in comparisons (`x"$var" = x"val"`)                 | Testing Strings           |
| 17 | **SC2001** | Use `${var//search/replace}` instead of `sed`                      | Builtin vs External       |
| 18 | **Style**  | Use `${var^^}` instead of `tr` for uppercasing                     | Builtin vs External       |
| 19 | **Style**  | Use `-v varname` to check if variable is set (with `set -u`)       | Testing Strings           |
| 20 | **SC2230** | Use `command -v` to check for a command's existence                | Calling Commands          |

---

*End of Google Shell Style Guide rules reference.*
