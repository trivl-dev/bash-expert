# bash-expert

A comprehensive skill for **Claude Code** (and other Agent Skills-compatible
tools) that develops, reviews, and refactors bash/shell scripts according to
**Google's Shell Style Guide** and industry best practices.

## What it does

Three operating modes:

1. **Develop** — Generate new Google-compliant bash scripts from templates
   (`simple`, `cli`, `library`) using `scripts/scaffold.sh`.
2. **Review** — Audit existing scripts and produce a markdown findings report
   with severity levels, code excerpts, and suggested fixes
   (`scripts/review.sh`).
3. **Refactor** — Auto-apply safe fixes (`shfmt` formatting + `shellcheck`
   auto-fixes) and surface what requires manual intervention
   (`scripts/refactor.sh`).

## Integration with linting tools

The skill wraps three industry-standard tools:

| Tool        | Purpose                              | Required? |
|-------------|--------------------------------------|-----------|
| `bash -n`   | Syntax check (parse errors)          | Yes (always available) |
| `shellcheck`| Static analysis (SCxxxx rules)       | Optional but strongly recommended |
| `shfmt`     | Auto-formatting (Google preset)      | Optional but strongly recommended |
| `bats-core` | Unit testing for bash functions      | Optional, for projects with test suites |

When a tool is missing, the scripts degrade gracefully — they print a notice
and skip that check.

## Quick start

### Install required tools

```bash
# macOS
brew install shellcheck shfmt
npm install -g bats

# Debian/Ubuntu
sudo apt-get install shellcheck shfmt

# Or via pip (any OS with Python)
pip install shellcheck-py shfmt-py
```

### Use the scaffold to start a new script

```bash
bash scripts/scaffold.sh \
  --name backup.sh \
  --desc "Backup directory to timestamped tarball" \
  --deps "tar,gzip" \
  --template cli
```

### Review an existing script

```bash
bash scripts/review.sh path/to/script.sh > review.md
```

### Refactor a legacy script

```bash
bash scripts/refactor.sh --add-safety-header path/to/legacy.sh
```

## Files

```
bash-expert/
├── SKILL.md                              # Main skill instructions (< 500 lines)
├── README.md                             # This file
├── references/                           # Deep-dive references (loaded on demand)
│   ├── google-style-rules.md             # Verbatim Google rules + GOOD/BAD examples
│   ├── formatting-and-quoting.md         # Indentation, quoting, expansions
│   ├── error-handling-and-set.md         # set flags, trap, exit codes
│   ├── arrays-loops-pipelines.md         # Arrays, loops, find, process substitution
│   └── security-antipatterns.md          # eval, IFS, injection, temp files
├── scripts/                              # Executable tools
│   ├── run_lint.sh                       # Run bash -n + shellcheck + shfmt
│   ├── review.sh                         # Generate markdown review report
│   ├── refactor.sh                       # Auto-apply safe fixes
│   └── scaffold.sh                       # Generate new script from template
├── templates/                            # Script templates
│   ├── simple-script.sh                  # Minimal script (< 30 lines)
│   ├── cli-script.sh                     # Full CLI with main(), usage(), arg parsing
│   ├── library.sh                        # Sourceable library (no main)
│   ├── test.bats                         # bats test template
│   ├── .shellcheckrc                     # Default shellcheck config
│   └── .editorconfig                     # Default EditorConfig (shfmt preset)
└── evals/
    └── evals.json                        # 8 test prompts for skill evaluation
```

## Skill triggers

The skill activates whenever the user:

- Creates or edits `.sh` / `.bash` files
- Pastes a shell snippet asking "is this OK?" or "what's wrong?"
- Mentions deployment, backup, automation, migration, cron, or systemd scripts
- Asks to set up `shellcheck`, `shfmt`, `bats`, or pre-commit hooks
- Asks about bash quoting, arrays, `set -e`, `trap`, `getopts`
- Wants to refactor an old shell script
- Says words like "POSIX", "bashism", "portable shell"

## Target environment

- **Bash version**: 4.x (RHEL 8 / Ubuntu 20.04+ compatible)
- **OS**: Linux, macOS (with bash 4+ installed via Homebrew)
- **NOT for**: POSIX sh scripts (use `shellcheck --shell=sh` instead),
  bash 3.2 (macOS default — install bash 5 via `brew install bash`)

## Reference

- [Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html)
- [ShellCheck wiki](https://github.com/koalaman/shellcheck/wiki)
- [shfmt](https://github.com/mvdan/sh)
- [bats-core](https://github.com/bats-core/bats-core)

## License

Apache-2.0
