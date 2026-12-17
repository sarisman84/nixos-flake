# The actual stack declarations for sp-nixos-lab.
#
# How they get applied (systemd oneshots, auto-start on boot, re-apply on
# config change): containers/default.nix. Stack conventions (loopback-only
# ports, named volumes, no secrets): same file's header comment.
{...}: {
  services.labStacks = {
    # Dockhand — Docker management UI.
    #
    # Adopted from the manual `docker compose` deployment that used to live in
    # /home/spyro/containers/dockhand on the lab. Project name and volume name
    # are unchanged, so the existing dockhand_dockhand_data volume (all
    # Dockhand state) is reused; the first deploy recreates the container with
    # the port binding moved to 127.0.0.1, because Caddy now fronts it at
    # https://dockhand.lab.internal (caddy.nix).
    dockhand = {
      compose = {
        services.dockhand = {
          image = "fnsys/dockhand:latest";
          container_name = "dockhand";
          restart = "unless-stopped";
          ports = ["127.0.0.1:3000:3000"];
          volumes = [
            "/var/run/docker.sock:/var/run/docker.sock"
            "dockhand_data:/app/data"
          ];
        };
        volumes.dockhand_data = {};
      };
    };

    # Template for the next stack — copy, rename, adjust, and add the
    # matching Caddy vhost in ../caddy.nix:
    #
    # myservice = {
    #   compose.services.myservice = {
    #     image = "example/myservice:latest";
    #     ports = [ "127.0.0.1:8080:80" ];      # loopback only; Caddy fronts it
    #     volumes = [ "myservice_data:/data" ]; # named or absolute paths only
    #   };
    #   compose.volumes.myservice_data = { };
    # };
  };
}
