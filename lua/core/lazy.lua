-- ~/.config/nvim/lua/core/lazy.lua

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.loop.fs_stat(lazypath) then
  local result = vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable", -- latest stable release
    lazypath,
  })
  assert(vim.v.shell_error == 0, result)

  local lockfile = vim.fn.stdpath("config") .. "/lazy-lock.json"
  if vim.fn.filereadable(lockfile) == 1 then
    local versions = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
    local commit = vim.tbl_get(versions, "lazy.nvim", "commit")
    if commit then
      result = vim.fn.system({ "git", "-C", lazypath, "checkout", "--detach", commit })
      assert(vim.v.shell_error == 0, result)
    end
  end
end
vim.opt.rtp:prepend(lazypath)

-- Allow managed workstations to follow the checked-in plugin versions.
local auto_update = vim.env.NVIM_AUTO_UPDATE ~= "0"

-- Setup lazy.nvim
-- The first argument "plugins" tells lazy.nvim to look for plugin specs
-- in a directory named "lua/plugins/"
require("lazy").setup("plugins", {
  -- You can configure lazy.nvim itself here, e.g.:
  checker = {
    enabled = auto_update, -- Check for plugin updates automatically
    notify = false, -- Updates are applied automatically below
  },
  change_detection = {
    enabled = true,
    notify = true, -- Notify when a plugin has changes (e.g., from git)
  },
  performance = {
    rtp = {
      -- disable some rtp plugins, add more to your liking
      disabled_plugins = {
        "gzip",
        -- "matchit",
        -- "matchparen",
        -- "netrwPlugin",
        "tarPlugin",
        "tohtml",
        "tutor",
        "zipPlugin",
      },
    },
  },
  ui = { border = "rounded" },
  -- You can add a UI for lazy.nvim, for example:
  -- ui = {
  --   border = "rounded", -- or "single", "double", "shadow"
  --   title = " LazyNvim Plugins ",
  --   -- Other UI options...
  -- },
  -- Install plugins in debug mode (verbose logging)
  -- debug = true,
})

if auto_update then
  vim.api.nvim_create_autocmd("User", {
    group = vim.api.nvim_create_augroup("LazyAutoUpdate", { clear = true }),
    pattern = "LazyCheck",
    callback = function()
      if require("lazy.status").has_updates() then
        require("lazy").update({ show = false })
      end
    end,
  })
end
