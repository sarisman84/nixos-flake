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

    # Cloudflare Tunnel — the public entry point for the Create SMP pack
    # host (docs/sp-nixos-lab.md, section *Public pack host*). cloudflared
    # dials out to Cloudflare's edge: the lab needs no inbound port-forward,
    # and the router's WAN-side HTTPS management (owns WAN 443, no disable
    # toggle on this firmware build, dropped from the WAN side anyway) stays
    # out of the path. The DNS zone is on Cloudflare; the tunnel's public
    # hostname create-smp.spyridon-passas.com is a proxied CNAME to
    # <tunnel>.cfargotunnel.com, so Cloudflare's edge serves the public
    # certificate and fetches the origin through the tunnel.
    #
    # Origin: Caddy's `http://` vhost in ../caddy.nix (plain HTTP,
    # Host-routed, no ACME) serving /srv/pack-host. network_mode = host so
    # 127.0.0.1:80 inside the container is the host's Caddy — the
    # loopback-only-ports convention above doesn't apply, this stack
    # publishes nothing.
    #
    # Remote-managed tunnel: the ingress (public hostname -> origin) lives in
    # the Cloudflare dashboard, not here. The tunnel token is the secret:
    # root-owned out-of-band file, same convention as homarr's encryption key
    # (stacks rule: nothing secret in the store). The image is scratch-based
    # — no shell — so the container cannot read or poll the file itself: the
    # unit's ExecStartPre (configuration.nix) waits for the token, converts
    # it to a TUNNEL_TOKEN= env file under /run, and only then does compose
    # create the container with it injected. Until the token is pasted the
    # unit stays "activating" instead of crash-looping; paste it and the
    # stack connects within seconds, no restart. One-time setup on the lab
    # (the file exists, 0600 root, via tmpfiles):
    #   install -m 600 /dev/stdin /var/lib/cloudflared/tunnel-token
    # Rotating the token later: rewrite that file, then
    #   systemctl restart docker-stack-cloudflared
    cloudflared = {
      compose.services.cloudflared = {
        image = "cloudflare/cloudflared:2026.12.2";
        container_name = "cloudflared";
        restart = "unless-stopped";
        network_mode = "host";
        # TUNNEL_TOKEN injected from the env file the unit's ExecStartPre
        # derives from /var/lib/cloudflared/tunnel-token (see configuration.nix
        # and the header comment). The image's own entrypoint is cloudflared,
        # so `command` holds only the tunnel arguments — overriding the
        # entrypoint with a shell would fail (scratch image, no /bin/sh).
        env_file = ["/run/cloudflared/tunnel.env"];
        command = ["tunnel" "--no-autoupdate" "run"];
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
