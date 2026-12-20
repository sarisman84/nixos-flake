{pkgs, ...}: {
  imports = [
    ./gamedev.nix
    ./git.nix
    ./ssh
    ./gpg.nix
    ./vscode
    ./kitty.nix
    ./bash
    ./llm-agent
    ./jetbrains
    ./teams.nix
    ./web.nix
    ./penpot-mcp.nix
    ./neovim.nix
    ./openchamber
    ./unity
    ./modeldesk.nix
  ];

  home = {
    packages = with pkgs; [
      gcc
      go
      python3
      unzip
      anydesk
      docker
      docker-compose
      docker-compose-language-service
      aseprite
    ];
  };
}
