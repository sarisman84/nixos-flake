local M = {}
local fn, uv = vim.fn, vim.uv

function M.open(c, install)
  local root, items = c.root, {}
  local state = fn.stdpath('state') .. '/project-editor/' .. fn.sha256(root .. ':' .. c.p.id)
  fn.mkdir(state, 'p')
  local function last(key, default)
    local path = state .. '/' .. key
    return fn.filereadable(path) == 1 and fn.readfile(path)[1] or default
  end
  local function remember(key, value) fn.writefile({value}, state .. '/' .. key) end
  local function exists(path) return uv.fs_stat(root .. '/' .. path) ~= nil end
  local function wrapper(file, fallback)
    local parent = root
    while parent do
      if uv.fs_stat(parent .. '/' .. file) then return parent .. '/' .. file end
      if uv.fs_stat(parent .. '/.git') then break end
      local nextdir = vim.fs.dirname(parent); parent = nextdir ~= parent and nextdir or nil
    end
    return fallback
  end
  local function terminal(cmd)
    vim.cmd('botright new')
    local id = fn.jobstart(cmd, {term = true, cwd = root, env = c.env})
    if id > 0 then vim.cmd.startinsert() else vim.notify('Could not start ' .. cmd[1], vim.log.levels.ERROR) end
  end
  local function run(argv)
    local cmd = vim.deepcopy(argv)
    local exe = cmd[1]:sub(1,1) == '/' and cmd[1] or c.which(cmd[1])
    if not exe then
      if not uv.fs_stat(c.p.link) then return install(c, true, function() run(argv) end) end
      return vim.notify('Missing executable: ' .. cmd[1], vim.log.levels.ERROR)
    end
    cmd[1] = exe; terminal(cmd)
  end
  local function add(label, action)
    items[label] = type(action) == 'function' and action or function() run(action) end
  end
  local function input(key, prompt, default, completion, use)
    vim.ui.input({prompt = prompt, default = last(key, default), completion = completion}, function(value)
      if value and value ~= '' then remember(key, value); use(value) end
    end)
  end
  for name, cmd in pairs(c.p.commands or {}) do add(name, cmd) end
  if c.p.tasks == 'web' then
    local pkg = c.json(root .. '/package.json')
    local pm = (pkg.packageManager or ''):match('^(%w+)@') or
      (exists('pnpm-lock.yaml') and 'pnpm' or exists('yarn.lock') and 'yarn' or 'npm')
    for name in pairs(pkg.scripts or {}) do add(pm .. ' run ' .. name, {pm, 'run', name}) end
    add('Debug: attach to Node inspector', function()
      input('port', 'Local Node inspector port: ', '9229', nil, function(port) run({'node','inspect','127.0.0.1:' .. port}) end)
    end)
  elseif c.p.tasks == 'java' then
    if exists('pom.xml') then
      local mvn = wrapper('mvnw', 'mvn')
      for _, goal in ipairs({'package', 'test', 'verify'}) do add('Maven: ' .. goal, {mvn, goal}) end
    end
    if exists('gradlew') or exists('build.gradle') or exists('build.gradle.kts') then
      local gradle = wrapper('gradlew', 'gradle')
      for _, goal in ipairs({'build', 'test'}) do add('Gradle: ' .. goal, {gradle, goal}) end
      add('Gradle: choose project task', function()
        local function discover()
          local exe = gradle:sub(1,1) == '/' and gradle or c.which(gradle)
          if not exe then return install(c, true, discover) end
          vim.notify('Reading Gradle tasks…')
          vim.system({exe, 'tasks', '--all', '--console=plain', '-q'}, {cwd=root, env=c.env, text=true}, vim.schedule_wrap(function(r)
            if r.code ~= 0 then return vim.notify(r.stderr, vim.log.levels.ERROR) end
            local tasks = {}
            for line in r.stdout:gmatch('[^\r\n]+') do
              local name = line:match('^([%w_:%-.]+) %- ') or line:match('^([%w_:.-]+)$')
              if name and not name:match('^%-') and name ~= 'Rules' then table.insert(tasks, name) end
            end
            local previous = last('gradle', '')
            table.sort(tasks, function(a,b) if a == b then return false end; if a == previous or b == previous then return a == previous end; return a < b end)
            vim.ui.select(tasks, {prompt='Gradle task'}, function(t) if t then remember('gradle',t); run({exe,t}) end end)
          end))
        end
        discover()
      end)
    end
    add('Debug: attach to JVM', function()
      input('port', 'Local JDWP port: ', '5005', nil, function(port) run({'jdb','-attach','127.0.0.1:' .. port}) end)
    end)
  elseif c.p.tasks == 'native' then
    if exists('CMakeLists.txt') then
      add('CMake: configure debug build', {'cmake','-S','.', '-B','build','-DCMAKE_BUILD_TYPE=Debug','-DCMAKE_EXPORT_COMPILE_COMMANDS=ON'})
      add('CMake: build', {'cmake','--build','build'})
      add('CTest: test', {'ctest','--test-dir','build','--output-on-failure'})
      for _, file in ipairs({'CMakePresets.json','CMakeUserPresets.json'}) do
        local cfg = c.json(root .. '/' .. file)
        for field, base in pairs({configurePresets={'cmake'}, buildPresets={'cmake','--build'}, testPresets={'ctest'}}) do
          for _, preset in ipairs(cfg[field] or {}) do
            if not preset.hidden then add(field .. ': ' .. preset.name, vim.list_extend(vim.deepcopy(base), {'--preset', preset.name})) end
          end
        end
      end
    end
    if exists('Makefile') then
      add('Make: default target', {'make'})
      for _, line in ipairs(fn.readfile(root .. '/Makefile')) do
        local name = line:match('^([%w_./-]+)%s*:[^=]') or line:match('^([%w_./-]+)%s*:$')
        if name then add('Make: ' .. name, {'make',name}) end
      end
    end
    add('Debug: local executable', function()
      input('binary','Executable: ',root .. '/build/', 'file', function(path) run({'gdb','--args',path}) end)
    end)
    for _, pattern in ipairs({'build/*', 'build/bin/*', 'bin/*'}) do
      for _, path in ipairs(fn.globpath(root, pattern, false, true)) do
        if fn.filereadable(path) == 1 and fn.executable(path) == 1 then
          add('Debug: ' .. vim.fs.relpath(root, path), {'gdb','--args',path})
        end
      end
    end
  elseif c.p.tasks == 'unity' then
    for _, file in ipairs(fn.globpath(root, 'Assets/Settings/Build Profiles/*.asset', false, true)) do
      add('Build: ' .. vim.fs.basename(file), {'unity','build', root,'--profile',file})
    end
    add('Build: Linux player', {'unity','build',root,'--target','StandaloneLinux64'})
    for _, mode in ipairs({'EditMode','PlayMode'}) do add('Test: ' .. mode, {'unity','test',root,'--mode',mode}) end
    add('Debug: attach Unity Editor', function()
      local pid = tonumber(c.json(root .. '/Library/EditorInstance.json').process_id)
      if not pid or pid <= 0 or not uv.kill(pid, 0) then return vim.notify('Open this project in Unity and enable managed debugging first.') end
      local function debug()
        local exe = c.which('unity-debug')
        if not exe then return install(c, true, debug) end
        local dap = require('dap'); dap.adapters.unity = {type='executable',command=exe}
        dap.run({type='unity',request='launch',name=('Unity Editor (%d)'):format(pid),path=root .. '/Library/EditorInstance.json'})
      end
      debug()
    end)
  end
  local labels = vim.tbl_keys(items)
  if #labels == 0 then return vim.notify('No tasks for ' .. c.p.id .. '; use :ProjectFormat or :lua vim.diagnostic.open_float()') end
  local previous = last('task', '')
  table.sort(labels, function(a,b) if a == b then return false end; if a == previous or b == previous then return a == previous end; return a < b end)
  vim.ui.select(labels, {prompt = c.p.id .. ' — ' .. root}, function(label)
    if label then remember('task',label); items[label]() end
  end)
end
return M
