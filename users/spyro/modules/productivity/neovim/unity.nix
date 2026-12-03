{ pkgs }: {
  # nvim-unity is a Unity Package Manager package (not a Lua plugin).
  upm = pkgs.runCommand "nvim-unity-upm" {} ''
    cp -R ${pkgs.vimPlugins.nvim-unity.src} "$out"
    chmod -R u+w "$out"
    substituteInPlace "$out/Editor/NeovimPreferences.cs" --replace-fail '["kitty"] = "",' '["kitty"] = "", ["konsole"] = "-e",'
    # Upstream's generator collapses every assembly into Assembly-CSharp.
    substituteInPlace "$out/Editor/NeovimEditor.cs" \
      --replace-fail '            AssetDatabase.Refresh();' '            if (HasSeparateAssemblies()) return;
            AssetDatabase.Refresh();' \
      --replace-fail '        public void SyncIfNeeded(' '        private static bool HasSeparateAssemblies() => Directory.GetFiles(RootFolder, "*.csproj").Length > 1 || AssetDatabase.FindAssets("t:AssemblyDefinitionAsset", new[] { "Assets" }).Length > 0;

        public void SyncIfNeeded(' \
      --replace-fail '            if (Project.HasFilesBeenDeletedOrMoved())' '            if (HasSeparateAssemblies()) return;
            if (Project.HasFilesBeenDeletedOrMoved())'
  '';
  sync = pkgs.fetchFromGitHub {
    owner = "apyra";
    repo = "nvim-unity-sync";
    rev = "b556e5adaf05e69626e23025a969a981e4eeaf32";
    hash = "sha256-keRm3qvvyLi3otKwKoPF8XULoDehYt3SGIzgUP+vhrk=";
  };
  launcher = pkgs.writeShellApplication {
    name = "nvimunity";
    text = ''
      socket="$HOME/.cache/nvimunity.sock"
      if [[ ''${1:-} == --server ]]; then
        # Upstream sends an Ex command; pass the filename as an argument instead.
        pattern='^<CMD>e \+([0-9]+) (.*)<CR>$'
        [[ $2 == "$socket" && $3 == --remote-send && $4 =~ $pattern ]] || exit 2
        line=''${BASH_REMATCH[1]} file=''${BASH_REMATCH[2]}
        nvim --server "$socket" --remote "$file"
        exec nvim --server "$socket" --remote-send "<Esc>''${line}G"
      fi
      file=$(realpath -- "''${1:-.}")
      line=''${2:-+1}
      [[ $line =~ ^\+[0-9]+$ ]] || exit 2
      dir=$file
      [[ -d $dir ]] || dir=$(dirname "$dir")
      while [[ $dir != / && ! -f $dir/ProjectSettings/ProjectVersion.txt ]]; do dir=$(dirname "$dir"); done
      if [[ $dir != / ]]; then cd "$dir"; fi
      mkdir -p "$HOME/.cache"
      exec nvim --listen "$socket" "$line" -- "$file"
    '';
  };
}
