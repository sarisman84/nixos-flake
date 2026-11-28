{
  lib,
  utilities,
  ...
}: {
  # Import all .nix files from a directory as an attrset keyed by filename.
  mkSharedImports = directory: let
    modules = utilities.getNixFileNames directory;
  in
    builtins.listToAttrs (
      map (module: {
        name = lib.removeSuffix ".nix" module;
        value = import "${directory}/${module}";
      })
      modules
    );

  # Evaluate all host.nix files under hostsDir via evalModules.
  getHosts = hostsDir: projectTypes: let
    hostEntries = utilities.getDirectoryNames hostsDir;
    entryFor = entry: let
      host = (lib.evalModules {
        modules = [projectTypes (hostsDir + "/${entry}/host.nix")];
      }).config.host;
    in if host.name == entry then lib.nameValuePair host.name host
       else throw "Host directory '${entry}' disagrees with host.name '${host.name}'";
  in
    builtins.listToAttrs (map entryFor hostEntries);

  # Resolve the desktop environment path for a host.
  getDesktopEnv = desktopEnvDir: host: "${desktopEnvDir}/${host.desktopEnv}/default.nix";
}
