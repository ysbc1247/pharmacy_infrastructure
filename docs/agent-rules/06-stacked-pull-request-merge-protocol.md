## Stacked pull request merge protocol

- When the user says `merge`, `merge all`, or gives an equivalent direct merge instruction, identify every relevant pull request and integrate it through GitHub; a local-only merge does not satisfy the command. If multiple plausible unrelated stacks exist, ask which task or stack to merge.
- Before the first merge, inspect every stack PR's status, head branch, immediate base branch, reviews, required checks, and full head SHA. Stop before mutating any stack branch if a required stack PR is blocked.
- Merge a stack from its tip back toward its base while preserving every immediate-parent PR base. For `main <- A <- B <- C`, merge PR `C` into `B`, then PR `B` into `A`, and only then merge PR `A` into `main`.
- Do not retarget child PRs to `main`, create a separate tip-to-main roll-up PR, merge `A` into `main` before its descendants, or merge each shard into `main`. The final base-shard merge must be the stack's only `main` mutation so main-branch CI/CD triggers once.
- Use merge commits for every step and preserve the logical commit history; do not squash unless the user explicitly asks. Before each merge, re-fetch the PR's current full 40-character head SHA and guard the merge with `gh pr merge <pr> --merge --match-head-commit <sha>`.
- After each child-to-parent merge, refresh the updated parent PR and wait for its required checks before merging it into its own parent. Intermediate PR checks may rerun, but no intermediate stack branch may be pushed or merged directly to `main`.
- Keep a parent branch alive while any open child PR targets it. Delete or prune a merged branch only after confirming no open pull request uses it as either `baseRefName` or `headRefName`.
- After the base-shard PR reaches `main`, update local `main` from `origin/main` and report every merged PR, child-to-parent merge, branch, commit range, and final main merge SHA.
- Resolve mechanical, low-risk conflicts locally. Stop for product, strategy, data, or research judgment. Never force-merge a failing or review-blocked PR unless the user explicitly authorizes that exact action.

