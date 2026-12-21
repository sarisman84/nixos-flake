# Use a reMarkable Paper Pro as a drawing tablet on this host.
#
# The Paper Pro exposes its pen digitizer and touchscreen as ordinary Linux
# input devices (evdev). This module runs remtablet, a host-side bridge that
# streams those events over SSH and re-injects them via uinput as a virtual
# pen tablet — drawing apps (Krita, GIMP, Inkscape, Blender, ...) see a real
# tablet with pressure, tilt and hover. Nothing is installed on the tablet
# itself; it only needs Developer Mode + SSH.
#
# Upstream: https://github.com/dreeko/remarkable-input-tablet
#   - reMarkable 2 support is stable; Paper Pro support is experimental:
#     axis constants are community-seeded placeholders until measured on
#     hardware. If coordinates come out wrong, capture evdev ranges from the
#     tablet (evtest on the pen node) and patch the profile upstream.
#
# One-time tablet setup (deliberately not declarative):
#   1. Enable Developer Mode on the tablet (Settings > General > Developer
#      mode). NOTE: this factory-resets the device — sync notes first.
#   2. Trust this host's key on the tablet (the root password is shown under
#      Settings > Help > About > Copyrights and Licenses):
#        ssh root@10.11.99.1 'umask 077; mkdir -p /root/.ssh; \
#          cat >> /root/.ssh/authorized_keys' \
#          < /home/spyro/.ssh/remarkable_tablet_ed25519.pub
#   3. Plug the tablet in over USB-C (gadget address 10.11.99.1). The
#      service connects on its own; Wi-Fi works too once SSH is enabled over
#      USB once (rm-ssh-over-wlan on) and `address` is updated.
#
# Usage notes:
#   - The bridge reads the digitizer passively: the tablet's own note app
#     (xochitl) keeps receiving pen input too. Don't use both at once.
#   - Krita on Wayland must run through XWayland: QT_QPA_PLATFORM=xcb krita
#     (Qt's native Wayland tablet path ignores uinput devices).
#   - E-ink means no live feedback on the tablet screen while drawing on the
#     host: this is a pen tablet (input surface), not a pen display.
#   - While no tablet is connected the service keeps retrying (upstream
#     backoff, capped at 30 s); harmless, one journal line per retry at worst.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.remarkable-tablet;

  # Prebuilt NativeAOT CLI from upstream releases; the tarball holds a single
  # linux-x64 binary. NixOS cannot run it as shipped (generic /lib64
  # interpreter), so point it at the store's glibc loader instead.
  remtablet = pkgs.stdenv.mkDerivation {
    pname = "remtablet";
    version = "0.7.0";

    src = pkgs.fetchurl {
      url = "https://github.com/dreeko/remarkable-input-tablet/releases/download/v0.7.0/remtablet-v0.7.0-linux-x64.tar.gz";
      hash = "sha256-eAfWhQA7EU0kBQZmI/9ZvYBSwemfgGyZcN+lEwzL8e0=";
    };

    nativeBuildInputs = [pkgs.patchelf];

    # The .NET crypto stack dlopen()s libssl/libcrypto at runtime (no
    # DT_NEEDED entries); the libraries live in openssl's `out` output
    # (`pkgs.openssl` itself is the CLI-only `bin` output), so both the
    # build input and the RUNPATH below must point there.
    buildInputs = [pkgs.openssl.out];

    # Upstream ships a single binary at the tarball root; Nix's unpacker
    # requires a top-level directory, so extract it manually.
    dontUnpack = true;

    # The upstream binary is prebuilt and tested as shipped — don't re-strip.
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      tar -xzf $src -O remtablet > remtablet
      install -Dm755 remtablet $out/bin/remtablet
      runHook postInstall
    '';

    postFixup = ''
      patchelf --set-interpreter \
        $(cat $NIX_CC/nix-support/dynamic-linker) \
        $out/bin/remtablet
      # NixOS has no FHS /lib64, so the runtime dlopen of libssl.so.3 finds
      # nothing and the process aborts ("No usable version of libssl was
      # found"). Give it the store's OpenSSL via RUNPATH.
      patchelf --add-rpath ${pkgs.openssl.out}/lib $out/bin/remtablet
    '';
  };
in {
  options.services.remarkable-tablet = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to run the reMarkable tablet bridge service. The tablet must
        be reachable at `address`, with `sshKey` trusted by it — see the
        module header for the one-time setup.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = remtablet;
      defaultText = lib.literalExpression "remtablet (vendored upstream release)";
      description = "The remtablet CLI to run.";
    };

    address = lib.mkOption {
      type = lib.types.str;
      default = "10.11.99.1";
      description = ''
        SSH address of the tablet. The USB gadget is always 10.11.99.1; for
        Wi-Fi, enable SSH over USB once (rm-ssh-over-wlan on) and set the
        tablet's Wi-Fi address here.
      '';
    };

    sshKey = lib.mkOption {
      type = lib.types.path;
      default = "/home/spyro/.ssh/remarkable_tablet_ed25519";
      description = ''
        SSH private key the tablet trusts in /root/.ssh/authorized_keys.
        Kept out of the nix store — generate once and copy the .pub to the
        tablet (module header).
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "spyro";
      description = ''
        User the service runs as. Must be a member of the `input` group so it
        can write /dev/uinput (the udev rule below grants the group access).
      '';
    };

    orientation = lib.mkOption {
      type = lib.types.enum [
        "portrait"
        "landscape"
        "portraitflipped"
        "landscapeflipped"
      ];
      default = "portrait";
      description = ''
        How the tablet is held, named by where the USB-C port ends up
        (upstream convention). portrait = USB-C at the bottom.
      '';
    };

    width = lib.mkOption {
      type = lib.types.int;
      default = 5120;
      description = ''
        Width in pixels of the screen area the tablet maps to. Defaults to
        two-b's triple-monitor desktop extent (2x 2560x1440 + 1920x1080);
        override per host. The CLI's own auto-detection is unreliable as a
        system service (no session bus for kscreen-doctor), so the size is
        set explicitly.
      '';
    };

    height = lib.mkOption {
      type = lib.types.int;
      default = 2520;
      description = "Height in pixels of the mapped screen area; see `width`.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = ''
        Extra remtablet arguments, one per line, appended to the service.
        Useful: --fit crop|letterbox|stretch, --area, --edge drop,
        --palm-size, --device rmpp, --debug.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # The bridge creates a virtual pen/touch device through uinput.
    boot.kernelModules = ["uinput"];

    # /dev/uinput ships root:root 0600; give the `input` group write access
    # so the service user (a member of it) can create the virtual tablet.
    services.udev.extraRules = ''
      KERNEL=="uinput", GROUP="input", MODE="0660"
    '';

    systemd.services.remarkable-tablet = {
      description = "reMarkable Paper Pro drawing tablet bridge";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        User = cfg.user;
        Restart = "always";
        RestartSec = 30;
      };
      script = ''
        exec ${cfg.package}/bin/remtablet \
          --address ${lib.escapeShellArg cfg.address} \
          --key ${lib.escapeShellArg cfg.sshKey} \
          --orientation ${cfg.orientation} \
          --width ${toString cfg.width} \
          --height ${toString cfg.height} \
          ${cfg.extraArgs}
      '';
    };
  };
}
