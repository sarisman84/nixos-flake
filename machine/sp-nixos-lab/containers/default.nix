# Declarative docker-compose stacks for this host.
#
# Each entry in `services.labStacks` becomes a systemd oneshot unit
# (docker-stack-<name>.service) that runs `docker compose up -d` for the
# stack. The units are wanted by
# multi-user.target, which answers the "auto-launch on deploy" question:
#
#   - every boot: all stacks with autoStart = true are started;
#   - every `nixos-rebuild switch`: switch-to-configuration restarts units
#     whose unit file changed — the generated compose file is a store path
#     that changes exactly when the stack's Nix expression changes — so the
#     changed stack is re-applied (`up -d` creates new containers, recreates
#     changed ones, prunes orphans) and untouched stacks keep running.
#
# Stack definitions are plain compose structures as Nix attrs (or a path to an
# existing docker-compose.yml). Containers deployed this way carry the normal
# compose labels, so Dockhand (https://dockhand.lab.internal) can adopt and
# manage them afterwards — Dockhand itself has no NixOS integration; this
# module is the declarative layer, Dockhand the management UI on top.
#
# Conventions for stacks:
#   - publish ports on 127.0.0.1 only and front them with Caddy (caddy.nix):
#     docker's published ports bypass the host firewall via DNAT;
#   - use named volumes or absolute host paths for volumes — the generated
#     compose file lives in the read-only Nix store, so relative paths and
#     .env files beside it don't work;
#   - anything declared here is world-readable (Nix store) — no secrets.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.labStacks;

  yaml = pkgs.formats.yaml {};

  # The compose file a stack runs against: inline definition or given path.
  stackFile = stack:
    if stack.composeFile != null
    then stack.composeFile
    else if stack.compose != null
    then yaml.generate "docker-compose.yml" stack.compose
    else throw "services.labStacks: set exactly one of `compose` or `composeFile`.";

  mkStackService = name: stack: let
    file = stackFile stack;
    compose = lib.getExe pkgs.docker-compose;
  in {
    description = "Docker compose stack: ${name}";
    after = ["docker.service" "network-online.target"];
    wants = ["network-online.target"]; # first run may need to pull images
    wantedBy = lib.optional stack.autoStart "multi-user.target";
    path = [pkgs.docker pkgs.docker-compose];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true; # stay "active" so changes are detectable
      ExecStart = "${compose} --project-name ${name} --file ${file} up -d --remove-orphans";
      ExecStop = "${compose} --project-name ${name} --file ${file} stop";
      TimeoutStartSec = "10min"; # image pulls on first deploy
    };
  };
in {
  options.services.labStacks = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule ({
      name,
      config,
      ...
    }: {
      options = {
        compose = lib.mkOption {
          type = lib.types.nullOr (lib.types.submodule {freeformType = yaml.type;});
          default = null;
          description = "Inline docker-compose definition (YAML structure as Nix attrs).";
        };

        composeFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "Path to an existing docker-compose.yml (alternative to `compose`).";
        };

        autoStart = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Start the stack on boot (and re-apply it when the config changes).";
        };
      };
    }));
    default = {};
    description = ''
      Docker compose stacks declared in Nix, applied by systemd oneshot
      services. See machine/sp-nixos-lab/containers/default.nix for the
      auto-start/auto-redeploy semantics and stack conventions.
    '';
  };

  config = lib.mkIf (cfg != {}) {
    assertions =
      [
        {
          assertion = config.virtualisation.docker.enable;
          message = "services.labStacks requires virtualisation.docker.enable = true.";
        }
      ]
      ++ lib.concatMap (name: let
        stack = cfg.${name};
      in [
        {
          assertion = builtins.match "[a-z0-9][a-z0-9_-]*" name != null;
          message = "services.labStacks.${name}: stack names must match [a-z0-9][a-z0-9_-]* (docker compose project-name rules).";
        }
        {
          assertion = (stack.compose != null) != (stack.composeFile != null);
          message = "services.labStacks.${name}: set exactly one of `compose` or `composeFile`.";
        }
      ]) (builtins.attrNames cfg);

    systemd.services =
      lib.mapAttrs' (name: stack: lib.nameValuePair "docker-stack-${name}" (mkStackService name stack))
      cfg;
  };
}
