local M = {}
local fn, api, uv = vim.fn, vim.api, vim.uv
local profiles, pending = {}, {}
local src, nixpkgs, cache

local function json(path)
  if fn.filereadable(path) == 0 then return {} end
  local ok, value = pcall(vim.json.decode, table.concat(fn.readfile(path), '\n'))
  return ok and type(value) == 'table' and value or {}
end

function M.detect(buf, include_directory)
  local file, ft = api.nvim_buf_get_name(buf), vim.bo[buf].filetype
  local directory = ft == 'netrw' and vim.b[buf].netrw_curdir or nil
  if not directory and fn.isdirectory(file) == 1 then directory = file end
  if directory then
    if not include_directory then return end
  elseif file == '' or vim.bo[buf].buftype ~= '' then return end
  local dir = directory or vim.fs.dirname(file)
  local fallback
  local parent = dir
  while parent do
    for _, p in ipairs(profiles) do
      if directory or vim.tbl_contains(p.filetypes, ft) then
        if not directory and p.standalone then fallback = fallback or p end
        for _, marker in ipairs(p.markers) do
          if (not directory or marker ~= '.git') and uv.fs_stat(parent .. '/' .. marker) then return p, parent end
        end
      end
    end
    if uv.fs_stat(parent .. '/.git') then break end
    local nextdir = vim.fs.dirname(parent)
    parent = nextdir ~= parent and nextdir or nil
  end
  if fallback then return fallback, dir end
end

local function context(buf, include_directory)
  local p, root = M.detect(buf, include_directory)
  if not p then return end
  local bin = p.link .. '/bin'
  local path = vim.env.PATH .. ':' .. bin .. ':' .. fn.stdpath('data') .. '/mason/bin'
  if p.tasks == 'web' then path = root .. '/node_modules/.bin:' .. path end
  local function which(exe)
    for dir in (path .. ':'):gmatch('([^:]+):?') do
      local candidate = dir .. '/' .. exe
      if fn.executable(candidate) == 1 then return candidate end
    end
  end
  return {p = p, root = root, buf = buf, env = {PATH = path}, which = which, json = json}
end

local function install(c, explicit, done)
  local p = c.p
  if uv.fs_stat(p.link) then return done() end
  if pending[p.id] then table.insert(pending[p.id], done); return end
  if not explicit and uv.fs_stat(p.link .. '.skip') then return end
  pending[p.id] = {done}
  vim.schedule(function()
    vim.ui.select({'Fetch tools', 'Skip'}, {prompt = p.id .. ': ' .. table.concat(p.packages, ', ')}, function(choice)
      if choice ~= 'Fetch tools' then
        if choice == 'Skip' then fn.writefile({}, p.link .. '.skip') end
        pending[p.id] = nil
        return
      end
      vim.notify('Fetching ' .. p.id .. ' tools; you can keep editing.')
      vim.system({'nix-build', src .. '/bundles.nix', '--arg', 'pkgs', 'import ' .. nixpkgs .. ' {}',
        '-A', p.id, '-o', p.link}, {text = true}, vim.schedule_wrap(function(result)
        local callbacks = pending[p.id]; pending[p.id] = nil
        if result.code ~= 0 then return vim.notify(result.stderr, vim.log.levels.ERROR) end
        for _, callback in ipairs(callbacks) do callback() end
      end))
    end)
  end)
end

local function expand(c, argv)
  local vars = {['$pid'] = tostring(fn.getpid()), ['$file'] = api.nvim_buf_get_name(c.buf),
    ['$workspace'] = cache .. '/jdtls/' .. fn.sha256(c.root)}
  return vim.tbl_map(function(arg) return vars[arg] or arg end, argv)
end

