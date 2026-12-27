{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.kp.monitoring.nodeExporter;
in
{
  options.kp.monitoring.nodeExporter.darwinNetworkAclApproved =
    lib.mkEnableOption "remote node exporter access after verifying the host's approved network ACL";

  config = lib.mkIf cfg.enable {
    # NixOS's systemd exporter module is not available on Darwin. Avoid
    # a wildcard bind; the existing private LAN and its firewall are the
    # security boundary on Darwin (no global pf changes).
    launchd.daemons.kp-node-exporter.serviceConfig = {
      ProgramArguments = [
        "${pkgs.prometheus-node-exporter}/bin/node_exporter"
        "--web.listen-address=${cfg.listenAddress}:${toString cfg.port}"
      ];
      UserName = "nobody";
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
    };
  };
}
