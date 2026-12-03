{ pkgs, lib, flake-inputs, ... }: let
  src = ./neovim;
  bundles = import (src + /bundles.nix) { inherit pkgs; };
  # Names identify cache generations; string context would install every bundle.
  ids = lib.mapAttrs (_: bundle: builtins.unsafeDiscardStringContext bundle.outPath) bundles;
  unity = import ./neovim/unity.nix { inherit pkgs; };
  treesitter = pkgs.vimPlugins.nvim-treesitter;
  languages = [ "c" "cpp" "c_sharp" "java" "javascript" "typescript" "tsx" "html" "css" "markdown" "markdown_inline" "yaml" "nix" ];
  plugins = with pkgs.vimPlugins; {
    inherit nvchad base46;
    ui = nvchad-ui;
    "lazy.nvim" = lazy-nvim;
    "plenary.nvim" = plenary-nvim;
    inherit nvim-web-devicons nvim-lspconfig nvim-dap emmet-vim;
    inherit nvim-ts-autotag;
    inherit nvim-treesitter;
    "codecompanion.nvim" = codecompanion-nvim;
    parsers = pkgs.symlinkJoin {
      name = "nvim-project-parsers";
      paths = map (item: item.value) (builtins.genericClosure {
        startSet = map (p: { key = p.outPath; value = p; }) (lib.concatMap (lang: [ treesitter.grammarPlugins.${lang} treesitter.queries.${lang} ]) languages);
        operator = item: map (p: { key = p.outPath; value = p; }) (item.value.dependencies or []);
      });
    };
    "mason.nvim" = mason-nvim;
    "telescope.nvim" = telescope-nvim;
    "gitsigns.nvim" = gitsigns-nvim;
    nvim-unity-sync = unity.sync;
  };
in {
  home.packages = [ unity.launcher ];
  xdg.dataFile."nvim-unity".source = unity.upm;
  programs.neovim = {
    enable = true;
    withRuby = false;
    withPython3 = false;
    extraPackages = [ pkgs.ripgrep pkgs.fd ];
    initLua = ''
      require('project_editor.plugins')(vim.json.decode([[${builtins.toJSON (lib.mapAttrs (_: p: "${p}") plugins)}]]))
      require('project_editor').setup(${builtins.toJSON "${src}"}, ${builtins.toJSON flake-inputs.nixpkgs.outPath}, vim.json.decode([[${builtins.toJSON ids}]]))
    '';
  };
  xdg.configFile."nvim/lua/project_editor".source = src + /lua;
}
