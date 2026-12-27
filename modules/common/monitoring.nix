{
  config,
  helpers,
  host,
  lib,
  site,
  ...
}:
let
  cfg = config.kp.monitoring.nodeExporter;
  monitoring = import ../../facts/monitoring.nix { inherit lib; };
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
      default = true;
      description = "Enable node exporter for persistent hosts; small hosts may opt in or out independently.";
    };

    listenAddress = lib.mkOption {
      type = addressType;
      default = primaryAddress;
      description = "Exact private IPv4 listener, never a wildcard. Hosts without an allocation default to loopback.";
    };

    scrapeAddress = lib.mkOption {
      type = lib.types.nullOr (lib.types.addCheck addressType (address: address != "127.0.0.1"));
      default = if cfg.listenAddress == "127.0.0.1" then null else cfg.listenAddress;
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

  config.assertions = lib.mkIf cfg.enable [
    {
      assertion = cfg.scrapeAddress != "127.0.0.1";
      message = "Node exporter loopback must not be registered as a remote scrape target.";
    }
    {
      assertion = cfg.listenAddress != "127.0.0.1" || cfg.scrapeAddress == null;
      message = "Node exporter with a loopback-only listener cannot be a remote scrape target.";
    }
  ];
}
