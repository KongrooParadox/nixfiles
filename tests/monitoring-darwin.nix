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
        isLinux = false;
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
  approved = evaluate { kp.monitoring.nodeExporter.darwinNetworkAclApproved = true; };
  unsafe = evaluate { kp.monitoring.nodeExporter.listenAddress = "10.1.2.50"; };
  unsafeTarget = evaluate { kp.monitoring.nodeExporter.scrapeAddress = "10.1.2.50"; };
  disabled = evaluate { kp.monitoring.nodeExporter.enable = false; };
  launch = normal.launchd.daemons.kp-node-exporter.serviceConfig;
in
assert normal.kp.monitoring.nodeExporter.enable;
assert builtins.elem "--web.listen-address=127.0.0.1:9100" launch.ProgramArguments;
assert normal.kp.monitoring.nodeExporter.scrapeAddress == null;
assert !(builtins.tryEval unsafe.kp.monitoring.nodeExporter.listenAddress).success;
assert !(builtins.tryEval unsafeTarget.kp.monitoring.nodeExporter.scrapeAddress).success;
assert approved.kp.monitoring.nodeExporter.scrapeAddress == "10.1.2.50";
assert builtins.elem "--web.listen-address=10.1.2.50:9100"
  approved.launchd.daemons.kp-node-exporter.serviceConfig.ProgramArguments;
assert launch.UserName == "nobody" && launch.RunAtLoad && launch.KeepAlive;
assert !builtins.hasAttr "kp-node-exporter" disabled.launchd.daemons;
true
