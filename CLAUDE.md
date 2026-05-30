# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Purpose

`setup-sdd-agents.bat` consolidates AI assistant skill/agent directories from multiple tools (`.claude`, `.cursor`, `.gemini`, `.codex`, `.github`) into a single `.agents/` directory, then creates Windows junction links back from each tool's expected path to the shared location.

**Usage:**
```batch
setup-sdd-agents.bat [TARGET_ROOT_PATH]
```
If `TARGET_ROOT_PATH` is omitted, the current working directory is used.

## Architecture

The script is a single `.bat` file that bootstraps an embedded PowerShell session. All logic runs inside the PowerShell block.

**Execution flow:**

1. **Resolve phase** — validate and canonicalize `TARGET_ROOT_PATH`; create `.agents/skills` and `.agents/agents`
2. **Merge phase** — for each source-to-destination mapping, call `Merge-Directory` which: backs up source files to `.migration-backups/agents-consolidation-<timestamp>/`, compares timestamps/sizes, moves files intelligently, then removes the now-empty source dir
3. **Link phase** — call `New-Junction` for each tool path; skips if junction already exists
4. **Cleanup phase** — prune empty config folders, append new entries to `.gitignore`

**Source → Destination mappings:**
| Source | Destination |
|---|---|
| `.claude\skills` | `.agents\skills` |
| `.cursor\skills` | `.agents\skills` |
| `.gemini\skills` | `.agents\skills` |
| `.gemini\agents` | `.agents\agents` |
| `.codex\agents` | `.agents\agents` |
| `.github\skills` | `.agents\skills` |

**Key functions:**

| Function | Role |
|---|---|
| `Resolve-TargetRoot` | Validate and resolve the target directory |
| `Resolve-InRoot` | Safely resolve sub-paths, rejecting path-traversal attempts |
| `Merge-Directory` | Core migration: backup → compare → move/overwrite/keep → cleanup |
| `New-Junction` | Create a Windows directory junction via `cmd /c mklink /J` |
| `Test-ReparsePoint` | Detect existing junctions/symlinks before creating |
| `Add-GitIgnoreEntries` | Append entries to `.gitignore` idempotently |
| `Remove-EmptyConfigFolder` | Prune empty parent config dirs after migration |

## Key Implementation Details

- **PowerShell version:** Must be compatible with PowerShell 5.1 (no `??`, `?.`, or `&&`/`||` pipeline operators)
- **Idempotency:** Safe to run multiple times — junctions are skipped if they exist; each backup gets a fresh timestamp
- **Merge logic:** target file wins if it is newer *or* larger; source file wins otherwise
- **Path safety:** `Resolve-InRoot` explicitly rejects any resolved path that escapes `TARGET_ROOT`
- **Error handling:** `$ErrorActionPreference = 'Stop'` — any unexpected error aborts the script
- **Junction creation:** Uses `cmd /c mklink /J` (Windows-only, no elevation required for directories)

## Testing Manually

There is no automated test suite. To verify a change:

1. Create a temporary directory with sample `.claude/skills`, `.cursor/skills`, `.gemini/agents`, etc.
2. Run the script against it: `setup-sdd-agents.bat C:\path\to\temp\dir`
3. Confirm `.agents/skills` and `.agents/agents` contain the expected files
4. Confirm junction links exist at each tool path using `dir /al` (shows `<JUNCTION>` entries)
5. Confirm `.migration-backups/` contains backed-up originals
6. Confirm `.gitignore` was updated with the new symlink paths
