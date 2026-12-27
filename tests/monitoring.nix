{ lib, monitoring }:
let
  machines = {
    alpha = {
      site = "test-a";
      isLinux = true;
    };
    beta = {
      site = "test-b";
      isLinux = false;
    };
    tiny = {
      site = "test-b";
      isLinux = true;
    };
    roaming = {
      site = "test-a";
      isLinux = true;
    };
  };
  exporters = {
    alpha = {
      enable = true;
      scrapeAddress = "10.1.0.1";
      port = 9100;
    };
    beta = {
      enable = true;
      scrapeAddress = "10.2.0.2";
      port = 9101;
    };
    tiny = {
      enable = false;
      scrapeAddress = "10.2.0.3";
      port = 9100;
    };
    roaming = {
      enable = true;
      scrapeAddress = null;
      port = 9100;
    };
  };
  targets = monitoring.mkTargets { inherit machines exporters; };
  labelsFor =
    name: site: isLinux:
    (builtins.head (
      monitoring.mkTargets {
        machines.${name} = { inherit site isLinux; };
        exporters.${name} = exporters.alpha;
      }
    )).labels;
  duplicate = builtins.tryEval (
    builtins.deepSeq (monitoring.mkTargets {
      inherit machines;
      exporters = exporters // {
        beta = exporters.alpha;
      };
    }) true
  );
  policyFor =
    name:
    builtins.intersectAttrs {
      availability = null;
      maintenance_until = null;
    } (labelsFor name "test" true);
in
assert lib.all (name: policyFor name == { availability = "intermittent"; }) [
  "njord"
  "baldur"
  "lordi"
];
assert lib.all (name: policyFor name == { maintenance_until = "2027-01-05T00:00:00Z"; }) [
  "asgard"
  "elnuevo-1"
  "elnuevo-2"
  "frigg"
  "heimdall"
  "midgard"
  "yggdrasil"
];
assert lib.all (name: policyFor name == { }) [
  "vili"
  "mjolnir"
  "future-host"
];
assert lib.all
  (
    name:
    labelsFor name "oujda" true == {
      instance = name;
      site = "oujda";
      os = "linux";
      node = name;
      cluster = "skynet";
    }
  )
  [
    "pi1"
    "pi2"
    "pi3"
  ];
assert lib.all (labels: !(labels ? node || labels ? cluster)) [
  (labelsFor "pi4" "oujda" true)
  (labelsFor "pi1" "elsewhere" true)
  (labelsFor "pi1" "oujda" false)
];
assert
  targets == [
    {
      targets = [ "10.1.0.1:9100" ];
      labels = {
        instance = "alpha";
        site = "test-a";
        os = "linux";
      };
    }
    {
      targets = [ "10.2.0.2:9101" ];
      labels = {
        instance = "beta";
        site = "test-b";
        os = "darwin";
      };
    }
  ];
assert (builtins.head (monitoring.mkScrapeConfig targets)).static_configs == targets;
assert
  (builtins.head (monitoring.mkScrapeConfig targets)).relabel_configs == [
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
assert !(duplicate.success);
assert lib.all monitoring.privateAddress [
  "10.0.0.1"
  "192.168.0.1"
  "172.31.1.2"
  "100.64.0.1"
  "127.0.0.1"
];
assert lib.all (address: !monitoring.privateAddress address) [
  "0.0.0.0"
  "::"
  "8.8.8.8"
  "192.168.256.1"
  "172.32.0.1"
  "100.128.0.1"
  "10.0.0.1; echo bad"
];
assert lib.all monitoring.privateCidr [
  "10.240.0.0/16"
  "192.168.0.1/32"
  "127.0.0.1/32"
];
assert lib.all (cidr: !monitoring.privateCidr cidr) [
  "10.0.0.0/0"
  "192.168.0.0/8"
  "0.0.0.0/0"
  "10.0.0.1/33"
  "10.0.0.1/24; echo bad"
];
true
