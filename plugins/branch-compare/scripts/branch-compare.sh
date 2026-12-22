#!/usr/bin/env bash
set -euo pipefail

# branch-compare: Open a diff tool on the worktree roots of two git refs.
#
# Usage: branch-compare [--no-prompt] [--background] [--filter=<preset|raw|none>] [ref1] [ref2]
#        branch-compare --route '<raw argument string>'   (or the string on stdin)
#
#   No refs:  the working copy (left) against the commit this branch is based on
#             (right): the merge-base of HEAD and the branch's base branch.
#   One ref:  the current branch against that ref.
#   Two refs: ref1 (left) against ref2 (right).
#   A ref is a branch, a remote-tracking branch, a SHA, a tag or any commit-ish
#   (HEAD, HEAD~1, ...). Spellings such as remote:develop, remote/develop and
#   origin:develop mean origin/develop. A ticket key or a unique fragment of a
#   branch name (BTI-346) is matched to the one branch that contains it.
#
# Options:
#   --no-prompt           Auto-delete temporary worktrees without prompting
#   --background          Start the diff tool detached and return at once; temporary
#                         worktrees are deleted when the tool exits (implies --no-prompt)
#   --filter=<value>      A preset name (unity, web, python, godot), a raw filter
#                         string, or "none". If omitted, auto-detection runs.
#   --route '<string>'    For the skill's preprocessing step: split the string into
#                         arguments, run in --background mode, and always exit 0.
#                         When the arguments are not refs it can resolve, it prints a
#                         line starting with "BRANCH_COMPARE_NEEDS_AGENT:" instead.
#
# Exit codes: 0 opened; 1 error; 2 an argument is not a ref this script can resolve
# (unknown, ambiguous, or not ref-like at all) - an agent should interpret it.
#
# The base branch for the no-ref form is, in order:
#   1. the base branch of the current branch's open pull request (gh)
#   2. base_branch setting in .claude/branch-compare.local.md frontmatter
#   3. the remote's default branch (refs/remotes/origin/HEAD)
#   4. origin/develop, origin/main, origin/master - the first that exists
#
# The comparison tool is, in order: BRANCH_COMPARE_TOOL, compare_tool setting in
# .claude/branch-compare.local.md frontmatter, then bcomp (Beyond Compare).

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
PLUGIN_ROOT="$(cd "$(dirname "$SCRIPT_PATH")/.." && pwd)"
NEEDS_AGENT_EXIT=2
NEEDS_AGENT_MARK="BRANCH_COMPARE_NEEDS_AGENT:"

# --- Route mode ---------------------------------------------------------------
# The skill passes its whole argument string as one word. Split it on whitespace,
# strip quotes the user typed around a --filter value, run this script in the
# background, and translate a non-zero exit into printed text: a failing
# preprocessing command would abort the skill instead of reaching the agent.
if [[ "${1:-}" == "--route" ]]; then
  if [[ $# -ge 2 ]]; then raw="$2"; else raw="$(cat)"; fi
  read -ra words <<< "$(printf '%s' "$raw" | tr '\n' ' ')"
  routed=()
  for w in ${words[@]+"${words[@]}"}; do
    case "$w" in
      --filter=\"*\") w="--filter=${w#--filter=\"}"; w="${w%\"}" ;;
      --filter=\'*\') w="--filter=${w#--filter=\'}"; w="${w%\'}" ;;
    esac
    routed+=("$w")
  done
  rc=0
  bash "$SCRIPT_PATH" --background ${routed[@]+"${routed[@]}"} 2>&1 || rc=$?
  if [[ $rc -eq $NEEDS_AGENT_EXIT ]]; then
    echo "$NEEDS_AGENT_MARK the arguments above need interpreting; nothing was opened."
  elif [[ $rc -ne 0 ]]; then
    echo "BRANCH_COMPARE_FAILED: exit $rc; nothing was opened."
  fi
  exit 0
fi

source "$PLUGIN_ROOT/filters/presets.sh"
source "$PLUGIN_ROOT/filters/detect.sh"

# --- Parse flags --------------------------------------------------------------

NO_PROMPT=false
BACKGROUND=false
FILTER_FLAG=""
FILTER_FLAG_SET=false
args=()
for arg in "$@"; do
  case "$arg" in
    --no-prompt) NO_PROMPT=true ;;
    --background) BACKGROUND=true; NO_PROMPT=true ;;
    --filter=*) FILTER_FLAG="${arg#--filter=}"; FILTER_FLAG_SET=true ;;
    --*) echo "Not an option this script knows: '$arg'" >&2; exit $NEEDS_AGENT_EXIT ;;
    *) args+=("$arg") ;;
  esac
