-- PR review via pr-diff.nvim (github.com/guilherme-grimm/pr-diff.nvim).
-- Lazy-installed from GitHub. To iterate locally again, add:
--   dir = vim.fn.expand '~/projects/pr-diff.nvim',
-- See the plugin's README for the full walkthrough (keymaps, LSP, gotchas).

return {
  {
    -- iterating locally: comment feature WIP. To switch back to the published
    -- GitHub version, remove `dir`/`name` and use 'guilherme-grimm/pr-diff.nvim'.
    dir = vim.fn.expand '~/projects/pr-diff.nvim',
    name = 'pr-diff.nvim',
    dependencies = {
      -- maintained fork of sindrets/diffview.nvim (abandoned since 2024)
      'dlyongemallo/diffview.nvim',
    },
    cmd = { 'ReviewPR' },
    opts = {},
  },
}
