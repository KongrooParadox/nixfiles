{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  exporter = config.mjolnir.pengvinExporter;
  console = "/home/ops/.local/state/PengVIn/console";
  output = "/run/pengvin-metrics";
in
{
  options.mjolnir.pengvinExporter = lib.mkOption {
    type = lib.types.nullOr lib.types.package;
    default = inputs.port-testbench.packages.x86_64-linux.pengvin-exporter or null;
    description = "PengVIn console observer, or null to disable gameplay metrics.";
  };

  config = lib.mkIf (config.mjolnir.role == "gaming" && exporter != null) {
    services.prometheus.exporters.node.extraFlags = [ "--collector.textfile.directory=${output}" ];
    systemd.tmpfiles.rules = [
      "d ${console} 0700 ops users -"
      "d ${output} 2750 ops node-exporter -"
    ];

    # PengVIn can leave the socket inode behind until the next launch.
    systemd.paths.pengvin-exporter = {
      wantedBy = [ "multi-user.target" ];
      pathConfig.PathChanged = console;
    };
    systemd.services.pengvin-exporter = {
      description = "Publish PengVIn frame and memory metrics";
      unitConfig.ConditionPathIsSocket = "${console}/commands.sock";
      serviceConfig = {
        User = "ops";
        UMask = "0027";
        # The directory changes before the title can answer console requests.
        ExecStartPre = "${pkgs.coreutils}/bin/sleep 1";
        ExecStart = "${lib.getExe exporter} ${console}/commands.sock ${output}";
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${output}/pengvin.prom";
        Restart = "on-failure";
        RestartSec = "5s";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = "tmpfs";
        BindReadOnlyPaths = [ console ];
        ReadWritePaths = [ output ];
        PrivateTmp = true;
        PrivateDevices = true;
        RestrictAddressFamilies = [ "AF_UNIX" ];
        CapabilityBoundingSet = "";
      };
      startLimitIntervalSec = 60;
      startLimitBurst = 4;
    };
  };
}
