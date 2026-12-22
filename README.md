# branch-compare

A Claude Code plugin that compares git branches side-by-side using a configurable diff tool (defaults to [Beyond Compare](https://www.scootersoftware.com/)) and git worktrees.

## What it does

Creates temporary git worktrees for the requested branches and opens them in your preferred diff tool for a full directory comparison. Existing worktrees are reused when available. Temporary worktrees are cleaned up automatically.

## Supported platforms

- **macOS** and **Linux** — works anywhere your diff tool and git are available
- **Windows** — requires WSL or Git Bash

## Prerequisites

- A directory diff tool (default: [Beyond Compare](https://www.scootersoftware.com/) with `bcomp` on PATH)
- Git

### Installing Beyond Compare CLI tools (if using default)

- **macOS**: Beyond Compare → Menu → Install Command Line Tools
- **Linux**: The `bcomp` command is included in the Beyond Compare package (`deb`/`rpm`)

## Installation

From within Claude Code, run:

```
/plugin marketplace add MatthewMaker/branch-compare
/plugin install branch-compare@branch-compare
```

The marketplace is registered under the name in `marketplace.json`, `branch-compare`, not the GitHub owner. `branch-compare@MatthewMaker` fails with "Marketplace 'MatthewMaker' not found".

To update:

```
/plugin marketplace update branch-compare
/plugin update branch-compare@branch-compare
```

Restart Claude Code to load the new version. From a shell: `claude plugin marketplace update branch-compare` and `claude plugin update branch-compare@branch-compare -y`.

## Usage

Inside Claude Code, use the slash command:

```
/branch-compare:compare                    # working copy vs the commit this branch is based on
/branch-compare:compare origin/develop     # current branch vs origin/develop
/branch-compare:compare HEAD               # uncommitted changes only
/branch-compare:compare feature develop    # feature vs develop
/branch-compare:compare BTI-346            # the one branch whose name contains BTI-346
/branch-compare:compare just today's commits
```

With no arguments, the left side is the current worktree itself, uncommitted changes included, and the right side is the merge-base of `HEAD` and the branch's base branch: what a pull request diff would show. The base branch is, in order:

1. the base of the current branch's open pull request (needs `gh`)
2. `base_branch:` in `.claude/branch-compare.local.md`
3. the remote's default branch (`origin/HEAD`)
4. the first of `origin/develop`, `origin/main`, `origin/master`

It is fetched before the merge-base is taken, so a stale local `develop` doesn't matter.

Arguments that are refs run straight through the script, before Claude reads anything: branch names, remote-tracking branches, SHAs, tags, `HEAD~1`, and the spellings `remote:develop`, `remote/develop` and `origin:develop` (all mean `origin/develop`). A ticket key or a fragment of a branch name works when exactly one branch contains it. Anything else, such as a request in words, is handed to Claude to turn into refs.

### Direct CLI usage

The script also works standalone:

```bash
# Interactive mode (prompts before deleting temp worktrees)
bash scripts/branch-compare.sh main feature

# Non-interactive mode (auto-deletes temp worktrees)
bash scripts/branch-compare.sh --no-prompt main feature

# Return at once; temp worktrees are deleted when the diff tool closes
bash scripts/branch-compare.sh --background
```

The script exits 2 when an argument is not a ref it can resolve (unknown, ambiguous, or not a ref at all).

## Configuration

The comparison tool is resolved in priority order:

### 1. Environment variable

```bash
export BRANCH_COMPARE_TOOL=meld
```

### 2. Settings file

Create `.claude/branch-compare.local.md` in your project root:

```markdown
---
compare_tool: meld
---
```

### 3. Default

If neither is set, the script defaults to `bcomp` (Beyond Compare).

### Multi-word commands

Tools that require flags (e.g., VS Code's diff mode) work as expected:

```bash
export BRANCH_COMPARE_TOOL="code --diff"
```

## How it works

1. Resolves the comparison tool from env var, settings file, or default
2. Resolves the requested refs (local, remote-tracking, any commit-ish such as a SHA or tag, a fetch from origin, or a unique branch-name match); with none, finds the branch's base and its merge-base
3. For each branch, checks if a git worktree already exists — if so, reuses it. For a commit, reuses a worktree with no changes that sits exactly on it
4. If no worktree exists, creates a temporary detached worktree
5. Opens both worktree roots in the configured diff tool
6. Cleans up temporary worktrees after the tool exits

## Releasing

1. Update version in `plugins/branch-compare/plugin.json`
2. Update version in `.claude-plugin/marketplace.json`
3. Add entry to `CHANGELOG.md`
4. Commit: `git commit -m "chore: bump version to X.Y.Z"`
5. Tag: `git tag vX.Y.Z`
6. Push: `git push && git push --tags`

## License

MIT
