# Changelog

All notable changes to this project will be documented in this file.

Format based on [Keep a Changelog](https://keepachangelog.com/), versioned per [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [3.0.0] - 2026-12-22

### Changed
- **Breaking:** With no arguments, compares the working copy (left, uncommitted changes included) against the merge-base of `HEAD` and the branch's base (right), instead of against `develop`. The base is the open pull request's base branch, else `base_branch:` in the settings file, else `origin/HEAD`, else the first of `origin/develop`, `origin/main`, `origin/master`, fetched first. `/branch-compare:compare develop` gives the old behaviour
- The skill runs the script while it loads, before Claude reads anything, and the comparison opens in the background. Claude only interprets the arguments when the script can't resolve them as refs

### Added
- `remote:develop`, `remote/develop` and `origin:develop` are read as `origin/develop`
- A ticket key or fragment of a branch name (`BTI-346`) resolves to the one branch that contains it
- `--background` returns at once and deletes temporary worktrees when the diff tool closes
- Exit code 2 when an argument is not a ref the script can resolve
- A clean worktree already at the requested commit is reused instead of checking out a temporary one

## [2.0.0] - 2026-11-27

### Added
- Either argument can be a commit SHA, tag or other commit-ish (`HEAD~1`, `v1.0^`), not only a branch name. It is checked out in a temporary detached worktree

### Changed
- **Breaking:** Renamed the skill from `branch-compare` to `compare`, so its full name is `branch-compare:compare` instead of `branch-compare:branch-compare`. Users now type `/branch-compare:compare`; `/branch-compare:branch-compare` no longer exists

## [1.2.4] - 2026-09-03

### Changed
- `unity` filter preset also excludes `.superpowers/`, `.DS_Store`, `mono_crash*`, and files named exactly `.git` (the gitlink file in a worktree; the `.git/` folder mask was already there)

## [1.2.3] - 2026-08-28

### Fixed
- Script aborted with `EXTRA_ARGS[@]: unbound variable` whenever no filter applied (no `--filter`, no settings entry, no auto-detected project type) — an empty array is unbound under `set -u` on bash 3.2
- Temporary worktrees were never cleaned up: `path_for_branch` runs in a `$(...)` subshell, so its `TEMP_WORKTREES` append never reached the parent and `cleanup_temps` always saw an empty list. Temp paths are now registered in the parent shell
- Cleanup now runs on any exit via an `EXIT` trap, so a failure after the worktree is created (such as the crash above) no longer strands it

## [1.2.2] - 2026-03-01

### Fixed
- Bash 3.2 compatibility (macOS default) — replaced `declare -A` associative array and `${var,,}` lowercase syntax with portable alternatives

## [1.2.1] - 2026-03-01

### Removed
- `/bcomp` shorthand alias — with only one skill, the command appears as just `/branch-compare` without redundant namespacing

## [1.2.0] - 2026-02-26

### Added
- Filter presets for project types: `unity`, `web`, `python`, `godot`
- Auto-detection of project type based on directory markers (e.g., Unity detected by `ProjectSettings/` + `Assets/`)
- `--filter=<preset|raw|none>` CLI flag for explicit filter control
- `filters` setting in `.claude/branch-compare.local.md` frontmatter
- Raw filter string passthrough for custom masks

## [1.1.1] - 2026-02-22

### Fixed
- YAML frontmatter in SKILL.md quoted to fix GitHub rendering error

## [1.1.0] - 2026-02-21

### Added
- `/bcomp` shorthand alias for `/branch-compare`
- Configurable diff tool via environment variable, settings file, or default
- Marketplace plugin install support (`marketplace.json`)
- `plugin.json` manifest
- macOS, Linux, and Windows/WSL platform support documentation

### Changed
- Renamed from `bcomp-branches` to `branch-compare`
- Restructured repo as marketplace with plugin subdirectory

### Fixed
- Homepage URL updated to renamed repo
- Author name corrected in `plugin.json`, `marketplace.json`, and LICENSE
- Installation commands in README

## [1.0.0] - 2026-02-20

### Added
- Initial release of branch comparison plugin for Claude Code
- Git worktree-based side-by-side branch comparison using Beyond Compare
- Automatic worktree creation and cleanup
- Interactive and non-interactive modes

[Unreleased]: https://github.com/MatthewMaker/branch-compare/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/MatthewMaker/branch-compare/compare/v1.2.4...v2.0.0
[1.2.4]: https://github.com/MatthewMaker/branch-compare/compare/v1.2.3...v1.2.4
[1.2.3]: https://github.com/MatthewMaker/branch-compare/compare/v1.2.2...v1.2.3
[1.2.2]: https://github.com/MatthewMaker/branch-compare/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/MatthewMaker/branch-compare/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/MatthewMaker/branch-compare/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/MatthewMaker/branch-compare/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/MatthewMaker/branch-compare/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/MatthewMaker/branch-compare/releases/tag/v1.0.0
