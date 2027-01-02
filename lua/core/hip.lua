-- Lint HIP buffers using the local HIP-CPU headers, without launching a kernel.
local api = vim.api
local ns = api.nvim_create_namespace("hip-lint")
local group = api.nvim_create_augroup("HipLint", { clear = true })
local pending = {}
local project = vim.env.HOME .. "/projects/learning-gpus/"

local function hip_cpp(_, buf)
  for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, 100, false)) do
    if line:match('^%s*#%s*include%s*[<"]hip/') or line:find("hipLaunchKernelGGL", 1, true) then
      return "hip"
    end
  end
end

vim.filetype.add({
  extension = { hip = "hip", hiph = "hip" },
  pattern = {
    [".*%.cpp"] = hip_cpp, [".*%.cc"] = hip_cpp, [".*%.cxx"] = hip_cpp,
    [".*%.h"] = hip_cpp, [".*%.hpp"] = hip_cpp, [".*%.hxx"] = hip_cpp,
  },
})
vim.treesitter.language.register("cpp", "hip")

local function compiler(dir)
  local root = vim.fs.root(dir, { ".git", "CMakeLists.txt" }) or dir
  local flags = { "-std=c++17", "-Wall", "-Wextra", "-fsyntax-only",
    "-fdiagnostics-color=never", "-Wno-pragma-once-outside-header",
    "-I", root .. "/include", "-iquote", dir }
  if vim.fn.executable("hipcc") == 1 then
    return vim.list_extend({ "hipcc", "-x", "hip" }, flags)
  end

  local data = vim.env.XDG_DATA_HOME or (vim.env.HOME .. "/.local/share")
  local headers = vim.fn.glob(data .. "/archtune/hip-cpu-*/include/hip/hip_runtime.h", false, true)
  local cxx = vim.env.ARCHTUNE_HIP_CPU_CXX
  if not cxx and vim.fn.has("mac") == 1 then
    local versions = vim.fn.glob("/opt/homebrew/opt/gcc/bin/g++-[0-9]*", false, true)
    table.sort(versions, function(a, b)
      return tonumber(a:match("(%d+)$")) > tonumber(b:match("(%d+)$"))
    end)
    cxx = versions[1]
  end
  cxx = cxx or "g++"
  if not headers[1] or vim.fn.executable(cxx) ~= 1 then
    vim.notify_once("HIP lint needs hipcc or HIP-CPU with GNU C++.", vim.log.levels.WARN)
    return
  end
  local args = { cxx, "-x", "c++", "-pthread", "-fopenmp-simd", "-fdiagnostics-column-unit=byte",
    "-fno-diagnostics-show-caret", "-isystem", vim.fs.dirname(vim.fs.dirname(headers[1])) }
  if vim.fn.isdirectory("/opt/homebrew/opt/tbb/include") == 1 then
    vim.list_extend(args, { "-isystem", "/opt/homebrew/opt/tbb/include" })
  end
  return vim.list_extend(args, flags)
end

local function diagnostics(result)
  local items = {}
  for line in (result.stderr or ""):gmatch("[^\n]+") do
    local row, col, kind, message = line:match("^<stdin>:(%d+):(%d+): ([^:]+): (.+)$")
    if row and kind ~= "note" then
      table.insert(items, {
        lnum = tonumber(row) - 1,
        col = tonumber(col) - 1,
        severity = kind == "warning" and vim.diagnostic.severity.WARN or vim.diagnostic.severity.ERROR,
        source = "HIP",
        message = message,
      })
    end
  end
  if result.code ~= 0 and #items == 0 then
    items[1] = { lnum = 0, col = 0, source = "HIP", severity = vim.diagnostic.severity.ERROR,
      message = vim.trim(result.stderr or ""):match("[^\n]+") or "HIP compiler failed" }
  end
  return items
end

local function lint(buf, delay)
  local previous = pending[buf]
  if previous and previous.job then previous.job:kill(15) end
  local request = {}
  pending[buf] = request
  local function current()
    return pending[buf] == request and api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "hip"
  end
  vim.defer_fn(function()
    if not current() then return end
    local tick = api.nvim_buf_get_changedtick(buf)
    local dir = vim.fs.dirname(api.nvim_buf_get_name(buf))
    local cmd = compiler(dir)
    if not cmd then return end
    cmd[#cmd + 1] = "-"
    local input = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
    request.job = vim.system(cmd, { cwd = dir, text = true, stdin = input, env = { LC_ALL = "C" } },
      vim.schedule_wrap(function(result)
        if current() and api.nvim_buf_get_changedtick(buf) == tick then
          pending[buf] = nil
          vim.diagnostic.set(ns, buf, diagnostics(result))
        end
      end))
  end, delay)
end

api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = "hip",
  callback = function(event)
    local buf = event.buf
    if vim.startswith(api.nvim_buf_get_name(buf), project) and api.nvim_buf_get_name(buf):match("%.hip$") then return end
    api.nvim_clear_autocmds({ group = group, buffer = buf })
    vim.bo[buf].syntax = "cpp"
    pcall(vim.treesitter.start, buf, "cpp")
    api.nvim_buf_create_user_command(buf, "HipLint", function() lint(buf, 0) end, {})
    api.nvim_create_autocmd({ "BufWritePost", "TextChanged", "TextChangedI" }, {
      buffer = buf, group = group,
      callback = function(ev) lint(buf, ev.event == "BufWritePost" and 0 or 500) end,
    })
    api.nvim_create_autocmd("BufWipeout", {
      buffer = buf, group = group, once = true,
      callback = function()
        local request = pending[buf]
        pending[buf] = nil
        if request and request.job then request.job:kill(15) end
      end,
    })
    lint(buf, 0)
  end,
})

-- Use the lab compilers for saved GPU exercises.
api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
  group = api.nvim_create_augroup("GpuExercises", { clear = true }),
  pattern = { project .. "*.cu", project .. "*.hip" },
  callback = function(event)
    local buf = event.buf
    vim.b[buf].gpu_exercise = true
    local tick = api.nvim_buf_get_changedtick(buf)
    vim.system({ project .. "run.sh", api.nvim_buf_get_name(buf) }, { text = true, env = { GPU_LINT_ONLY = "1" } },
      vim.schedule_wrap(function(result)
        if not api.nvim_buf_is_valid(buf) or api.nvim_buf_get_changedtick(buf) ~= tick then return end
        result.stderr = result.stderr:gsub("main%.hip:", "<stdin>:")
          :gsub('"?main%.cu"?%((%d+)%)%s*:%s*([%a ]+) #%d+%-?%a?:', "<stdin>:%1:1: %2:")
          :gsub('"?main%.cu"?%((%d+)%)%s*:%s*', "<stdin>:%1:1: ")
        local items = diagnostics(result)
        for _, item in ipairs(items) do item.source = "GPU" end
        vim.diagnostic.set(ns, buf, items)
      end))
  end,
})
