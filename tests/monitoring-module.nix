{
  lib,
  nixosSystem,
  system ? "x86_64-linux",
}:
let
  # Synthetic inventory only, no real host/source addresses in the check output.
  helpers = {
    ipv4AllocationsOf =
      _: host:
      lib.optionalAttrs (host != "roaming") {
        default = {
          address = "10.1.2.50";
        };
      };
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
    {
      isSmall ? false,
      host ? "test",
      site ? "test-site",
      extra ? { },
    }:
    (nixosSystem {
      inherit system;
      specialArgs = {
        inherit
          helpers
          isSmall
          host
          site
          ;
        isLinux = true;
      };
      modules = [
        ../modules/common/monitoring.nix
        ../modules/nixos/monitoring.nix
        extra
      ];
    }).config;
  normal = evaluate { };
  monitoring = import ../facts/monitoring.nix { inherit lib; };
  pi = evaluate {
    host = "pi1";
    site = "oujda";
  };
  disabled = evaluate { extra.kp.monitoring.nodeExporter.enable = false; };
  small = evaluate { isSmall = true; };
  optOut = evaluate {
    isSmall = true;
    extra.kp.monitoring.nodeExporter.enable = false;
  };
  roaming = evaluate { host = "roaming"; };
  nft = evaluate { extra.networking.nftables.enable = true; };
  cfg = normal.services.prometheus.exporters.node;
in
assert pi.services.prometheus.exporters.node.enable == monitoring.skynetExportersEnabled;
assert
  monitoring.skynetExportersEnabled
  || !(builtins.tryEval
    (evaluate {
      host = "pi2";
      site = "oujda";
      extra.kp.monitoring.nodeExporter.enable = true;
    }).kp.monitoring.nodeExporter.enable
  ).success;
assert
  (lib.hasInfix "--dport 9100" pi.networking.firewall.extraCommands)
  == monitoring.skynetExportersEnabled;
assert (evaluate { host = "pi1"; }).services.prometheus.exporters.node.enable;
assert cfg.enable && cfg.listenAddress == "10.1.2.50" && cfg.port == 9100 && !cfg.openFirewall;
assert !(builtins.elem 9100 normal.networking.firewall.allowedTCPPorts);
assert normal.systemd.services.prometheus-node-exporter.serviceConfig.IPAddressDeny == "any";
assert builtins.elem "10.1.2.41/32"
  normal.systemd.services.prometheus-node-exporter.serviceConfig.IPAddressAllow;
assert lib.hasInfix "-I nixos-fw 1 -d 10.1.2.50 -p tcp --dport 9100 -j DROP"
  normal.networking.firewall.extraCommands;
assert lib.hasInfix "-s 10.1.2.42/32 -p tcp --dport 9100 -j nixos-fw-accept"
  normal.networking.firewall.extraCommands;
assert
  !disabled.services.prometheus.exporters.node.enable
  && !lib.hasInfix "--dport 9100" disabled.networking.firewall.extraCommands;
assert
  small.services.prometheus.exporters.node.enable
  && !optOut.services.prometheus.exporters.node.enable;
assert
  roaming.services.prometheus.exporters.node.listenAddress == "127.0.0.1"
  && roaming.kp.monitoring.nodeExporter.scrapeAddress == null;
assert nft.networking.firewall.extraCommands == "";
assert lib.hasInfix "tcp dport 9100 accept" nft.networking.firewall.extraInputRules;
assert lib.hasInfix "tcp dport 9100 ip saddr !="
  nft.networking.nftables.tables."kp-node-exporter".content;
true
