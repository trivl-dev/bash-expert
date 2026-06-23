---
name: bash-expert
description: >
  Develop, review, and refactor bash/shell scripts following Google's Shell
  Style Guide (https://google.github.io/styleguide/shellguide.html) plus
  industry best practices. Integrates shellcheck (static analysis), shfmt
  (Google-style auto-formatting), and bash -n (syntax check). Use this skill
  whenever the user creates, edits, reviews, refactors, or debugs .sh/.bash
  files, asks about shell scripting conventions, mentions deployment/backup/
  automation/migration scripts, asks to set up shellcheck/shfmt, or wants
  bash code reviewed for bugs and style. Also use it when the user pastes a
  shell snippet and asks "is this OK?" or "what's wrong with this?" — even
  if they don't explicitly mention the bash skill by name.
license: Apache-2.0
compatibility: >
  Requires bash 4.0 or newer. Optional but strongly recommended tools:
  shellcheck (>=0.7.0), shfmt (>=3.0), bats-core (>=1.2) for full review
  and refactor functionality. Scripts degrade gracefully when a tool is
  missing — they print a notice and skip that check.
metadata:
  version: "1.0.0"
  author: my-project
  style_guide: "Google Shell Style Guide + community extensions"
  bash_target: "bash 4.x (RHEL 8 / Ubuntu 20.04+ compatible)"
---

# Bash Shell Reviewer & Developer

A comprehensive skill for authoring, reviewing, and refactoring bash scripts
according to **Google's Shell Style Guide** (the canonical reference at
https://google.github.io/styleguide/shellguide.html) and widely-accepted
community best practices that fill in gaps Google leaves open.

## Why this skill exists

Google's guide is excellent but terse: it does not mandate `set -euo pipefail`,
says nothing about `trap`, never mentions `printf` vs `echo`, and is silent on
`bats` testing. This skill takes a position on each of those gaps, explains
*why*, and ships ready-to-use scripts that enforce the rules automatically.

## Three operating modes

| Mode      | What you do                                                | Tools used                       |
|-----------|------------------------------------------------------------|----------------------------------|
| Develop   | Write a brand-new bash script that is Google-compliant     | `scripts/scaffold.sh`, templates |
| Review    | Audit existing script(s), produce a markdown findings report | `scripts/run_lint.sh`, `scripts/review.sh` |
| Refactor  | Auto-apply safe fixes, then surface manual fixes needed   | `scripts/refactor.sh`, `scripts/run_lint.sh` |

Pick the mode by reading the user's request. When ambiguous, ask.

## When this skill triggers (be aggressive)

Use this skill whenever the user:

- Creates or edits any `.sh`, `.bash`, or shell-shebang file
- Pastes a shell snippet and asks for review, fix, improvement, or "is this OK?"
- Mentions deployment, backup, automation, migration, cron, or systemd scripts
- Asks how to set up `shellcheck`, `shfmt`, `bats`, or pre-commit hooks for shell
- Asks about bash quoting, arrays, `set -e`, `trap`, `getopts`, or argument parsing
- Wants to refactor an old "spaghetti" shell script
- Says words like "POSIX", "bashism", "portable shell", "dash-compatible"
- Discusses shell error handling, exit codes, or `PIPESTATUS`

If the user only asks a one-line factual question ("what does `set -e` do?"),
answer directly without invoking the full skill workflow.

## Quick reference — the 15 must-haves

Every non-trivial script should pass this checklist. These are non-negotiable.

1. **Shebang** is `#!/usr/bin/env bash` (or `#!/bin/bash`). Never `#!/bin/sh`.
2. **`set -Eeuo pipefail`** appears in the body, never as shebang flags.
3. **`IFS=$'\n\t'`** for defense-in-depth against word splitting (optional but recommended).
4. **No tabs** for indentation — 2 spaces only (except `<<-` here-doc bodies).
5. **Line length ≤ 80 chars.** Long strings use here-docs or embedded newlines.
6. **`[[ ]]` over `[ ]`**, `==` over `=`, `(( ))` for arithmetic, `$( )` over backticks.
7. **Quote every expansion** — `"${var}"`, `"${arr[@]}"`, `"$(cmd)"`, `"$@"`.
8. **`local` declarations and command substitutions are split** (avoid SC2155).
9. **Functions live together near the top**; `main "$@"` is the last non-comment line.
10. **All error messages go to STDERR** with a timestamped `err` helper.
11. **`trap '...' EXIT`** cleans up temp files/dirs; **`trap '...' ERR`** logs failures.
12. **`command -v foo`** to check for commands — never `which foo`.
13. **Iterate `find -print0`** with `while IFS= read -r -d ''` — never `for f in $(find ...)`.
14. **No `eval`** without a written justification; prefer `${!var}` indirect expansion.
15. **Constants are `readonly` UPPER_SNAKE_CASE**; locals are `lower_snake_case`.

For the full rule set with GOOD/BAD examples, read `references/google-style-rules.md`.

## Decision tree — which template to use

```
Is this script < 30 lines AND has no arguments AND no error handling beyond `set -e`?
├── YES → use templates/simple-script.sh
└── NO
    ├── Will it be sourced by other scripts (provides functions, no main)?
    │   → use templates/library.sh  (must be .sh, must NOT be executable)
    └── Will it be invoked directly with arguments?
        → use templates/cli-script.sh  (full main(), usage(), arg parsing)
```

When in doubt, choose `cli-script.sh` — it's safer and more maintainable.

## Canonical script preamble

Every ordinary script should start with something equivalent to this. The
scaffold script writes this for you; read it once to understand each line.

```bash
#!/usr/bin/env bash
#
# <one-line description of what this script does>
#
# Usage:
#   script-name [options] <args>
#
# Globals:
#   <list of environment variables read or set, if any>

set -Eeuo pipefail
IFS=$'\n\t'
shopt -s inherit_errexit 2>/dev/null || true

SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_NAME
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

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

# -- Functions ---------------------------------------------------------------
usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options] <args>

Options:
  -h, --help        Show this help message and exit
  -v, --verbose     Enable verbose (set -x) output
EOF
}

main() {
  while (( $# )); do
    case "$1" in
      -h|--help)    usage; exit 0 ;;
      -v|--verbose) set -x; shift ;;
      --)           shift; break ;;
      -*)           err "Unknown option: $1"; usage; exit 2 ;;
      *)            break ;;
    esac
  done

  tmpdir="$(mktemp -d)"
  # ... script body ...
  log "Done."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
```

The trailing `if [[ "${BASH_SOURCE[0]}" == "${0}" ]]` guard lets the script
be `source`d for unit testing without executing `main`.

## Workflow A — Develop a new script

1. **Identify the template** using the decision tree above.
2. **Generate the scaffold**:
   ```bash
   bash "${SKILL_DIR}/scripts/scaffold.sh" \
     --name backup-db.sh \
     --desc "Backup PostgreSQL database to S3" \
     --deps "aws,pg_dump" \
     --template cli
   ```
3. **Fill in the body** of `main()` and any helper functions. Follow the rules
   in `references/google-style-rules.md` and `references/formatting-and-quoting.md`.
4. **Lint as you go**:
   ```bash
   bash "${SKILL_DIR}/scripts/run_lint.sh" backup-db.sh
   ```
5. **Iterate until clean**. If the user asks for tests, write a `.bats` file
   following the pattern in `templates/test.bats` and `references/arrays-loops-pipelines.md`.

## Workflow B — Review an existing script

1. **Run the lint pipeline** to get machine findings:
   ```bash
   bash "${SKILL_DIR}/scripts/run_lint.sh" path/to/script.sh
   ```
   This runs `bash -n`, `shellcheck`, and `shfmt -d` in sequence and writes
   JSON findings to `/tmp/lint-<script>.json`.
2. **Read the script yourself** and compare against the rules in
   `references/google-style-rules.md`. The linter catches mechanical issues;
   you must catch architectural ones (missing `trap`, broken control flow,
   security issues like `eval` or command injection).
3. **Generate the markdown report**:
   ```bash
   bash "${SKILL_DIR}/scripts/review.sh" path/to/script.sh > review.md
   ```
   This produces a structured report with: summary table, findings grouped by
   severity, GOOD/BAD code excerpts, and a link to the relevant Google rule.
4. **Present the report to the user** in your reply. Do not paste the entire
   file if it is long — summarize the top 5 findings and offer to write the
   full report to disk.

The report template follows this structure:

```markdown
# Bash Review: <script-name>

## Summary
- Files reviewed: <n>
- Total findings: <n> (critical: X, error: Y, warning: Z, info: W)
- Tools: shellcheck vX, shfmt vX, bash -n
- Verdict: PASS / NEEDS FIXES / CRITICAL

## Findings

### Critical
| # | Line | Rule          | Issue                          | Fix                          |
|---|------|---------------|--------------------------------|------------------------------|
| 1 | 42   | SC2086        | Unquoted `$file`               | Quote: `"$file"`             |

### Errors
...

### Warnings
...

### Detailed notes
- **Line 42**: `eval "$user_input"` — command injection risk. Replace with
  indirect expansion `${!var_name}` or an array.
- ...

## Suggested next steps
1. Run `bash refactor.sh script.sh` to auto-fix safe issues.
2. Manually address Critical findings #1, #3.
3. Re-run `bash run_lint.sh script.sh` to confirm clean.
```

## Workflow C — Refactor a legacy script

1. **Back up the original**: `cp script.sh script.sh.bak`.
2. **Run the refactor script**:
   ```bash
   bash "${SKILL_DIR}/scripts/refactor.sh" path/to/script.sh
   ```
   This applies safe, mechanical fixes only:
   - `shfmt -i 2 -ci -bn -w` (formatting per Google preset)
   - `shellcheck -f diff` piped to `git apply` (auto-fixable SC rules)
   - Convert backticks to `$( )` (SC2006)
   - Convert `[ ]` to `[[ ]]` where safe (SC2210)
   - Add `set -Eeuo pipefail` if missing and the script does not appear to rely on unset-var tolerance
3. **Surface what could not be auto-fixed** — these require human judgement:
   - Adding `trap` for cleanup
   - Splitting `local var="$(cmd)"` into two lines (SC2155)
   - Replacing `eval` with indirect expansion
   - Refactoring `for f in $(find ...)` to null-delimited iteration
4. **Re-run lint** to verify the script is now clean.
5. **Diff against the backup** and present the changes to the user for approval.

## Tooling setup

### Install the three tools

```bash
# shellcheck — static analyzer
sudo apt-get install shellcheck        # Debian/Ubuntu
brew install shellcheck                # macOS

# shfmt — formatter
sudo apt-get install shfmt             # Debian/Ubuntu (recent)
brew install shfmt                     # macOS
# Or: GO111MODULE=on go install mvdan.cc/sh/v3/cmd/shfmt@latest

# bats-core — test runner
git clone --depth 1 https://github.com/bats-core/bats-core.git /tmp/bats
sudo /tmp/bats/install.sh /usr/local
```

### Per-project config files

Copy `templates/.shellcheckrc` and `templates/.editorconfig` to the project
root. They encode the Google preset:

- `shfmt -i 2 -ci -bn` (2-space indent, case indent, binary-op on next line)
- shellcheck with `external-sources=true`, `source-path=SCRIPTDIR`

### CI integration (GitHub Actions snippet)

```yaml
- name: Run bash checks
  run: |
    pip install shellcheck-py shfmt-py
    shellcheck **/*.sh
    shfmt -i 2 -ci -bn -d .
    if [ -d test ]; then bats test/; fi
```

## Common pitfalls (read the linked reference for detail)

| Pitfall                                              | Reference                              |
|------------------------------------------------------|----------------------------------------|
| `local var="$(cmd)"` masks exit code (SC2155)        | `references/error-handling-and-set.md` |
| `set -e; (( i++ ))` exits the shell                  | `references/error-handling-and-set.md` |
| Piping to `while` loses variable mutations           | `references/arrays-loops-pipelines.md` |
| `for f in $(find ...)` breaks on spaces              | `references/arrays-loops-pipelines.md` |
| Unquoted `$var` word-splits and globs (SC2086)       | `references/formatting-and-quoting.md` |
| `eval "$input"` is command injection                 | `references/security-antipatterns.md`  |
| `which foo` is non-portable; use `command -v foo`    | `references/security-antipatterns.md`  |
| `echo -e` is non-portable; use `printf`              | `references/formatting-and-quoting.md` |
| Missing `trap` leaks temp files on error             | `references/error-handling-and-set.md` |
| Empty array under `set -u` errors on bash < 4.4      | `references/arrays-loops-pipelines.md` |

## Reference file map

Read these on demand — do not load them all at once.

| File                                         | When to read                                                    |
|----------------------------------------------|-----------------------------------------------------------------|
| `references/google-style-rules.md`           | Always — the canonical rule set with GOOD/BAD examples          |
| `references/formatting-and-quoting.md`       | When writing or reviewing formatting, indentation, quoting       |
| `references/error-handling-and-set.md`       | When dealing with `set`, `trap`, exit codes, error messages      |
| `references/arrays-loops-pipelines.md`       | When writing loops, arrays, pipelines, `find`, process substit.  |
| `references/security-antipatterns.md`        | When reviewing for security (eval, injection, IFS, tmp files)    |

## Worked examples

### Example 1 — Backup script (cli template)

User: "Write a script that backs up a directory to a tar.gz file with timestamp."

Steps:
1. `scaffold.sh --name backup.sh --desc "Backup directory to timestamped tarball" --template cli`
2. Fill `main()` to:
   - Validate `$1` is a directory (`[[ -d "$1" ]] || die "Not a directory: $1"`)
   - Build output path: `local out="backup-$(date +%Y%m%d-%H%M%S).tar.gz"`
   - Run tar: `tar -czf "${tmpdir}/${out}" -C "$1" .`
   - Move to final location: `mv "${tmpdir}/${out}" "${SCRIPT_DIR}/"`
3. `run_lint.sh backup.sh` → fix any SC findings.
4. Done.

### Example 2 — Review a broken script

User pastes:
```bash
#!/bin/bash
for f in `find . -name *.txt`; do
    cat $f | grep foo > $f.out
done
```

Findings to surface:
1. **Critical**: `find . -name *.txt` — `*.txt` is globbed by the shell before `find` sees it. Quote: `'*.txt'`.
2. **Error**: `` `find ...` `` → use `$(...)` (SC2006).
3. **Error**: `for f in $(find ...)` → use null-delimited `while read` loop (SC2044).
4. **Error**: unquoted `$f` and `$f.out` (SC2086).
5. **Warning**: useless `cat` (SC2002). Use `grep foo "$f" > "$f.out"`.
6. **Missing**: `set -Eeuo pipefail`, no `trap`, no error handling.

### Example 3 — Refactor legacy

User: "This 200-line script has no `set -e`, uses backticks everywhere, and `local x=\`cmd\` patterns. Clean it up."

Steps:
1. `cp script.sh script.sh.bak`
2. `refactor.sh script.sh`
3. Manually:
   - Add `set -Eeuo pipefail` + `trap` block at top
   - Split each `local x="$(cmd)"` into `local x; x="$(cmd)"`
   - Replace any `eval` with `${!var}` or arrays
4. `run_lint.sh script.sh` to verify
5. Show `diff script.sh.bak script.sh` to user

## Glossary

- **bashism**: syntax that works in bash but not POSIX sh (e.g., `[[`, arrays, `$(<file)`). Acceptable when shebang is `#!/bin/bash` or `#!/usr/bin/env bash`.
- **SCxxxx**: ShellCheck rule code. See https://github.com/koalaman/shellcheck/wiki/SCxxxx.
- **`set -e` pitfall**: `set -e` does not exit on commands in `if`/`while`/`&&`/`||` conditions, nor on the last command of a pipeline (without `pipefail`).
- **`inherit_errexit`**: bash 4.4+ option that propagates `set -e` into command substitutions and subshells. Without it, `set -e` is silently disabled in `$(...)`.

## Final notes

- This skill targets **bash 4.x** (RHEL 8 / Ubuntu 20.04+). For macOS bash 3.2 scripts, avoid associative arrays, `mapfile`, and `${var^^}` — read `references/arrays-loops-pipelines.md` for workarounds.
- For POSIX `sh` scripts (dash/busybox), do not use this skill — write portable sh instead, and use `shellcheck --shell=sh`.
- When in doubt about a rule, prefer the Google guide's wording. This skill extends but never contradicts Google.
