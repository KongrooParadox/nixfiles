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
      larp.enable = true;
      miniXS.enable = true;
      miniXSVodka.enable = true;
      vodka.enable = true;
      ports = {
        minixs = {
          arguments = [
            "play"
            "{game}"
            "--series-s"
          ];
        };
        # Inherits MiniXS's arguments, working directory, and environment.
        minixs-vodka = { };
        # These are the packaged LARP defaults, shown explicitly so they
        # can be changed here if needed.
        larp = {
          arguments = [
            "run"
            "{game}"
            "--execute"
            "--console"
            "series-s"
          ];
          environment.WINEDLLOVERRIDES = "dxgi=n,b";
        };
      };
    };
  };
}
