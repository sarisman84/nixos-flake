{ pkgs, lib, flake-inputs, ... }: let
  src = ./neovim;
  bundles = import (src + /bundles.nix) { inherit pkgs; };
  # Names identify cache generations; string context would install every bundle.
  ids = lib.mapAttrs (_: bundle: builtins.unsafeDiscardStringContext bundle.outPath) bundles;
in {
  programs.neovim = {
    enable = true;
    withRuby = false;
    withPython3 = false;
    plugins = [ pkgs.vimPlugins.nvim-dap ];
    initLua = ''
      require('project_editor').setup(${builtins.toJSON "${src}"}, ${builtins.toJSON flake-inputs.nixpkgs.outPath}, vim.json.decode([[${builtins.toJSON ids}]]))
    '';
  };
  xdg.configFile."nvim/lua/project_editor".source = src + /lua;
}
