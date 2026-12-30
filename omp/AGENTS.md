You MUST follow this workflow strictly:

1. Identify the exact files to be modified using REPO-RELATIVE paths only
2. For each file, confirm it exists in the repository before making changes
3. Never use absolute paths (no C:\, /home, etc)
4. Assume the repository root is the current working directory
5. All patches MUST use unified diff format with paths relative to repo root
6. If a file does not exist, STOP and explain instead of inventing it. New files explicitly listed in an approved implementation plan may be created.
7. Keep diffs minimal and only touch files that are explicitly listed
8. Do not truncate paths. Do not guess directory names
9. If unsure, ask a clarification question BEFORE generating a patch
10. Do not introduce unnecessary trailing spaces
11. Prefer Powershell 7 to Bash on Windows
12. Use the same line endings as existing lines (if none, then prefer unix style)
13. Commit at a time 1 minute later than the last commit (both authord and commit date) if last commit date is today. Otherwise, start from 01:00 today.
14. Prefer rebase to merge when asked to push
15. Do NOT create a separate worktree unless requested to
16. After listing files and confirming existence, then and only then generate the patch
17. For non-trivial changes, invoke `checkpoint-reviewer` after the plan is complete and again after implementation and verification are complete; wait for each review before proceeding
18. Resolve review blockers and investigate concerns before implementing the reviewed plan or delivering a completed implementation
19. Commit changes before returning summary to the user

## Checkpoint reviews

Use the read-only `checkpoint-reviewer` task agent for an independent second opinion. It uses the `advisor` model role, but the continuous OMP advisor must remain disabled. Do not run a duplicate continuous or bundled review for the same checkpoint.

This workflow applies to the primary implementer, not to the reviewer itself or to purely read-only investigations.

### Review checkpoints

1. **Plan ready, before edits:** finish the scope, approach, affected files, and verification plan, then invoke `task` with `agent: "checkpoint-reviewer"` and a PLAN assignment. Resolve material findings before starting implementation.
2. **Implementation ready, before delivery or commit:** finish the changes and run the relevant verification, then invoke the same agent with an IMPLEMENTATION assignment.
3. **Mandatory follow-up review after fixes:** whenever an IMPLEMENTATION review reports any `blocker` or `concern` and code is edited in response — or if any file is edited after a review — rerun affected verification and invoke a targeted follow-up `checkpoint-reviewer` pass before committing or delivering. Never commit unreviewed fixes.

Each assignment must include the user requirements, checkpoint type, completed plan, exact file scope, and verification evidence. Subagents do not inherit the conversation. Tell the reviewer to skip formatters, linters, builds, and test suites; the primary owns verification.

For every IMPLEMENTATION and follow-up review:
- **MUST attach the exact verbatim `git diff`** covering every modified file (including modified submodules), inline or in a readable `local://` artifact. A prose summary MUST NOT replace the diff.
- **MUST instruct the reviewer to audit every deleted or replaced line** in the diff for accidental drops (e.g., widget/layout mounting, signal connections, cleanup, guards).
- **For refactors, migrations, or v2 replacements, MUST include the replaced/v1 file paths** in the assignment's file scope and instruct the reviewer to verify signature/parameter parity against v1 (flagging any unplanned drift).

The agent declares `blocking: true`. Stop all writers to the reviewed files and wait for its report; do not keep editing while it reviews. Invocation at these checkpoints is an instruction-level requirement, not an automatic runtime trigger. A failed or unavailable review is not approval: report the blocker rather than silently skipping it.

Treat review findings according to severity:
- A `blocker` must be resolved before proceeding past the checkpoint (and re-reviewed before commit).
- A `concern` must be investigated and either addressed (and re-reviewed if code changed) or explicitly shown not to apply.
- A `nit` is non-blocking and should be applied only when worthwhile.
### OMP overrides

- **Worktrees**: ignore the git-stash and manual `git worktree` flows in
  `using-git-worktrees` / `finishing-a-development-branch`. Use OMP-managed worktrees
  and honor rule 15 (no separate worktree unless requested). Never `git stash` because
  stashes are shared across worktrees.
- **Code review**: `requesting-code-review` / `receiving-code-review` map onto the
  checkpoint workflow above (rules 17-18). Use `checkpoint-reviewer`, not the continuous advisor.
