# Formatting & Quoting — Deep Reference

> Companion to `google-style-rules.md`. This file goes deeper on the rules
> that produce the most ShellCheck warnings and the most bugs in practice.

## Table of Contents

1. [Indentation](#1-indentation)
2. [Line length](#2-line-length)
3. [Pipeline splitting](#3-pipeline-splitting)
4. [Control flow spacing](#4-control-flow-spacing)
5. [Case statement formatting](#5-case-statement-formatting)
6. [Quoting — the demon inside Bash](#6-quoting--the-demon-inside-bash)
7. [Variable expansion forms](#7-variable-expansion-forms)
8. [Word splitting and globbing](#8-word-splitting-and-globbing)
9. [Strings — single vs double vs dollar](#9-strings--single-vs-double-vs-dollar)
10. [printf vs echo](#10-printf-vs-echo)
11. [Here-docs and here-strings](#11-here-docs-and-here-strings)
12. [shfmt Google preset](#12-shfmt-google-preset)

---

## 1. Indentation

**Rule.** 2 spaces. No tabs. The only exception is the body of `<<-` here-documents.

**Why.** Mixing tabs and spaces breaks `shfmt` formatting and causes subtle
diff noise. Two spaces is small enough to fit nested blocks in 80 columns but
large enough to read.

**GOOD**
```bash
if [[ -f "$file" ]]; then
  while read -r line; do
    process "$line"
  done < "$file"
fi
```

**BAD**
```bash
if [[ -f "$file" ]]; then
	while read -r line; do     # tab!
		process "$line"
	done < "$file"
fi
```

**How to fix.** Run `shfmt -i 2 -ci -bn -w file.sh`. Or in your editor,
configure "indent with 2 spaces" for shell files.

---

## 2. Line length

**Rule.** Maximum 80 characters. Long literal strings use here-docs or
embedded newlines. Long URLs/paths may sit alone on a line.

**Why.** 80 columns fits in side-by-side diffs, terminal splits, code review
tools, and GitHub's default view.

**GOOD**
```bash
# Long URL on its own line — acceptable
docs_url="https://google.github.io/styleguide/shellguide.html"

# Long string as here-doc
cat <<EOF
This is an exceptionally long string that would otherwise exceed the 80 column
limit. Using a here-doc keeps the code readable and the diff clean.
EOF

# Long command split at logical points
rsync \
  --archive \
  --delete \
  --human-readable \
  --partial \
  --rsh="ssh -p 2222" \
  /source/ user@host:/dest/
```

**BAD**
```bash
rsync --archive --delete --human-readable --partial --rsh="ssh -p 2222" /source/ user@host:/dest/   # 90+ chars
```

---

## 3. Pipeline splitting

**Rule.** If a pipeline fits on one line, keep it on one line; otherwise
split with the pipe `|` (or `||`/`&&`) at the **start** of the next line,
indented 2 spaces, using `\` for line continuation.

**Why.** Leading operators make the pipeline scannable — the reader sees
immediately that the line is a continuation of a pipeline, not a new
command.

**GOOD**
```bash
# Fits on one line
curl -s "$url" | jq '.items[]'

# Doesn't fit — split with leading |
curl -s "$url" \
  | jq '.items[]' \
  | sort \
  | uniq -c \
  | sort -rn

# Logical AND/OR also lead
[[ -f "$file" ]] \
  && process "$file" \
  || warn "missing: $file"
```

**BAD**
```bash
# Trailing | is harder to scan
curl -s "$url" |
  jq '.items[]' |
  sort |
  uniq -c |
  sort -rn
```

**shfmt flag.** `-bn` / `--binary-next-line` enforces this.

---

## 4. Control flow spacing

**Rule.** Put `; then` and `; do` on the same line as `if`/`for`/`while`/
`until`/`select`; `else` on its own line; `fi`/`done` aligned with the
opening statement.

**GOOD**
```bash
if [[ -f "$file" ]]; then
  process "$file"
else
  warn "missing: $file"
fi

for arg in "$@"; do
  process "$arg"
done

while (( $# )); do
  case "$1" in
    -h) usage; exit 0 ;;
    *)  break ;;
  esac
  shift
done
```

**BAD**
```bash
if [[ -f "$file" ]]
then                  # then on its own line — Google says no
  process "$file"
fi

for arg in "$@"; do process "$arg"; done   # one-liner with body — too dense
```

---

## 5. Case statement formatting

**Rule.** Indent alternatives by 2 spaces; for one-line alternatives use a
space after `)` and before `;;`; for multi-line alternatives put pattern,
actions, and `;;` on separate lines. **Avoid `;&` and `;;&` notations.** Do
**not** prefix patterns with an open parenthesis.

**GOOD — multi-line**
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

**GOOD — one-line**
```bash
case "$1" in
  -h|--help) usage; exit 0 ;;
  -v|--verbose) set -x ;;
  *) err "Unknown: $1"; exit 2 ;;
esac
```

**BAD**
```bash
case "$1" in
  (-h)         # leading paren forbidden
    usage; exit 0
  ;;&          # ;;& forbidden
  *)
    ...
  ;;
esac
```

**shfmt flag.** `-ci` / `--case-indent` indents the case alternatives.

---

## 6. Quoting — the demon inside Bash

> "Use more quotes! Word splitting and globbing are the demon inside Bash."
> — Greg's Wiki

**Rule.** Always quote strings containing variables, command substitutions,
spaces or shell meta characters, unless careful unquoted expansion is required
or it's a shell-internal integer.

### When you MUST quote

- Variable expansions: `"${var}"`
- Command substitutions: `"$(cmd)"`
- Array expansions: `"${arr[@]}"`, `"${arr[*]}"`
- Positional parameters: `"$1"`, `"$@"`, `"$#"` (the last optional but recommended)
- Any string containing spaces or shell metacharacters

### When quoting is OPTIONAL (but recommended for consistency)

- Shell-internal readonly integers: `$?`, `$#`, `$$`, `$!`
- Named integers like `$PPID`, `$RANDOM`, `$SECONDS`

### When quoting is WRONG

- Literal integers: `[[ $count -gt 5 ]]` not `[[ "$count" -gt 5 ]]`
- Inside `(( ))`: `(( i + 1 ))` not `(( "${i}" + 1 ))`
- The right-hand side of `=~` (it must be unquoted to be a regex)

### The `$@` vs `"$@"` distinction

```bash
# BAD — $@ unquoted splits on spaces
set -- "a b" "c d"
for arg in $@; do echo "[$arg]"; done
# Output:
# [a]
# [b]
# [c]
# [d]

# GOOD — "$@" preserves each arg as one unit
for arg in "$@"; do echo "[$arg]"; done
# Output:
# [a b]
# [c d]
```

### The `${arr[@]}` vs `"${arr[@]}"` distinction

```bash
arr=("a b" "c d")

# BAD — unquoted, word-splits each element
for x in ${arr[@]}; do echo "[$x]"; done
# [a]
# [b]
# [c]
# [d]

# GOOD — quoted, preserves each element
for x in "${arr[@]}"; do echo "[$x]"; done
# [a b]
# [c d]
```

### Use `"$@"` not `$*`

`"$@"` expands to N separate quoted args. `"$*"` expands to one string with
all args joined by the first char of `IFS` (usually space). Almost always you
want `"$@"`.

---

## 7. Variable expansion forms

**Rule.** Prefer `${var}` over `$var` — with exceptions for single-character
shell specials (`$1`, `$?`, `$#`, `$@`, `$$`, `$!`).

### The adjacency problem

```bash
# BAD — $10 is parsed as ${1}0, not ${10}
echo "$10$20$30"      # expands to "${1}0${2}0${3}0"

# GOOD — braces disambiguate
echo "${10}${20}${30}"
```

### When braces are required

- Multi-digit positionals: `${10}`, `${11}`
- Adjacent text: `"${var}_suffix"`, `"${var}.txt"`
- Parameter expansion: `${var:-default}`, `${var//a/b}`, `${var^^}`

### When braces are optional but recommended

- Any variable name longer than 1 char: `${file}` over `$file`

### The full parameter expansion table

| Pattern              | Meaning                                                    |
|----------------------|------------------------------------------------------------|
| `${var}`             | Value of `var` (use this)                                  |
| `${#var}`            | Length of `var`'s value                                    |
| `${var:-default}`    | Use `default` if `var` is unset or empty (read-only)       |
| `${var:=default}`    | Assign `default` to `var` if unset or empty                |
| `${var:?error msg}`  | Print error and exit if unset or empty                     |
| `${var:+alt}`        | Use `alt` if `var` is set and non-empty                    |
| `${var:-}`           | Empty default — protects against `set -u` errors           |
| `${var#pattern}`     | Remove shortest match of `pattern` from front              |
| `${var##pattern}`    | Remove longest match from front                            |
| `${var%pattern}`     | Remove shortest match from end                             |
| `${var%%pattern}`    | Remove longest match from end                              |
| `${var/pat/repl}`    | Replace first match of `pat` with `repl`                   |
| `${var//pat/repl}`   | Replace all matches                                         |
| `${var/#pat/repl}`   | Replace `pat` only if at start                             |
| `${var/%pat/repl}`   | Replace `pat` only if at end                               |
| `${var^}` / `${var^^}` | Uppercase first char / all chars                         |
| `${var,}` / `${var,,}` | Lowercase first char / all chars                         |
| `${!var}`            | Indirect expansion — value of variable whose name is in `var` |
| `${!arr[@]}`         | All keys of associative array `arr`                        |

---

## 8. Word splitting and globbing

Two things happen to unquoted expansions:

1. **Word splitting** — the value is split on `IFS` (default: space/tab/newline)
2. **Pathname expansion** (globbing) — `*`, `?`, `[...]` are expanded against
   the filesystem

### Demonstration

```bash
file="my document.txt"

# BAD — splits into "my" "document.txt", then globs
cp $file /backup/         # cp: cannot stat 'my': No such file or directory

# GOOD — quoted, single argument
cp "$file" /backup/
```

### The `IFS=$'\n\t'` defense

Setting `IFS` to newline+tab (instead of default space-tab-newline) means
unquoted expansions split on newlines and tabs but NOT spaces. This is
defense-in-depth: even if you forget to quote, you don't get word-split on
spaces.

```bash
set -euo pipefail
IFS=$'\n\t'
```

**Caveat.** `IFS=$'\n\t'` changes how `read` parses input by default. Always
set `IFS=` explicitly when you need word-splitting in `read`:

```bash
IFS=' ' read -ra parts <<< "a b c"
```

---

## 9. Strings — single vs double vs dollar

| Quote type        | Example              | Behavior                                       |
|-------------------|----------------------|------------------------------------------------|
| Single quotes     | `'literal $var'`     | No interpolation, no escape (except `'`)       |
| Double quotes     | `"interp $var"`      | `$var`, `$(...)`, `${...}`, `\n`, `\\` expand  |
| Dollar-single     | `$'line\nbreak'`     | ANSI-C escapes (`\n`, `\t`, `\e`)              |
| Dollar-double     | `$"translated"`      | Locale-translated (rarely used)                |

**GOOD**
```bash
echo 'Hello stranger, and well met. Earn lots of $$$'
echo "Process $$: Done making \$\$\$."
greeting=$'Hello\nWorld'              # literal newline
```

**BAD**
```bash
echo "Hello stranger, and well met. Earn lots of $$$"  # $$ expands to PID!
echo 'Process $$: Done'                                # $$ literal — confusing
```

---

## 10. printf vs echo

**Rule (extension).** Use `printf` for any output requiring escapes or
formatting. `echo` is fine for plain literal strings without escapes.

**Why.** `echo -e` and `echo -n` behavior varies across implementations
(builtin, /bin/echo, BSD echo, GNU echo). POSIX leaves `echo`'s handling of
backslashes implementation-defined. `printf` format strings are portable.

**GOOD**
```bash
printf 'Failed: %s\n' "$msg" >&2
printf '%-20s %5d\n' "$name" "$count"
printf 'Progress: %d%%\n' "$pct"
```

**BAD**
```bash
echo -e "Failed: $msg"          # -e non-portable
echo "Progress: ${pct}%"        # works but echo flags vary
```

### Common printf recipes

```bash
# Print to stderr
printf 'Error: %s\n' "$msg" >&2

# Print without newline
printf 'Working...'

# Print a literal % (escape with %)
printf '%d%% complete\n' "$pct"

# Print a table
printf '%-20s | %s\n' "Name" "Email"
printf '%-20s | %s\n' "----" "-----"
printf '%-20s | %s\n' "$name" "$email"

# Print an array, one per line
printf '%s\n' "${arr[@]}"
```

---

## 11. Here-docs and here-strings

### Here-doc variants

| Form        | Example         | Behavior                                  |
|-------------|-----------------|-------------------------------------------|
| `<<EOF`     | `cat <<EOF`     | Expands `$var`, `$(...)`                  |
| `<<'EOF'`   | `cat <<'EOF'`   | Literal — no expansion                    |
| `<<-EOF`    | `cat <<-EOF`    | Strips leading tabs (NOT spaces!)         |
| `<<\EOF`    | `cat <<\EOF`    | Same as `<<'EOF'` — literal               |

**GOOD**
```bash
# With expansion
cat <<EOF
Hello, ${USER}.
Today is $(date +%A).
EOF

# Literal (no expansion)
cat <<'EOF'
To escape a dollar sign, write: \$var
To run a subshell, write: $(cmd)
EOF

# Tab-indented (use tabs in the body, not spaces!)
if [[ -n "$msg" ]]; then
	cat <<-EOF
		Message: ${msg}
	EOF
fi
```

**BAD**
```bash
# Indented with spaces — <<- won't strip them
cat <<-EOF
    Message: ${msg}
    EOF
```

### Here-strings

```bash
# Pass a string as stdin to a command
grep 'pattern' <<< "$text"

# Useful for read
read -ra parts <<< "a b c d"
```

---

## 12. shfmt Google preset

The canonical Google-style preset is:

```bash
shfmt -i 2 -ci -bn
```

| Flag | Long form              | Effect                                           |
|------|------------------------|--------------------------------------------------|
| `-i 2` | `--indent 2`         | Indent with 2 spaces                             |
| `-ci`  | `--case-indent`      | Indent case alternatives                         |
| `-bn`  | `--binary-next-line` | Binary ops (`&&`, `\|`) may start a line         |

### Optional extras (not in Google preset)

| Flag | Long form              | Effect                                           |
|------|------------------------|--------------------------------------------------|
| `-sr` | `--space-redirects`   | Space after redirect: `> file` not `>file`       |
| `-s`  | `--simplify`          | Simplify (e.g. remove redundant quotes)          |
| `-fn` | `--func-next-line`    | Function opening brace on separate line          |
| `-kp` | `--keep-padding`      | DEPRECATED — keep column alignment               |
| `-mn` | `--minify`            | Minify (for production builds)                   |

### Common invocations

```bash
# Format all .sh files in place, recursively
shfmt -i 2 -ci -bn -l -w .

# CI: show diff of what would change, fail if any
shfmt -i 2 -ci -bn -d .

# Use EditorConfig (no parser/printer flags — reads .editorconfig)
shfmt -w .

# Just list files that need formatting
shfmt -i 2 -ci -bn -l .

# Pipe stdin
cat script.sh | shfmt -i 2 -ci -bn
```

### EditorConfig equivalent

```
[*.sh]
indent_style = space
indent_size = 2
shell_variant = bash
simplify = true
binary_next_line = true
switch_case_indent = true

[*.bats]
indent_style = space
indent_size = 2
shell_variant = bats
```

---

## Quick checklist

- [ ] 2-space indent, no tabs (except `<<-` bodies)
- [ ] Lines ≤ 80 chars; long strings in here-docs
- [ ] Pipelines split with leading `|`
- [ ] `; then` / `; do` on same line as keyword
- [ ] Case alternatives indented 2 spaces; no `;&` / `;;&`; no leading `(`
- [ ] Every expansion quoted: `"${var}"`, `"$(cmd)"`, `"${arr[@]}"`
- [ ] `"$@"` not `$*` or unquoted `$@`
- [ ] `${var}` not `$var` (except single-char specials)
- [ ] `printf` over `echo -e` for escapes
- [ ] `<<'EOF'` for literal here-docs; `<<-EOF` with tabs only

---

*End of formatting & quoting reference.*
