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

    # Homarr — homelab dashboard / service hub.
    #
    # Drag-and-drop board of links to the lab's (and two-b's) services, with
    # live Docker status. No nixpkgs package; upstream recommends Docker.
    # The image tracks the stable `v2` major tag on purpose: `:latest` can
    # move to a new major version, and v2 migrates the SQLite database in
    # place (a v1 image cannot use the upgraded database), so following a
    # moving major line avoids surprise data migrations.
    #
    # SECRET_ENCRYPTION_KEY (required, 64 hex chars) is read from a root-owned
    # file on the host via the image's `_FILE` convention, so the secret never
    # lands in the Nix store (stacks convention: no secrets). One-time setup
    # on the lab BEFORE the first deploy of this stack (no openssl on this
    # host — od/tr from coreutils are always present):
    #
    #   install -d -m 700 /var/lib/homarr
    #   umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d " \n" > /var/lib/homarr/encryption-key
    #
    # Without that file the bind mount materializes a directory and the
    # container crash-loops on the missing key.
    homarr = {
      compose = {
        services.homarr = {
          image = "ghcr.io/homarr-labs/homarr:v2";
          container_name = "homarr";
          restart = "unless-stopped";
          ports = ["127.0.0.1:7575:7575"]; # loopback only; Caddy fronts it
          volumes = [
            "homarr_data:/appdata" # database + configuration (persisted)
            # Docker integration (live container status/management): same
            # socket access Dockhand already has on this host. Remove this
            # line if Homarr should stay a pure link hub.
            "/var/run/docker.sock:/var/run/docker.sock"
            # Out-of-band encryption key (see above); read via the _FILE
            # suffix, so the key itself never appears in the compose file.
            "/var/lib/homarr/encryption-key:/run/secrets/homarr-encryption-key:ro"
          ];
          environment = {
            SECRET_ENCRYPTION_KEY_FILE = "/run/secrets/homarr-encryption-key";
            # Canonical public origin: required for secure cookies and origin
            # checks behind the TLS-terminating Caddy proxy.
            BASE_URL = "https://homarr.lab.internal";
          };
        };
        volumes.homarr_data = {};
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
