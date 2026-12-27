{
  config,
  helpers,
  host,
  isLinux,
  lib,
  site,
  ...
}:
let
  cfg = config.kp.monitoring.nodeExporter;
  monitoring = import ../../facts/monitoring.nix { inherit lib; };
  staged =
    monitoring.isSkynetNode host { inherit site isLinux; } && !monitoring.skynetExportersEnabled;
  remoteAllowed = isLinux || cfg.darwinNetworkAclApproved;
  allocations = helpers.ipv4AllocationsOf site host;
  primaryAddress = if allocations == { } then "127.0.0.1" else helpers.ipv4AddressOf site host;
  nodeCidrs = map (
    name: "${helpers.ipv4AddressOf monitoring.clusterSite name}/32"
  ) monitoring.clusterNodes;
  addressType = lib.types.addCheck lib.types.str monitoring.privateAddress;
  cidrType = lib.types.addCheck lib.types.str monitoring.privateCidr;
in
{
  options.kp.monitoring.nodeExporter = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = !staged;
      apply =
        enabled:
        if enabled && staged then
          throw "Enable skynetExportersEnabled in facts/monitoring.nix before activating Skynet node exporters."
        else
          enabled;
      description = "Enable node exporter on persistent hosts, subject to the Skynet cutover gate.";
    };

    listenAddress = lib.mkOption {
      type = addressType;
      default = if remoteAllowed then primaryAddress else "127.0.0.1";
      apply =
        address:
        if address != "127.0.0.1" && !remoteAllowed then
          throw "A remote Darwin node exporter listener requires darwinNetworkAclApproved."
        else
          address;
      description = "Exact private IPv4 listener. Defaults to loopback without an allocation or Darwin ACL approval.";
    };

    scrapeAddress = lib.mkOption {
      type = lib.types.nullOr (lib.types.addCheck addressType (address: address != "127.0.0.1"));
      default = if cfg.listenAddress == "127.0.0.1" then null else cfg.listenAddress;
      apply =
        address:
        if address != null && cfg.listenAddress == "127.0.0.1" then
          throw "Node exporter with a loopback-only listener cannot be a remote scrape target."
        else
          address;
      description = "Private endpoint used by Skynet Prometheus. Null excludes this host from the generated inventory.";
    };

    port = lib.mkOption {
      type = lib.types.addCheck lib.types.port (port: port > 0);
      default = 9100;
      description = "Node exporter metrics port.";
    };

    allowedScraperCidrs = lib.mkOption {
      type = lib.types.listOf cidrType;
      default = nodeCidrs ++ [ monitoring.clusterPodCidr ];
      description = ''
        Private IPv4 scraper sources allowed on Linux. Add an actual site router
        SNAT source only after validating the path from the cluster.
      '';
    };
  };

  # Force scrape validation during a host build even without generating inventory.
  config.assertions = lib.mkIf cfg.enable [
    {
      assertion = cfg.listenAddress != "127.0.0.1" || cfg.scrapeAddress == null;
      message = "Node exporter with a loopback-only listener cannot be a remote scrape target.";
    }
  ];
}
