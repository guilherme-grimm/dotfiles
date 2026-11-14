# Custom plugins (`lua/custom/plugins/`)

Personal additions on top of kickstart.nvim. Each file is a lazy.nvim spec.

## PR review: gh + diffview (`pr-diff.lua` → standalone plugin)

Side-by-side (no inline) review of GitHub pull requests, in Neovim.

Now a standalone plugin: **`~/projects/pr-diff.nvim`**
(lazy `dir:` dev-mode; swap to `guilherme-grimm/pr-diff.nvim` once
pushed). Full docs live in that repo's README. Summary:

### Commands

| Command | What it does |
|---|---|
| `:ReviewPR <url-or-number>` | `gh pr checkout`, fetch the PR's true merge-base, open side-by-side diff |
| `<leader>pr` | Prompts `:ReviewPR ` (paste URL or type number) |
| `<leader>dc` | Close the diffview tab |
| `:DiffviewOpen main..HEAD` | Reopen the review diff for the current branch |

The diff is against the PR's **merge-base** (from GitHub's compare API),
not the base branch tip — so it matches the PR's "Files changed" numbers
exactly, even when main has moved on since the PR was cut. Works for fork
PRs and shallow clones (where no local merge-base exists at all).

### Gotchas (learned the hard way)

- **Two dots, not three.** Diffview's rev parser wants `main..HEAD`.
  Git accepts `...` too, so shell-level checks pass while diffview fails
  with `Failed to parse rev 'main...HEAD'`.
- **Regular diffs are side-by-side by default.** `view.merge_tool.layout`
  is only for merge-conflict views (`diff3_*`/`diff4_mixed`); setting
  `diff2_horizontal` there is invalid config.
- **Shallow clones are fine, but have no merge-base.** `git merge-base`
  between the PR branch and `main` returns nothing in a shallow clone, so
  the fix asks GitHub's compare API for the merge-base sha and fetches
  just that commit. Never diff against the base *tip* — if main moved
  since the PR was cut, a two-tree diff shows main's own drift as changes
  (a 9-file PR looked like 3828 files, +112k/-216k).

### Keymap walkthrough (verified against the fork's config)

| Key | Action |
|---|---|
| `<tab>` / `<s-tab>` | Next / previous file's diff (main review loop) |
| `]F` / `[F` | Last / first file |
| `]c` / `[c` | Next / previous hunk in file |
| `zo` / `zc` | Open / close folds between hunks |
| `<leader>b` | Toggle the file panel |
| `<leader>e` | Focus file panel (`j`/`k` move, `<cr>` open entry) |
| `gf` | Open current file in a normal buffer (full context) — but see LSP section: prefer `<leader>gf` on the right window |
| `<leader>gf` | Open the working-tree version of the current diff file (guaranteed full LSP) |
| `<C-w>gf` | Same, in a new tab |
| `q` | Close panel / overlay |
| `<leader>dc` | Close the whole diffview tab |

Ignore `-`, `s`, `S`, `X`, `U` — those are for staging/restoring your own
work, not reviewing.

### LSP on review

Diff buffers themselves get treesitter highlighting but **no LSP** — they're
pseudo-buffers (`diffview://...git/<sha>/...`) whose fake path breaks lsp
root detection. Don't fight it. Since `:ReviewPR` does a *real* checkout,
the working tree == the PR state, and the real files get full LSP.

Verified: gopls attaches to working-tree files; the server persists across
file comparisons (one server, one workspace). Find-references answers are
the *author's* code state, not stale main.

Workflow: `<tab>` through diffs → `<leader>gf` (or `gf` from the **right**
window) → full go-to-def/references/rename → back to the diff.
Note: `gf` from the *left* (old) window opens the merge-base version,
which won't match the disk — use `<leader>gf` to always land on the PR state.

### Review workflow

1. `:ReviewPR https://github.com/grafana/grafana/pull/134844`
2. `<tab>` through every file; `gf` into anything suspicious
3. Draft comments in a scratch buffer (questions where unsure, concrete
   bugs where sure — don't submit "request changes" as a non-maintainer)
4. `gh pr view 134844 --web` to post
