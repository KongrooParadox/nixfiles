{
  config,
  host,
  lib,
  pkgs,
  ...
}:
{
  options.kp.raspberry-pi.longhorn.enable =
    lib.mkEnableOption "Longhorn v1 prerequisites on the Skynet root SSD";

  config = lib.mkIf config.kp.raspberry-pi.longhorn.enable {
    # NixOS installs iscsiadm and iscsid, starts iscsid.service and loads iscsi_tcp.
    services.openiscsi = {
      enable = true;
      name = "iqn.2026-12.ovh.kongroo.skynet:${host}";
    };

    # Longhorn enters iscsid's mount namespace with a conventional FHS PATH.
    systemd.services.iscsid.serviceConfig.BindReadOnlyPaths = [
      "${pkgs.openiscsi}/bin/iscsiadm:/usr/local/sbin/iscsiadm"
    ];

    systemd.tmpfiles.rules = [ "d /var/lib/longhorn 0700 root root -" ];
  };
}
