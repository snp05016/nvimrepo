local installed = vim.fn.stdpath("config") .. "/pack/github/start/copilot.vim"

return {
  "github/copilot.vim",
  branch = "release",
  dir = vim.uv.fs_stat(installed .. "/plugin/copilot.vim") and installed or nil,
  -- Copilot starts its completion server on VimEnter.
  lazy = false,
  init = function()
    vim.g.copilot_no_tab_map = true
  end,
  config = function()
    vim.keymap.set("i", "<C-l>", 'copilot#Accept("")', {
      expr = true,
      replace_keycodes = false,
      silent = true,
      desc = "Accept Copilot suggestion",
    })
  end,
}
