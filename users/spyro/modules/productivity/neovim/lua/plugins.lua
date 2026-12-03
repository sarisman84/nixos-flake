-- Nix supplies immutable plugin directories; Lazy owns their runtime loading.
return function(paths)
  vim.g.mapleader = ' '
  vim.g.netrw_liststyle = 3
  vim.keymap.set('n', '<leader>e', '<cmd>Lexplore<cr>', {desc = 'Toggle file tree'})
  vim.keymap.set('n', '<leader>tt', function()
    vim.cmd('botright 12split'); vim.cmd.terminal(); vim.cmd.startinsert()
  end, {desc = 'Open terminal split'})
  vim.opt.rtp:prepend(paths['lazy.nvim'])
  local function spec(name, opts)
    return vim.tbl_extend('force', {name = name, dir = paths[name]}, opts or {})
  end
  require('lazy').setup({
    spec('lazy.nvim'), spec('plenary.nvim'), spec('nvim-web-devicons'), spec('base46'), spec('ui'),
    spec('nvchad', {lazy = false, config = function()
      local path = vim.env.PATH
      require('nvchad.options')
      vim.env.PATH = path -- project tool resolution takes priority over Mason
      vim.o.timeoutlen = 1000 -- NvChad's 400ms is too tight for two-key leader chords
      vim.g.base46_cache = vim.fn.stdpath('cache') .. '/base46/' .. vim.fs.basename(paths.base46) .. '/'
      if vim.fn.filereadable(vim.g.base46_cache .. 'defaults') == 0 then require('base46').compile() end
      for _, group in ipairs({'defaults','syntax','statusline','tbline','lsp','git','telescope','mason','devicons'}) do
        dofile(vim.g.base46_cache .. group)
      end
      require('nvchad.tabufline.lazyload')
      vim.o.statusline = "%!v:lua.require('nvchad.stl.default')()"
      require('nvchad.stl.utils').autocmds()
      for lhs, fn in pairs({['<Tab>']='next', ['<S-Tab>']='prev', ['<leader>x']='close_buffer'}) do
        vim.keymap.set('n', lhs, require('nvchad.tabufline')[fn], {desc = 'Buffer: ' .. fn})
      end
    end}),
    spec('nvim-treesitter', {lazy = false}),
    spec('parsers', {lazy = false, config = function()
      vim.treesitter.language.register('c_sharp', 'cs')
      vim.treesitter.language.register('tsx', 'typescriptreact')
      vim.treesitter.language.register('javascript', 'javascriptreact')
      vim.api.nvim_create_autocmd('FileType', {pattern = {'c','cpp','cs','java','javascript','typescript',
        'javascriptreact','typescriptreact','html','css','markdown','yaml','nix'}, callback = function(e)
        vim.treesitter.start(e.buf)
      end})
    end}),
    spec('nvim-ts-autotag', {ft = {'html','javascriptreact','typescriptreact'}, opts = {}}),
    spec('nvim-lspconfig', {lazy = false}), spec('nvim-dap'),
    spec('codecompanion.nvim', {cmd = {'CodeCompanion', 'CodeCompanionChat'}, main = 'codecompanion',
      dependencies = {'plenary.nvim'}, opts = {
        interactions = {inline = {adapter = 'opencode'}, chat = {adapter = 'opencode'}},
      }, keys = {
        {'<leader>ai', '<cmd>CodeCompanion<cr>', desc = 'OpenCode inline prompt'},
        {'<leader>ai', ":<C-u>'<,'>CodeCompanion<cr>", mode = 'x', desc = 'Ask OpenCode about selection'},
        {'<leader>ac', '<cmd>CodeCompanionChat Toggle<cr>', desc = 'Toggle OpenCode chat'},
      }}),
    spec('mason.nvim', {cmd = {'Mason','MasonInstall','MasonUpdate','MasonUninstall'}, main = 'mason', opts = {PATH = 'skip'}}),
    spec('telescope.nvim', {cmd = 'Telescope', main = 'telescope', opts = {}, keys = {
      {'<leader>ff', '<cmd>Telescope find_files<cr>', desc = 'Find file'},
      {'<leader>fg', '<cmd>Telescope live_grep<cr>', desc = 'Search project text'},
      {'<leader>fb', '<cmd>Telescope buffers<cr>', desc = 'Find open buffer'},
    }}),
    spec('gitsigns.nvim', {event = {'BufReadPre','BufNewFile'}, main = 'gitsigns', opts = {}}),
    spec('emmet-vim', {ft = {'html','css','javascriptreact','typescriptreact'}}),
    spec('nvim-unity-sync', {cmd = {'Ustatus','Usync'}, config = function()
      -- Use the upstream project handler per invocation: its default entry point
      -- tracks one cwd globally and runs pkill on VimLeave.
      local function project()
        local profile, root = require('project_editor').detect(0, true)
        if not profile or profile.id ~= 'unity' then return vim.notify('Open a Unity project directory or C# file.') end
        local handler = require('unity.handler'):new(); handler.rootFolder = root
        local ok, msg = handler:validateProject()
        if not ok then return vim.notify(msg or 'Generate the Unity project files first.') end
        return handler
      end
      vim.api.nvim_create_user_command('Ustatus', function()
        local p = project(); if p then vim.notify('Unity: ' .. p:getRoot()) end
      end, {})
      vim.api.nvim_create_user_command('Usync', function()
        local p = project(); if not p then return end
        if #vim.fn.globpath(p:getRoot(), '*.csproj', false, true) > 1 or
            #vim.fs.find(function(n) return n:match('%.asmdef$') end, {path=p:getRoot() .. '/Assets',type='file'}) > 0 then
          return vim.notify('Multiple Unity assemblies: regenerate with the project’s assembly-aware Unity IDE integration.')
        end
        local ok, msg = p:resetCompileTags(); if ok then ok, msg = p:save() end
        vim.notify(msg or (ok and 'Unity project synced' or 'Sync failed'))
      end, {})
    end}),
  }, {defaults = {lazy = true}, install = {missing = false}, local_spec = false,
      lockfile = vim.fn.stdpath('state') .. '/lazy-lock.json',
      rocks = {enabled = false}, performance = {rtp = {reset = false}}})
end
