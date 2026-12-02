{
  flake-inputs,
  pkgs,
  ...
}: let
  penpot-mcp = flake-inputs.penpot-mcp.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # 4400 is the plugin port the launcher binds first.
  port = 4400;

  # A manually started `penpot-mcp` (now on PATH) would hold the port and make
  # the unit crash-loop. Fail fast with a clear message instead (same pattern
  # as the modeldesk preflight).
  preflight = pkgs.writeShellScript "penpot-mcp-preflight" ''
    if (exec 3<>/dev/tcp/127.0.0.1/${toString port}) 2>/dev/null; then
      exec 3>&-
      echo "penpot-mcp: port ${toString port} is already in use; stop the running instance before starting the service." >&2
      exit 1
    fi
  '';
in {
  imports = [flake-inputs.penpot-mcp.homeManagerModules.default];
  programs.penpot-mcp.enable = true;

  # Always-on (same pattern as the always-on modeldesk / openchamber user
  # services): started at login, so the MCP server is reachable at
  # http://127.0.0.1:4401/mcp and the plugin at
  # http://127.0.0.1:4400/manifest.json for as long as the user is logged in.
  systemd.user.services.penpot-mcp = {
    Unit.Description = "Penpot MCP server and plugin";
    Service = {
      Type = "exec";
      ExecStartPre = "${preflight}";
      ExecStart = "${penpot-mcp}/bin/penpot-mcp";
      Restart = "on-failure";
      RestartSec = "5s";
    };
    Install.WantedBy = ["default.target"];
  };
}
