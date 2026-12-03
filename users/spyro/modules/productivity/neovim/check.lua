-- Run with nvim --headless -l <this file>. All state and fixtures are temporary.
local fn, api = vim.fn, vim.api
local src = vim.fs.dirname(vim.fs.abspath(arg[0]))
local tmp = fn.tempname()
fn.mkdir(tmp, 'p')
vim.env.XDG_DATA_HOME = tmp .. '/data'
vim.env.XDG_STATE_HOME = tmp .. '/state'
local function write(file, text)
  fn.mkdir(vim.fs.dirname(file), 'p'); fn.writefile({text or ''}, file)
end
local profiles = {}
for _, path in ipairs(fn.glob(src .. '/profiles/*.json', false, true)) do
  local id = fn.fnamemodify(path, ':t:r')
  local p = vim.json.decode(table.concat(fn.readfile(path), '\n'))
  assert(id:match('^[a-z][a-z0-9-]*$') and #p.filetypes > 0 and #p.markers > 0 and #p.packages > 0, path)
  for _, server in ipairs(p.servers or {}) do assert(type(server.cmd[1]) == 'string', path) end
  profiles[id] = id
end
local editor = dofile(src .. '/lua/init.lua')
package.loaded['project_editor.tasks'] = dofile(src .. '/lua/tasks.lua')
editor.setup(src, '/unused', profiles)
local prompts = 0
vim.ui.select = function(_, _, cb) prompts = prompts + 1; cb('Skip') end
local root = tmp .. '/Game'
write(root .. '/ProjectSettings/ProjectVersion.txt')
write(root .. '/docs/package.json', '{"scripts":{"build":"node build.js","test":"node test.js"}}')
write(root .. '/Assets/plugin/CMakeLists.txt')
write(root .. '/mod/pom.xml')
fn.mkdir(root .. '/.git')
local function check_info(dir, expected)
  vim.cmd.edit(fn.fnameescape(dir))
  local notify, message = vim.notify, nil
  vim.notify = function(value) message = value end
  vim.cmd.ProjectInfo(); vim.notify = notify
  assert(message == expected, tostring(message))
end
check_info(root, 'unity: ' .. root)
check_info(root .. '/docs', 'web: ' .. root .. '/docs')
assert(prompts == 0)
fn.delete(root .. '/.git', 'd')
local function open(file, ft, id, expected)
  write(root .. '/' .. file); vim.cmd.edit(fn.fnameescape(root .. '/' .. file))
  vim.bo.filetype = ft
  local profile, dir = editor.detect(0)
  assert(profile and profile.id == id and dir == root .. expected, file .. ': ' .. tostring(dir))
end
open('Assets/Player.cs','cs','unity','')
open('Assets/plugin/main.cpp','cpp','native','/Assets/plugin')
open('mod/Main.java','java','java','/mod')
open('notes/todo.md','markdown','markdown','/notes')
open('config/app.yaml','yaml','yaml','/config')
open('config/tool.nix','nix','nix','/config')
open('docs/src/app.tsx','typescriptreact','web','/docs')
assert(vim.wait(1000, function() return prompts > 0 end))
vim.ui.select = function(items, _, cb)
  assert(vim.tbl_contains(items, 'npm run build') and vim.tbl_contains(items, 'npm run test'))
  cb(nil)
end
vim.cmd.ProjectTasks()
assert(fn.glob(root .. '/**/.nvim*') == '')
print('Profile schema, nested roots, standalone files, first-use prompt, and web tasks passed')
