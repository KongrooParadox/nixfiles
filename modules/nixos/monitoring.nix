{ config, lib, ... }:
let
  cfg = config.kp.monitoring.nodeExporter;
  nft = config.networking.nftables.enable;
  port = toString cfg.port;
  address = cfg.listenAddress;
  # Include local probing via the private address. Do not open 9100 globally.
  allowed = lib.unique (
    [
      "127.0.0.1/32"
      "${address}/32"
    ]
    ++ cfg.allowedScraperCidrs
  );
  nftSources = lib.concatStringsSep ", " allowed;
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.networking.firewall.enable;
        message = "Node exporter requires the firewall to be enabled.";
      }
    ];

    services.prometheus.exporters.node = {
      enable = true;
      inherit (cfg) listenAddress port;
      openFirewall = false;
    };

    # The platform module supplies the dedicated exporter user and service
    # hardening. Restrict traffic even when another rule trusts an interface.
    systemd.services.prometheus-node-exporter = {
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        IPAddressDeny = "any";
        IPAddressAllow = allowed;
        RestartSec = "15s";
      };
    };

    networking.firewall.extraCommands = lib.mkIf (!nft && address != "127.0.0.1") ''
      # Insert the port/address-scoped drop first, then the allows above it.
      # The normal nixos-fw chain may otherwise accept trusted interfaces.
      iptables -w -I nixos-fw 1 -d ${address} -p tcp --dport ${port} -j DROP
      ${lib.concatMapStringsSep "\n" (source: ''
        iptables -w -I nixos-fw 1 -d ${address} -s ${source} -p tcp --dport ${port} -j nixos-fw-accept
      '') allowed}
    '';

    networking.firewall.extraInputRules = lib.mkIf (nft && address != "127.0.0.1") ''
      ip daddr ${address} ip saddr { ${nftSources} } tcp dport ${port} accept comment "node-exporter"
    '';
    # An earlier input hook drops disallowed scraper sources before the
    # ordinary firewall's trusted-interface rules can accept them.
    networking.nftables.tables."kp-node-exporter" = lib.mkIf (nft && address != "127.0.0.1") {
      family = "inet";
      content = ''
        chain restrict-input {
          type filter hook input priority -5; policy accept;
          ip daddr ${address} tcp dport ${port} ip saddr != { ${nftSources} } drop
        }
      '';
    };
  };
}
