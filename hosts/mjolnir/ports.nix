{
  config,
  inputs,
  lib,
  ...
}:
{
  imports = [ inputs.port-testbench.nixosModules.default ];

  config = lib.mkIf (config.mjolnir.role == "gaming") {
    protonPorts = {
      dataDirectory = "/home/ops/Games/port-data";
    };
  };
}
