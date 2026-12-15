{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:
{
  imports = [ inputs.port-testbench.nixosModules.default ];

  options.mjolnir.virtualDisplay.enable = lib.mkEnableOption "the gaming virtual connector" // {
    default = true;
  };

  config = lib.mkIf (config.mjolnir.role == "gaming") {
    boot.kernelParams = lib.optional config.mjolnir.virtualDisplay.enable "amdgpu.virtual_display=0000:01:00.0,1";
    protonPorts = {
      dataDirectory = "/home/ops/Games/port-data";
      larp.enable = true;
      miniXS.enable = true;
      miniXSVodka.enable = true;
      vodka.enable = true;
      ports = {
        minixs = {
          arguments = [
            "play"
            "{game}"
            "--series-s"
          ];
        };
        # Inherits MiniXS's arguments, working directory, and environment.
        minixs-vodka = { };
        # These are the packaged LARP defaults, shown explicitly so they
        # can be changed here if needed.
        larp = {
          arguments = [
            "run"
            "{game}"
            "--execute"
            "--console"
            "series-s"
          ];
          environment.WINEDLLOVERRIDES = "dxgi=n,b";
        };
      };
    };

    jovian = {
      decky-loader.enable = false;

      devices.steamdeck = {
        enable = false;
      };

      steam = {
        enable = true;
        autoStart = true;
        user = "ops";
        desktopSession = "hyprland";
      };

      steamos = {
        enableHdmiCecIntegration = false;
        enableZram = false;
      };
    };

    kp.gaming = {
      retrodeck.enable = true;
      steam.enable = false; # Jovian supplies Steam
      sunshine = {
        enable = true;
        virtualMonitor = false;
      };
    };

    systemd.services.display-manager.serviceConfig.ExecStartPre = lib.mkForce [
      "${pkgs.coreutils}/bin/rm -f /etc/sddm.conf.d/zzt-steamos-temp-login.conf"
      "${pkgs.coreutils}/bin/rm -f /etc/sddm.conf.d/zzt-holo-temp-login.conf"
    ];
  };
}
