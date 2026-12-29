{
  lib,
  piHosts,
  nixosConfigurations,
}:
let
  check =
    host:
    let
      pi = nixosConfigurations.${host};
      fixture =
        enabled:
        (pi.extendModules {
          modules = [ { kp.raspberry-pi.longhorn.enable = lib.mkForce enabled; } ];
        }).config;
      off = fixture false;
      on = fixture true;
      iscsi = on.services.openiscsi;
      rule = "d /var/lib/longhorn 0700 root root -";
    in
    assert pi.options.kp.raspberry-pi.longhorn.enable.default == false;
    assert !off.kp.raspberry-pi.longhorn.enable;
    assert !off.services.openiscsi.enable;
    assert !(off.systemd.services ? iscsid);
    assert !(builtins.elem "iscsi_tcp" off.boot.kernelModules);
    assert !(builtins.elem rule off.systemd.tmpfiles.rules);
    assert on.kp.raspberry-pi.longhorn.enable;
    assert iscsi.enable && !iscsi.enableAutoLoginOut && iscsi.discoverPortal == null;
    assert iscsi.name == "iqn.2026-12.ovh.kongroo.skynet:${host}";
    assert builtins.elem "multi-user.target" on.systemd.services.iscsid.wantedBy;
    assert
      on.systemd.services.iscsid.serviceConfig.BindReadOnlyPaths == [
        "${iscsi.package}/bin/iscsiadm:/usr/local/sbin/iscsiadm"
      ];
    assert builtins.elem iscsi.package on.environment.systemPackages;
    assert builtins.elem "iscsi_tcp" on.boot.kernelModules;
    assert builtins.elem rule on.systemd.tmpfiles.rules;
    assert !(on.fileSystems ? "/var/lib/longhorn");
    assert on.fileSystems."/".device == off.fileSystems."/".device;
    assert on.networking.firewall.allowedTCPPorts == off.networking.firewall.allowedTCPPorts;
    assert on.networking.firewall.allowedUDPPorts == off.networking.firewall.allowedUDPPorts;
    true;
in
lib.all check piHosts