local function attach(buf)
  if not api.nvim_buf_is_loaded(buf) then return end
  local c = context(buf)
  if not c then return end
  local ft = vim.bo[buf].filetype
  local missing = false
  for _, s in ipairs(c.p.servers or {}) do
    local pkg = s.dependency and json(c.root .. '/package.json') or {}
    if (not s.filetypes or vim.tbl_contains(s.filetypes, ft)) and
        (not s.dependency or (pkg.dependencies or {})[s.dependency] or (pkg.devDependencies or {})[s.dependency]) then
      local cmd = expand(c, s.cmd)
      local exe = c.which(cmd[1])
      if exe then
        local name = cmd[1]; cmd[1] = exe
        local defaults = s.config and vim.lsp.config[s.config] or {}
        local config = vim.tbl_deep_extend('force', defaults or {}, {name = s.config or name,
          cmd_env = c.env, cmd_cwd = c.root, root_dir = c.root, settings = s.settings or {}})
        config.cmd = cmd -- never merge argv with upstream's launcher
        vim.lsp.start(config, {bufnr = buf})
      else missing = true end
    end
  end
  if missing and not uv.fs_stat(c.p.link) then install(c, false, function() attach(buf) end) end
end

local function format(c)
  if not c.p.formatter then return vim.lsp.buf.format({bufnr = c.buf, async = true}) end
  local cmd = expand(c, c.p.formatter)
  if not c.which(cmd[1]) then
    if not uv.fs_stat(c.p.link) then return install(c, true, function() if api.nvim_buf_is_loaded(c.buf) then format(c) end end) end
    return vim.notify('Missing formatter: ' .. cmd[1], vim.log.levels.ERROR)
  end
  cmd[1] = c.which(cmd[1])
  local tick = api.nvim_buf_get_changedtick(c.buf)
  local input = table.concat(api.nvim_buf_get_lines(c.buf, 0, -1, false), '\n') .. '\n'
  vim.system(cmd, {cwd = c.root, env = c.env, stdin = input, text = true}, vim.schedule_wrap(function(r)
    if r.code ~= 0 then return vim.notify(r.stderr, vim.log.levels.ERROR) end
    if api.nvim_buf_is_loaded(c.buf) and api.nvim_buf_get_changedtick(c.buf) == tick then
      api.nvim_buf_set_lines(c.buf, 0, -1, false, vim.split(r.stdout:gsub('\n$', ''), '\n', {plain = true}))
    end
  end))
end

function M.setup(source, packages, ids)
  src, nixpkgs, cache = source, packages, fn.stdpath('data') .. '/project-editor'
  fn.mkdir(cache, 'p')
  for _, id in ipairs(vim.tbl_keys(ids)) do
    local p = json(src .. '/profiles/' .. id .. '.json'); p.id = id
    p.link = cache .. '/' .. vim.fs.basename(ids[id]); table.insert(profiles, p)
  end
  table.sort(profiles, function(a,b) return a.id < b.id end)
  api.nvim_create_autocmd('FileType', {callback = function(e) attach(e.buf) end})
  api.nvim_create_autocmd('LspAttach', {callback = function(e)
    local client = vim.lsp.get_client_by_id(e.data.client_id)
    if client and client:supports_method('textDocument/completion') then
      vim.lsp.completion.enable(true, client.id, e.buf, {autotrigger = true})
    end
    vim.keymap.set('n', 'gd', vim.lsp.buf.definition, {buffer = e.buf})
  end})
  local function command(name, action, include_directory)
    api.nvim_create_user_command(name, function()
      local c = context(api.nvim_get_current_buf(), include_directory)
      if c then action(c) else vim.notify('No project profile for this file') end
    end, {})
  end
  command('ProjectInfo', function(c) vim.notify(c.p.id .. ': ' .. c.root) end, true)
  command('ProjectTools', function(c) install(c, true, function() attach(c.buf) end) end, true)
  command('ProjectFormat', format)
  api.nvim_create_user_command('ProjectTasks', function(opts)
    local function open(c) if c then require('project_editor.tasks').open(c, install) end end
    if not opts.bang then
      local c = context(api.nvim_get_current_buf(), true)
      if not c then return vim.notify('No project profile for this file') end
      return open(c)
    end
    local projects = {}
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if api.nvim_buf_is_loaded(buf) then
        local c = context(buf, true)
        if c then projects[c.p.id .. ': ' .. c.root] = c end
      end
    end
    vim.ui.select(vim.fn.sort(vim.tbl_keys(projects)), {prompt = 'Open project'}, function(key) open(projects[key]) end)
  end, {bang = true})
  vim.keymap.set('n', '<F9>', function() require('dap').toggle_breakpoint() end)
  vim.keymap.set('n', '<F5>', function()
    if require('dap').session() then require('dap').continue() else vim.cmd.ProjectTasks() end
  end)
end
return M
