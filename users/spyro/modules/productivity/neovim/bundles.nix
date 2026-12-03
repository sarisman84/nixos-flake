{ pkgs }:
let
  inherit (pkgs) lib;
  payload = pkgs.stdenvNoCC.mkDerivation {
    name = "unity-debug-2.7.2";
    src = pkgs.fetchurl {
      url = "https://github.com/Unity-Technologies/vscode-unity-debug/releases/download/Version-2.7.2/unity-debug-2.7.2.vsix";
      hash = "sha256-fGuxmqlRdlm1p7tIy4Hz/aYSPqQ7OlFL0+AdJWPKDS0=";
    };
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.unzip ];
    installPhase = ''
      mkdir -p "$out"
      unzip -q "$src" 'extension/bin/*' -d "$out"
    '';
  };
  adapter = pkgs.writeShellApplication {
    name = "unity-debug";
    runtimeInputs = [ pkgs.coreutils pkgs.mono ];
    text = ''
      # The adapter writes its log beside its executable. Keep DLLs in the store.
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      ln -s ${payload}/extension/bin/*.dll "$dir/"
      cp ${payload}/extension/bin/UnityDebug.exe "$dir/UnityDebug.exe"
      mono "$dir/UnityDebug.exe" "$@"
    '';
  };
  available = pkgs // {
    unity-debug = adapter;
    # OmniSharp itself needs .NET 10 even when a project targets an older SDK.
    omnisharp-roslyn = pkgs.writeShellApplication {
      name = "OmniSharp";
      runtimeInputs = [ pkgs.dotnetCorePackages.sdk_10_0 ];
      text = ''exec ${lib.getExe pkgs.omnisharp-roslyn} "$@"'';
    };
  };
  files = builtins.attrNames (builtins.readDir ./profiles);
in builtins.listToAttrs (map (file: let
  profile = builtins.fromJSON (builtins.readFile (./profiles + "/${file}"));
  id = lib.removeSuffix ".json" file;
in lib.nameValuePair id (pkgs.buildEnv {
  name = "nvim-${id}";
  paths = map (name: available.${name}) profile.packages;
  pathsToLink = [ "/bin" ];
  ignoreCollisions = true;
})) (builtins.filter (lib.hasSuffix ".json") files))
