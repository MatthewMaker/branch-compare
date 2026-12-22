---
name: compare
description: >-
  Compare two git branches side-by-side using a configurable diff tool (defaults
  to Beyond Compare) and temporary worktrees. Use when the user wants to visually
  diff branches, compare branch contents, or open a folder comparison between two
  git refs. Defaults to comparing the working copy against the commit its branch
  is based on (the merge-base with the base branch).
argument-hint: "[--filter=<preset>] [ref1] [ref2] | <what to compare, in words>"
allowed-tools:
  - "Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/branch-compare.sh:*)"
  - "Bash(git branch:*)"
  - "Bash(git log:*)"
  - "Bash(git merge-base:*)"
  - "Bash(git worktree:*)"
  - "Bash(git rev-parse:*)"
  - "Bash(git fetch:*)"
---

Compare two git refs using a configurable diff tool and worktrees.

The script below has already run, before you read this, with the user's
arguments. Its output:

```!
bash ${CLAUDE_PLUGIN_ROOT}/scripts/branch-compare.sh --route <<'BRANCH_COMPARE_ARGS'
$ARGUMENTS
BRANCH_COMPARE_ARGS
```

## If the output starts with "Comparing:"

The comparison is open and nothing else is needed. Tell the user in one or two
lines what the left and right sides are (from the Left/Right lines), the tool,
and the filter if one is listed. Don't run anything else.

## If the output contains BRANCH_COMPARE_NEEDS_AGENT

The arguments were not refs the script could resolve, so nothing was opened:
`$ARGUMENTS`

Work out the two sides the user means, then run the script yourself with
explicit refs, in the background (it returns at once):

    bash ${CLAUDE_PLUGIN_ROOT}/scripts/branch-compare.sh --background [--filter=...] <left> <right>

Pass one ref to compare the current branch's worktree (uncommitted changes
included) against it. Requests seen before, and the refs that answer them:

| Request | Arguments |
|---|---|
| "to its base", "against its merge-base with develop" | none: the script's default already does this |
| "just the changes we've made, against the prior commit" | `HEAD~1` (or `HEAD` for uncommitted changes only) |
| "just our changes this session" | the commit at the start of the session: find it with `git log` |
| "just today's commits" | the last commit before today: `git log --before=<today 00:00> -1 --format=%H` |
| a branch name with a typo, or a fragment that matched several branches | the branch the output lists that fits; ask if more than one does |

If the script's error lists candidate branches, pick from them. If the request
is ambiguous in a way that changes the result, ask one short question.

## If the output contains BRANCH_COMPARE_FAILED

Relay the error message verbatim. Known cases:

- "not found on PATH": the comparison tool is not installed. For the default
  (`bcomp`), suggest installing Beyond Compare from https://www.scootersoftware.com/
- "not inside a git repository": the working directory is not a git repo.
- "share no history" / "could not tell which branch": offer to compare against
  an explicit base such as `origin/main`.

## Reference

Usage: /branch-compare:compare [--filter=<preset|raw|none>] [ref1] [ref2]

- No arguments: the working copy (left) against the merge-base of HEAD and the
  branch's base (right). The base is the open pull request's base branch, else
  `base_branch:` in `.claude/branch-compare.local.md`, else `origin/HEAD`, else
  the first of `origin/develop`, `origin/main`, `origin/master`. It is fetched first.
- One ref: the current branch against that ref.
- Two refs: ref1 (left) against ref2 (right).
- A ref is a branch, remote-tracking branch, SHA, tag or commit-ish (`HEAD~1`).
  `remote:develop`, `remote/develop` and `origin:develop` mean `origin/develop`.
  A ticket key or unique fragment (`BTI-346`) matches the one branch containing it.
- `--filter=`: a preset (`unity`, `web`, `python`, `godot`), a raw mask string,
  or `none`. Omitted: the settings file's `filters:`, else auto-detection.
- Tool: `BRANCH_COMPARE_TOOL`, else `compare_tool:` in the settings file, else `bcomp`.
- Temporary worktrees are removed when the diff tool closes. The Comparing
  output gives the background pid, if the user asks to close the comparison.
