{
  lib,
  pkgs,
  pkgsStable,
  ...
}:
{
  host-machine =
    inputs: system: machineModules: user:
    lib.nixosSystem {
        inherit pkgs system;

        specialArgs = {
          inherit inputs pkgsStable;
        };

        modules = [machineModules ];
    };
}
