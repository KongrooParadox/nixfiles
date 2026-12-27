{ lib }:
let
  validIpv4 =
    address:
    let
      parts = lib.splitString "." address;
    in
    builtins.length parts == 4
    && lib.all (part: builtins.match "(0|[1-9][0-9]{0,2})" part != null && lib.toInt part <= 255) parts;
  privatePrefix =
    address:
    if !validIpv4 address then
      null
    else
      let
        octets = map lib.toInt (lib.splitString "." address);
        a = builtins.elemAt octets 0;
        b = builtins.elemAt octets 1;
      in
      if address == "127.0.0.1" then
        32
      else if a == 10 then
        8
      else if a == 172 && b >= 16 && b <= 31 then
        12
      else if a == 192 && b == 168 then
        16
      else if a == 100 && b >= 64 && b <= 127 then
        10
      else
        null;
  privateAddress = address: privatePrefix address != null;
  clusterSite = "oujda";
  clusterNodes = [
    "pi1"
    "pi2"
    "pi3"
  ];
  isSkynetNode =
    name: machine: machine.isLinux && machine.site == clusterSite && builtins.elem name clusterNodes;
  intermittent = lib.genAttrs [ "njord" "baldur" "lordi" ] (_: {
    availability = "intermittent";
  });
  maintenance =
    lib.genAttrs
      [
        "asgard"
        "elnuevo-1"
        "elnuevo-2"
        "frigg"
        "heimdall"
        "midgard"
        "yggdrasil"
      ]
      (_: {
        maintenanceUntil = "2027-01-05T00:00:00Z";
      });
  managedHosts = (import ./default.nix { inherit lib; }).facts.managedHosts;
  policy = intermittent // maintenance;
  policyLabels =
    {
      availability ? "always",
      maintenanceUntil ? null,
    }:
    assert builtins.elem availability [
      "always"
      "intermittent"
    ];
    lib.optionalAttrs (availability != "always") { inherit availability; }
    // lib.optionalAttrs (maintenanceUntil != null) { maintenance_until = maintenanceUntil; };
  privateCidr =
    cidr:
    let
      parts = lib.splitString "/" cidr;
      address = builtins.head parts;
      minimum = privatePrefix address;
      prefix = if builtins.length parts == 2 then builtins.elemAt parts 1 else "";
    in
    minimum != null
    && builtins.match "(0|[1-9][0-9]?)" prefix != null
    && lib.toInt prefix >= minimum
    && lib.toInt prefix <= 32;
in
{
  inherit privateAddress privateCidr;

  # Prometheus runs in Skynet. The cluster API VIP is not a scrape source.
  # Flannel can SNAT off-cluster traffic to the egress node's LAN address.
  inherit clusterSite clusterNodes isSkynetNode;
  # Keep host port 9100 free for the DaemonSet until the approved cutover.
  skynetExportersEnabled = true;
  clusterPodCidr = "10.240.0.0/16";

  mkTargets =
    { machines, exporters }:
    let
      active = lib.filterAttrs (name: cfg: cfg.enable && cfg.scrapeAddress != null) exporters;
      targets = lib.mapAttrsToList (name: cfg: {
        targets = [ "${cfg.scrapeAddress}:${toString cfg.port}" ];
        labels = {
          instance = name;
          site = machines.${name}.site;
          os = if machines.${name}.isLinux then "linux" else "darwin";
        }
        // policyLabels (policy.${name} or { })
        // lib.optionalAttrs (isSkynetNode name machines.${name}) {
          node = name;
          cluster = "skynet";
        };
      }) active;
    in
    assert builtins.intersectAttrs intermittent maintenance == { };
    assert lib.all (name: builtins.hasAttr name managedHosts && !(builtins.elem name clusterNodes)) (
      builtins.attrNames policy
    );
    assert lib.all (
      cfg: privateAddress cfg.scrapeAddress && cfg.scrapeAddress != "127.0.0.1" && cfg.port > 0
    ) (builtins.attrValues active);
    assert lib.allUnique (lib.concatMap (item: item.targets) targets);
    targets;

  mkScrapeConfig = targets: [
    {
      job_name = "nixfiles-nodes";
      scrape_interval = "30s";
      scrape_timeout = "10s";
      metrics_path = "/metrics";
      static_configs = targets;
      # Keep the standard kube-prometheus-stack Linux node recording/alert rules
      # working, without exposing Darwin to Linux-only rules or scraping twice.
      relabel_configs = [
        {
          target_label = "exporter_source";
          replacement = "nixfiles";
        }
        {
          source_labels = [ "os" ];
          regex = "linux";
          target_label = "job";
          replacement = "node-exporter";
        }
      ];
    }
  ];
}
