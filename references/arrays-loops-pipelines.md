# Arrays, Loops, and Pipelines — Deep Reference

> The most common bugs in bash scripts come from mishandling lists of things.
> This file shows the safe patterns.

## Table of Contents

1. [Arrays — when and how](#1-arrays--when-and-how)
2. [Indexed arrays](#2-indexed-arrays)
3. [Associative arrays (bash 4+)](#3-associative-arrays-bash-4)
4. [Iterating arrays safely](#4-iterating-arrays-safely)
5. [For loops](#5-for-loops)
6. [While and until loops](#6-while-and-until-loops)
7. [C-style for loops](#7-c-style-for-loops)
8. [Iterating `find` output safely](#8-iterating-find-output-safely)
9. [Process substitution `<(...)` and `>(...)`](#9-process-substitution--and-)
10. [Pipelines vs process substitution](#10-pipelines-vs-process-substitution)
11. [Reading files line by line](#11-reading-files-line-by-line)
12. [Conditionals — `[[ ]]`, `(( ))`, `case`](#12-conditionals----and-case)
13. [bash 3.2 (macOS) workarounds](#13-bash-32-macos-workarounds)

---

## 1. Arrays — when and how

**Rule.** Use arrays for any list of strings. Never use space-delimited
strings as argument lists — they break on filenames with spaces.

**GOOD**
```bash
files=("/path/one" "/path/two" "/path/three")
for f in "${files[@]}"; do
  process "$f"
done
```

**BAD**
```bash
files="/path/one /path/two /path/three"
for f in $files; do
  process "$f"
done
```

### When NOT to use arrays

- A single value (just use a variable)
- A key-value lookup (use an associative array, bash 4+)
- A complex data structure (switch to Python/Go/etc.)

> Google: "Do not use arrays to fake more complex data structures — at that
> point, switch languages."

---

## 2. Indexed arrays

### Declaration

```bash
# Explicit declaration (optional but clearer)
declare -a files

# Declaration with initial values
files=("/a" "/b" "/c")

# Append
files+=("/d" "/e")

# Assignment by index
files[5]="/f"
```

### Access

```bash
# All elements, quoted (USE THIS)
"${files[@]}"

# All elements as single string (rarely what you want)
"${files[*]}"

# Specific element
"${files[0]}"        # first
"${files[-1]}"       # last (bash 4.3+)

# Number of elements
"${#files[@]}"

# Indices
"${!files[@]}"
```

### Iteration

```bash
# By value (most common)
for f in "${files[@]}"; do
  echo "$f"
done

# By index
for i in "${!files[@]}"; do
  echo "[$i] = ${files[$i]}"
done

# C-style (when you need the index AND the value)
for (( i=0; i < ${#files[@]}; i++ )); do
  echo "[$i] = ${files[$i]}"
done
```

### Removing elements

```bash
# Remove by index
unset 'files[2]'     # leaves a gap — ${#files[@]} decreases, but indices skip 2

# Re-compact (reindex)
files=("${files[@]}")

# Remove pattern from value (does NOT remove the element, just empties the matching part)
files=("${files[@]/pattern_to_remove}")  # removes matches from each element
# To remove whole elements matching a pattern:
for i in "${!files[@]}"; do
  [[ "${files[$i]}" == "remove_me" ]] && unset 'files[$i]'
done
files=("${files[@]}")
```

---

## 3. Associative arrays (bash 4+)

### Declaration

```bash
declare -A config

# Initial assignment
config=(
  [host]="example.com"
  [port]="443"
  [timeout]="30"
)

# Add more
config[retries]="3"
```

### Access

```bash
"${config[host]}"        # value for key 'host'
"${!config[@]}"          # all keys
"${config[@]}"           # all values
"${#config[@]}"          # number of entries
```

### Iteration

```bash
for key in "${!config[@]}"; do
  printf '%s = %s\n' "$key" "${config[$key]}"
done
```

### Check if key exists

```bash
if [[ -v config[host] ]]; then
  echo "host is set"
fi
```

### Caveats

- Keys are arbitrary strings (no need to quote unless they contain special chars)
- Iteration order is **not** preserved (it's a hash table)
- Cannot be exported to the environment
- `${config}` (without subscript) is the same as `${config[0]}` — almost
  certainly a bug if you expected the whole map

---

## 4. Iterating arrays safely

### The golden rule: always quote `"${arr[@]}"`

```bash
arr=("a b" "c d" "e f")

# BAD — unquoted, splits each element on spaces
for x in ${arr[@]}; do echo "[$x]"; done
# Output: [a] [b] [c] [d] [e] [f]

# GOOD — quoted, preserves each element
for x in "${arr[@]}"; do echo "[$x]"; done
# Output: [a b] [c d] [e f]
```

### Empty array under `set -u`

On bash < 4.4, `"${arr[@]}"` on an empty array errors under `set -u`. Use the
portable guard:

```bash
for x in ${arr[@]+"${arr[@]}"}; do
  ...
done
```

Or require bash ≥ 4.4 in your shebang comment / README.

### Passing arrays to functions

You can't pass an array directly — you have to pass by name and use indirect
expansion, or pass the elements as positional args:

```bash
# Option 1: pass elements as positional args (preferred for small arrays)
process_files() {
  for f in "$@"; do
    echo "Processing: $f"
  done
}
process_files "${files[@]}"

# Option 2: pass by name (for large arrays, avoids copying)
process_array_by_name() {
  local -n arr_ref=$1    # nameref (bash 4.3+)
  for x in "${arr_ref[@]}"; do
    echo "$x"
  done
}
process_array_by_name files
```

---

## 5. For loops

### Iterating positional params

```bash
# GOOD — explicit
for arg in "$@"; do
  process "$arg"
done

# GOOD — C-style if you need the index
for (( i=1; i <= $#; i++ )); do
  echo "arg $i: ${!i}"    # indirect expansion for ${$i}
done
```

### Iterating a glob

```bash
# GOOD — glob expands safely (each filename is one item)
for f in *.txt; do
  [[ -e "$f" ]] || continue   # handle case where glob matches nothing
  process "$f"
done

# GOOD — explicit path (handles leading-dash filenames)
for f in ./*.txt; do
  [[ -e "$f" ]] || continue
  process "$f"
done
```

### Iterating a range

```bash
# GOOD — C-style
for (( i=1; i <= 10; i++ )); do
  echo "$i"
done

# BAD — seq is an external command
for i in $(seq 1 10); do
  echo "$i"
done

# BAD — brace expansion is fine but static
for i in {1..10}; do
  echo "$i"
done
# (Cannot use a variable: {1..$N} does NOT expand)
```

### Iterating with an index

```bash
arr=("a" "b" "c")

for i in "${!arr[@]}"; do
  printf '%d: %s\n' "$i" "${arr[$i]}"
done
```

---

## 6. While and until loops

### Reading lines from a file

```bash
# GOOD — handles spaces, backslashes, etc.
while IFS= read -r line; do
  process "$line"
done < "$file"

# BAD — read without -r mangles backslashes; IFS not set may trim leading space
while read line; do
  process "$line"
done < "$file"
```

### Reading from a command

```bash
# GOOD — process substitution (variable mutations persist)
while IFS= read -r line; do
  count=$(( count + 1 ))
done < <(find . -type f)

echo "$count"   # correct count
```

```bash
# BAD — pipeline runs the while body in a subshell (mutations lost)
find . -type f | while IFS= read -r line; do
  count=$(( count + 1 ))
done

echo "$count"   # always 0!
```

### Until loop

```bash
# Retry until success
attempts=0
until command_that_may_fail; do
  (( ++attempts ))
  (( attempts >= 5 )) && { err "giving up after 5 attempts"; exit 1; }
  sleep 1
done
```

### Infinite loop with break

```bash
while true; do
  output="$(some_command)"
  [[ "$output" == "done" ]] && break
  sleep 5
done
```

---

## 7. C-style for loops

```bash
for (( i=0; i<10; i++ )); do
  echo "$i"
done

# Multiple variables
for (( i=0, j=10; i<10; i++, j-- )); do
  printf '%d %d\n' "$i" "$j"
done
```

### The `(( i++ ))` trap (with `set -e`)

```bash
set -e
for (( i=0; i<10; i++ )); do   # SAFE — for-loop context
  echo "$i"
done

# But this exits the shell:
i=0
(( i++ ))    # returns 1 if i was 0, triggering set -e
```

**Fix:** Use `(( ++i ))` or `i=$(( i + 1 ))` outside loop contexts.

---

## 8. Iterating `find` output safely

**Rule.** Never iterate `for f in $(find ...)`. Use null-delimited iteration.

### The safe pattern

```bash
while IFS= read -r -d '' file; do
  process "$file"
done < <(find . -type f -print0)
```

### With `mapfile` (bash 4.4+)

```bash
mapfile -d '' -t files < <(find . -type f -print0)
for file in "${files[@]}"; do
  process "$file"
done
```

### Why `-print0` and `-d ''`?

Filenames can contain:
- Spaces (`my document.txt`)
- Newlines (`file\nwith\nnewlines.txt`)
- Quotes (`it's.txt`)
- Leading dashes (`-weird.txt`)

`-print0` separates filenames with NUL bytes (`\0`), which cannot appear in
filenames. `read -d ''` reads until NUL.

### Filtering `find` results

```bash
# Find all .py files modified in last 7 days, excluding .venv
while IFS= read -r -d '' file; do
  process "$file"
done < <(find . -name '*.py' -mtime -7 -not -path './.venv/*' -print0)
```

### Using `find -exec` instead

For simple cases, `find -exec` is even cleaner:

```bash
find . -name '*.py' -exec python -m py_compile {} +
```

The `+` form batches multiple files into one command invocation (faster than
`\;` which runs once per file).

---

## 9. Process substitution `<(...)` and `>(...)`

Process substitution runs a command and connects its stdin/stdout to a
file descriptor that looks like `/dev/fd/63`. Useful for:

### Feeding a loop without losing variables

```bash
while IFS= read -r line; do
  count=$(( count + 1 ))
done < <(command_that_outputs_lines)

echo "$count"   # correct — loop runs in current shell
```

### Comparing two command outputs

```bash
diff <(command_a) <(command_b)
```

### Feeding multiple inputs to a command

```bash
# Join two files on a common key
join -1 1 -2 2 <(sort file_a) <(sort file_b)
```

### Writing to multiple destinations

```bash
command > >(gzip > out.gz) > >(wc -l > count.txt)
```

### When NOT to use process substitution

- When you need the loop body to run in a subshell (rare)
- On systems where `/dev/fd` is not available (very rare — Linux and macOS both have it)

---

## 10. Pipelines vs process substitution

### Pipeline — body runs in subshell

```bash
cmd | while read -r line; do
  variables="$variables $line"   # LOST when while exits
done
echo "$variables"   # empty
```

### Process substitution — body runs in current shell

```bash
while read -r line; do
  variables="$variables $line"   # PERSISTS
done < <(cmd)
echo "$variables"   # has all lines
```

### When the pipeline form is fine

If you don't need to mutate outer variables, pipelines are fine and arguably
cleaner:

```bash
cmd | grep pattern | sort | uniq -c
```

---

## 11. Reading files line by line

### The canonical safe pattern

```bash
while IFS= read -r line; do
  process "$line"
done < "$file"
```

### Why each flag?

| Flag     | Why                                                              |
|----------|------------------------------------------------------------------|
| `IFS=`   | Don't trim leading/trailing whitespace                           |
| `-r`     | Don't mangle backslashes (so `\\` stays `\\`, not `\`)           |
| `< file` | Redirect file to stdin (more reliable than `cat file \|`)       |

### Reading with field splitting

```bash
# CSV-like: name,email,age
while IFS=, read -r name email age; do
  printf 'Name: %s, Age: %s\n' "$name" "$age"
done < "$file"
```

### Reading into an array

```bash
# Split on whitespace
while read -ra parts; do
  echo "First: ${parts[0]}, Last: ${parts[-1]}"
done < "$file"
```

### Reading the whole file at once

```bash
# Into a single string (preserves newlines)
content="$(< "$file")"

# Into an array, one line per element
mapfile -t lines < "$file"
# or: readarray -t lines < "$file"  (synonym)
```

### Skipping comments and blanks

```bash
while IFS= read -r line; do
  # Skip blank lines
  [[ -z "$line" ]] && continue
  # Skip comments
  [[ "$line" =~ ^[[:space:]]*# ]] && continue
  process "$line"
done < "$file"
```

---

## 12. Conditionals — `[[ ]]`, `(( ))`, `case`

### `[[ ]]` for string/file tests

```bash
# String equality (use ==, not =)
if [[ "$name" == "Alice" ]]; then ... fi

# Pattern matching (glob)
if [[ "$file" == *.txt ]]; then ... fi

# Regex matching
if [[ "$email" =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]]; then
  echo "valid email"
fi

# Capture regex groups
if [[ "$line" =~ ^([a-z]+):([0-9]+)$ ]]; then
  echo "key: ${BASH_REMATCH[1]}, value: ${BASH_REMATCH[2]}"
fi

# File tests
[[ -f "$file" ]]      # exists and is regular file
[[ -d "$dir" ]]       # exists and is directory
[[ -r "$file" ]]      # readable
[[ -w "$file" ]]      # writable
[[ -x "$file" ]]      # executable
[[ -s "$file" ]]      # exists and non-empty
[[ -e "$path" ]]      # exists (any type)
[[ -L "$link" ]]      # is symlink
[[ "$f1" -nt "$f2" ]] # f1 newer than f2
[[ "$f1" -ot "$f2" ]] # f1 older than f2

# Variable tests
[[ -z "$var" ]]       # empty
[[ -n "$var" ]]       # non-empty
[[ -v VARNAME ]]      # variable is set (bash 4.2+)
```

### `(( ))` for arithmetic

```bash
if (( count > 5 )); then ... fi
if (( i % 2 == 0 )); then echo "even"; fi
(( attempts++ ))       # CAREFUL with set -e — see §7
(( retries < 3 )) && retry
```

### `case` for multi-branch

```bash
case "$1" in
  start)   start_service ;;
  stop)    stop_service ;;
  restart) stop_service; start_service ;;
  status)  show_status ;;
  -h|--help) usage; exit 0 ;;
  *)       err "Unknown command: $1"; usage; exit 2 ;;
esac
```

### Pattern matching in case

```bash
case "$filename" in
  *.jpg|*.jpeg) handle_jpeg "$filename" ;;
  *.png)        handle_png "$filename" ;;
  *.gif)        handle_gif "$filename" ;;
  *)            err "Unsupported: $filename"; exit 1 ;;
esac
```

---

## 13. bash 3.2 (macOS) workarounds

macOS ships bash 3.2 by default (due to GPLv3). To use modern features,
either install bash 5 via Homebrew (`brew install bash`) or use these
workarounds:

### No associative arrays

Use two parallel indexed arrays:

```bash
keys=("host" "port" "timeout")
values=("example.com" "443" "30")

get_value() {
  local key="$1"
  for i in "${!keys[@]}"; do
    if [[ "${keys[$i]}" == "$key" ]]; then
      echo "${values[$i]}"
      return 0
    fi
  done
  return 1
}
```

### No `mapfile` / `readarray`

```bash
# bash 3.2 alternative
lines=()
while IFS= read -r line; do
  lines+=("$line")
done < "$file"
```

### No `${var^^}` / `${var,,}`

```bash
# Uppercase
upper="$(echo "$var" | tr 'a-z' 'A-Z')"

# Or use awk
upper="$(awk '{print toupper($0)}' <<< "$var")"
```

### No `${!arr[@]}` for associative (already covered)

### No `[[ -v VAR ]]`

```bash
# bash 3.2 — use ${var+x} trick
if [[ -z "${VAR+x}" ]]; then
  echo "VAR is unset"
fi
```

---

## Quick checklist

- [ ] Arrays for any list of strings
- [ ] `"${arr[@]}"` (quoted) for iteration
- [ ] `"$@"` for positional params
- [ ] `while IFS= read -r line; do ... done < file` for line reading
- [ ] `find -print0` + `read -r -d ''` for null-delimited find iteration
- [ ] Process substitution `<(...)` over pipe-to-when when variables must persist
- [ ] `[[ ]]` over `[ ]`, `(( ))` for arithmetic, `case` for multi-branch
- [ ] `(( ++i ))` or `i=$(( i + 1 ))` (not `(( i++ ))`) under `set -e`
- [ ] `mapfile -t lines < file` for reading file into array (bash 4+)
- [ ] `for f in ./*.txt` (with `[[ -e $f ]] || continue`) for globs

---

*End of arrays, loops, and pipelines reference.*