done
set -- "${args[@]+"${args[@]}"}"

if [[ $# -gt 2 ]]; then
  echo "More than two arguments ($*): not a ref1/ref2 request." >&2
  exit $NEEDS_AGENT_EXIT
fi

# Read one key from the frontmatter of .claude/branch-compare.local.md, if any.
read_setting() {
  local key="$1" file=".claude/branch-compare.local.md"
  [[ -f "$file" ]] || return 0
  sed -n '/^---$/,/^---$/{ /^---$/d; p; }' "$file" \
    | grep "^$key:" | sed "s/$key: *//" | sed 's/^"\(.*\)"$/\1/' || true
}

# --- Resolve comparison tool --------------------------------------------------

COMPARE_TOOL="${BRANCH_COMPARE_TOOL:-}"
[[ -n "$COMPARE_TOOL" ]] || COMPARE_TOOL="$(read_setting compare_tool)"
COMPARE_TOOL="${COMPARE_TOOL:-bcomp}"

# --- Resolve filters ----------------------------------------------------------
# Priority: --filter flag > settings file > auto-detect > none

FILTER_STRING=""
FILTER_SOURCE=""

# Turn a filter value (preset name, "none", or raw mask) into FILTER_STRING and
# FILTER_SOURCE. $2 says where the value came from, for the report.
apply_filter_value() {
  local value="$1" origin="$2" preset
  if [[ "$value" == "none" ]]; then
    FILTER_SOURCE="disabled ($origin)"
  elif preset=$(get_filter_preset "$value"); then
    FILTER_STRING="$preset"
    FILTER_SOURCE="preset '$value' ($origin)"
  else
    FILTER_STRING="$value"
    FILTER_SOURCE="custom ($origin)"
  fi
}

if [[ "$FILTER_FLAG_SET" == true ]]; then
  apply_filter_value "$FILTER_FLAG" "--filter"
else
  SETTINGS_FILTER="$(read_setting filters)"
  if [[ -n "$SETTINGS_FILTER" ]]; then
    apply_filter_value "$SETTINGS_FILTER" "settings"
  else
    REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "")"
    if [[ -n "$REPO_ROOT" ]]; then
      DETECTED=$(detect_project_type "$REPO_ROOT")
      if [[ -n "$DETECTED" ]] && PRESET_VALUE=$(get_filter_preset "$DETECTED"); then
        FILTER_STRING="$PRESET_VALUE"
        FILTER_SOURCE="auto-detected '$DETECTED' project"
      fi
    fi
  fi
fi

# --- Pre-flight checks --------------------------------------------------------

# Split COMPARE_TOOL into command and fixed args (e.g., "code --diff" → cmd=code)
read -ra COMPARE_CMD <<< "$COMPARE_TOOL"

if ! command -v "${COMPARE_CMD[0]}" &>/dev/null; then
  echo "Error: '${COMPARE_CMD[0]}' not found on PATH." >&2
  if [[ "${COMPARE_CMD[0]}" == "bcomp" ]]; then
    echo "Install Beyond Compare and its CLI tools: https://www.scootersoftware.com/" >&2
  else
    echo "Ensure '${COMPARE_CMD[0]}' is installed and on your PATH." >&2
  fi
  exit 1
fi

if ! git rev-parse --is-inside-work-tree &>/dev/null; then
  echo "Error: not inside a git repository." >&2
  exit 1
fi

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
WORKING_COPY="$(git rev-parse --show-toplevel)"

# The remote that bare words like "remote" and base branches refer to: origin if
# it exists, otherwise the first remote.
DEFAULT_REMOTE="$(git remote | grep -qx origin && echo origin || git remote | head -n1)"

# Rewrite the remote spellings seen in practice to <remote>/<branch>:
# remote:develop, remote/develop (when no remote is named "remote"), origin:develop.
normalize_ref() {
  local ref="$1" head tail
  if [[ "$ref" == *:* && "$ref" != *::* ]]; then
    head="${ref%%:*}"; tail="${ref#*:}"
    if [[ "$head" == remote && -n "$DEFAULT_REMOTE" ]] && ! git remote | grep -qx remote; then
      ref="$DEFAULT_REMOTE/$tail"
    elif git remote | grep -qx "$head"; then
      ref="$head/$tail"
    fi
  elif [[ "$ref" == remote/* && -n "$DEFAULT_REMOTE" ]] && ! git remote | grep -qx remote; then
    ref="$DEFAULT_REMOTE/${ref#remote/}"
  fi
  printf '%s\n' "$ref"
}

# True if git can use the ref as is: a local branch, a remote-tracking branch, or
# any other commit-ish (SHA, tag, HEAD~1, ...).
ref_exists() {
  git rev-parse --verify --quiet "refs/heads/$1" &>/dev/null \
    || git rev-parse --verify --quiet "refs/remotes/$1" &>/dev/null \
    || git rev-parse --verify --quiet "$1^{commit}" &>/dev/null
}

# Find the one branch whose name contains $1 (case-insensitive), trying the whole
# word and then its last path segment (so fix/feature/BTI-416-x still finds
# feature/BTI-416-x). A local branch wins over its own remote-tracking copy.
# Only ref-like words (containing '-', '/' or a digit) are matched, so ordinary
# words in a sentence are never mistaken for branches.
# Prints the branch on success; prints the candidates to stderr and fails otherwise.
fuzzy_branch() {
  local word="$1" needle matches unique
  [[ "$word" =~ [-/0-9] ]] || return 1
  for needle in "$word" "${word##*/}"; do
    [[ ${#needle} -ge 3 ]] || continue
    matches=$(git for-each-ref --format='%(refname:short)' refs/heads "refs/remotes/$DEFAULT_REMOTE" \
      | grep -v '/HEAD$' | grep -iF -- "$needle" || true)
    [[ -n "$matches" ]] || continue
    # Collapse origin/X onto X when the local branch X is also a match.
    unique=$(printf '%s\n' "$matches" | while read -r m; do
      local_name="${m#"$DEFAULT_REMOTE"/}"
      if [[ "$m" != "$local_name" ]] && printf '%s\n' "$matches" | grep -qxF -- "$local_name"; then
        continue
      fi
      echo "$m"
    done)
    if [[ $(printf '%s\n' "$unique" | wc -l) -eq 1 ]]; then
      printf '%s\n' "$unique"
      return 0
    fi
    echo "'$word' matches more than one branch:" >&2
    printf '%s\n' "$unique" | head -n 15 | sed 's/^/  /' >&2
    return 1
  done
  return 1
}

# Resolve one user-supplied argument to a usable ref: normalize remote spellings,
# use it as is if git knows it, fetch origin/<x> if it looks remote, else try a
# unique branch-name match. Prints the ref; exits with NEEDS_AGENT_EXIT if none.
resolve_ref() {
  local raw="$1" ref match
  ref=$(normalize_ref "$raw")
  if ref_exists "$ref"; then printf '%s\n' "$ref"; return; fi
  if [[ -n "$DEFAULT_REMOTE" && "$ref" == "$DEFAULT_REMOTE"/* ]]; then
    echo "Fetching '${ref#"$DEFAULT_REMOTE"/}' from $DEFAULT_REMOTE ..." >&2
    if git fetch --quiet "$DEFAULT_REMOTE" "${ref#"$DEFAULT_REMOTE"/}:refs/remotes/$ref" 2>/dev/null; then
      printf '%s\n' "$ref"; return
    fi
  fi
  if match=$(fuzzy_branch "$raw"); then
    echo "Matched '$raw' to branch '$match'" >&2
    printf '%s\n' "$match"; return
  fi
  echo "Error: '$raw' is not a branch or commit (checked local, remote-tracking, commit, fetch, and branch names containing it)." >&2
  exit $NEEDS_AGENT_EXIT
}

# Fetch one branch from the remote so the base is current. Offline is not fatal.
fetch_quietly() {
  git fetch --quiet "$1" "$2" 2>/dev/null \
    || echo "Note: could not fetch $1/$2; using the last fetched copy." >&2
}

# Decide which remote-tracking branch the current branch is based on. Sets
# BASE_REF (e.g. origin/develop) and BASE_SOURCE (why that one was chosen).
find_base_ref() {
  local name=""
  BASE_REF=""; BASE_SOURCE=""
  if [[ "$CURRENT_BRANCH" != HEAD ]] && command -v gh &>/dev/null; then
    name=$(gh pr view --json baseRefName -q .baseRefName 2>/dev/null || true)
    [[ -n "$name" ]] && BASE_SOURCE="base of this branch's pull request"
  fi
  if [[ -z "$name" ]]; then
    name="$(read_setting base_branch)"
    [[ -n "$name" ]] && BASE_SOURCE="base_branch setting"
  fi
  if [[ -n "$name" ]]; then
    # Settings may say origin/develop or develop; a PR base is always a bare name.
    if [[ -n "$DEFAULT_REMOTE" && "$name" != "$DEFAULT_REMOTE"/* ]]; then
      name="$DEFAULT_REMOTE/$name"
    fi
    BASE_REF="$name"
    return
  fi
  if [[ -n "$DEFAULT_REMOTE" ]] && name=$(git symbolic-ref -q --short "refs/remotes/$DEFAULT_REMOTE/HEAD"); then
    BASE_REF="$name"; BASE_SOURCE="$DEFAULT_REMOTE's default branch"
    return
  fi
  for name in develop main master; do
    if git rev-parse --verify --quiet "refs/remotes/$DEFAULT_REMOTE/$name" &>/dev/null; then
      BASE_REF="$DEFAULT_REMOTE/$name"; BASE_SOURCE="first of develop/main/master on $DEFAULT_REMOTE"
      return
    fi
  done
}

# --- Decide what to compare ---------------------------------------------------
# Each side is a ref plus a label for the report. For the no-argument form the
# left side is the working copy itself (PATH1 preset) and the right is a SHA.

PATH1=""
if [[ $# -eq 0 ]]; then
  find_base_ref
  if [[ -z "$BASE_REF" ]]; then
    echo "Error: could not tell which branch '$CURRENT_BRANCH' is based on (no pull request, base_branch setting, $DEFAULT_REMOTE/HEAD, develop, main or master)." >&2
    echo "Give the base explicitly, e.g. '$DEFAULT_REMOTE/main'." >&2
    exit $NEEDS_AGENT_EXIT
  fi
  [[ -z "$DEFAULT_REMOTE" ]] || fetch_quietly "$DEFAULT_REMOTE" "${BASE_REF#"$DEFAULT_REMOTE"/}"
  if ! MERGE_BASE=$(git merge-base HEAD "$BASE_REF" 2>/dev/null); then
    echo "Error: '$CURRENT_BRANCH' and '$BASE_REF' share no history." >&2
    exit 1
  fi
  PATH1="$WORKING_COPY"
  BRANCH1="$CURRENT_BRANCH"
  LABEL1="working copy of $CURRENT_BRANCH, uncommitted changes included"
  BRANCH2="$MERGE_BASE"
  LABEL2="merge-base with $BASE_REF @ ${MERGE_BASE:0:10} ($BASE_SOURCE)"
  TEMP_NAME2="base-${BASE_REF}"
elif [[ $# -eq 1 ]]; then
  BRANCH1="$CURRENT_BRANCH"; LABEL1="$CURRENT_BRANCH"
  BRANCH2=$(resolve_ref "$1"); LABEL2="$BRANCH2"
  TEMP_NAME2="$BRANCH2"
else
  BRANCH1=$(resolve_ref "$1"); LABEL1="$BRANCH1"
  BRANCH2=$(resolve_ref "$2"); LABEL2="$BRANCH2"
  TEMP_NAME2="$BRANCH2"
fi

TEMP_WORKTREES=()
TEMP_MARKER=".branch-compare-tmp-"

# Remove the temporary worktrees, asking first unless --no-prompt/--background.
cleanup_temps() {
  if [[ ${#TEMP_WORKTREES[@]} -eq 0 ]]; then
    return
  fi
  echo ""
  echo "Temporary worktrees were created:"
  for wt in "${TEMP_WORKTREES[@]}"; do
    echo "  $wt"
  done
  local answer="y"
  if [[ "$NO_PROMPT" != true ]]; then
    read -rp "Delete them? [Y/n] " answer
  fi
  if [[ "$answer" != "n" && "$answer" != "N" ]]; then
    for wt in "${TEMP_WORKTREES[@]}"; do
      echo "Removing $wt ..."
      git worktree remove --force "$wt"
    done
    echo "Done."
  else
    echo "Kept. Remove manually with: git worktree remove <path>"
  fi
}

# Print a worktree path that shows the given ref ($1). Reuses the worktree that
# has the branch checked out; for a bare SHA, reuses a clean worktree sitting
# exactly on that commit; otherwise creates a temporary detached worktree named
# after $2 (default: the ref).
path_for_branch() {
  local branch="$1" name="${2:-$1}"
  local path

  # Check existing worktrees for this branch (local and remote-tracking refs)
  path=$(git worktree list --porcelain | awk -v branch="$branch" '
    /^worktree / { wt = substr($0, 10) }
    /^branch /   { if (substr($0, 8) == "refs/heads/" branch) print wt }
    /^branch /   { if (substr($0, 8) == "refs/remotes/" branch) print wt }
  ')

  if [[ -n "$path" ]]; then
    echo "$path"
    return
  fi

  # Resolve the ref to a commit for --detach worktree
  local ref
  if git rev-parse --verify --quiet "refs/heads/$branch" &>/dev/null; then
    ref="refs/heads/$branch"
  elif git rev-parse --verify --quiet "refs/remotes/$branch" &>/dev/null; then
    ref="refs/remotes/$branch"
  elif ref=$(git rev-parse --verify --quiet "$branch^{commit}"); then
    # A SHA, tag or other commit-ish. A worktree already at exactly this commit
    # with nothing modified shows the same files, and saves a checkout.
    local wt
    while IFS= read -r wt; do
      if [[ "$wt" != "$WORKING_COPY" && -z "$(git -C "$wt" status --porcelain 2>/dev/null)" ]]; then
        echo "$wt"
        return
      fi
    done < <(git worktree list --porcelain | awk -v sha="$ref" '
      /^worktree / { wt = substr($0, 10) }
      /^HEAD /     { if (substr($0, 6) == sha) print wt }')
  else
    echo "Error: could not resolve '$branch' to a ref." >&2
    return 1
  fi

  # Create a temporary worktree. The name keeps only path-safe characters, so
  # commit-ish syntax such as HEAD~1 or v1.0^ cannot reach the file system.
  local sanitized
  sanitized=$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '-')
  local tmpdir
  tmpdir="$WORKING_COPY/../${TEMP_MARKER}${sanitized}-$$"
  echo "Creating temporary worktree for '$name' at $tmpdir ..." >&2
  git worktree add --quiet --detach "$tmpdir" "$ref" >/dev/null
  # NOTE: this function is called via $(...), i.e. in a subshell, so it cannot
  # append to the parent's TEMP_WORKTREES. The caller recognises temp paths by
  # the TEMP_MARKER pattern and registers them itself.
  echo "$tmpdir"
}

[[ -n "$PATH1" ]] || PATH1=$(path_for_branch "$BRANCH1")
PATH2=$(path_for_branch "$BRANCH2" "$TEMP_NAME2")

# Register temp worktrees in the parent shell (see NOTE in path_for_branch), and
# clean them up on ANY exit — including a failure part-way through — rather than
# only on the happy path.
for p in "$PATH1" "$PATH2"; do
  case "$p" in
    *"/${TEMP_MARKER}"*"-$$") TEMP_WORKTREES+=("$p") ;;
  esac
done
trap cleanup_temps EXIT

echo "Comparing:"
echo "  Left:  $PATH1  ($LABEL1)"
echo "  Right: $PATH2  ($LABEL2)"
echo "  Tool:  $COMPARE_TOOL"
if [[ -n "$FILTER_SOURCE" ]]; then
  echo "  Filter: $FILTER_SOURCE"
fi

# Build command with optional filters
EXTRA_ARGS=()
if [[ -n "$FILTER_STRING" ]]; then
  EXTRA_ARGS+=("-filters=$FILTER_STRING")
fi

# ${arr[@]+"${arr[@]}"}: an empty array is an unbound variable under `set -u`
# on bash < 4.4 (macOS ships 3.2), so plain "${EXTRA_ARGS[@]}" aborts whenever no
# filter applies. Same idiom as the `set --` above.
if [[ "$BACKGROUND" == true ]]; then
  # Hand the tool and the cleanup to a detached subshell, so this script returns
  # while the comparison is still open.
  trap - EXIT
  LOG="${TMPDIR:-/tmp}/branch-compare-$$.log"
  (
    trap cleanup_temps EXIT
    "${COMPARE_CMD[@]}" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} "$PATH1" "$PATH2"
  ) </dev/null >"$LOG" 2>&1 &
  echo "  Opened in the background (pid $!); temporary worktrees are removed when it closes. Log: $LOG"
  disown
else
  echo ""
  "${COMPARE_CMD[@]}" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} "$PATH1" "$PATH2"
fi
