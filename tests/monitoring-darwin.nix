{ darwinSystem }:
let
  helpers = {
    ipv4AllocationsOf = _: _: { default.address = "10.1.2.50"; };
    ipv4AddressOf =
      _: host:
      {
        test = "10.1.2.50";
        pi1 = "10.1.2.41";
        pi2 = "10.1.2.42";
        pi3 = "10.1.2.43";
      }
      .${host};
  };
  evaluate =
    extra:
    (darwinSystem {
      specialArgs = {
        inherit helpers;
        host = "test";
        site = "test-site";
      };
      modules = [
        ../modules/common/monitoring.nix
        ../modules/nix-darwin/monitoring.nix
        {
          nixpkgs.hostPlatform = "aarch64-darwin";
          system.stateVersion = 6;
          nix.enable = false;
        }
        extra
      ];
    }).config;
  normal = evaluate { };
  disabled = evaluate { kp.monitoring.nodeExporter.enable = false; };
  launch = normal.launchd.daemons.kp-node-exporter.serviceConfig;
in
assert normal.kp.monitoring.nodeExporter.enable;
assert builtins.elem "--web.listen-address=10.1.2.50:9100" launch.ProgramArguments;
assert launch.UserName == "nobody" && launch.RunAtLoad && launch.KeepAlive;
assert !builtins.hasAttr "kp-node-exporter" disabled.launchd.daemons;
true
