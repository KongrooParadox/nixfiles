{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.kp.gaming.box;
  streaming = config.kp.gaming.sunshine.enable;
  fixedResolution = streaming && cfg.sunshine.gamescopeOutput != null;
  resolutionPatch = pkgs.replaceVars ./gamescope-session-resolution.patch {
    output = lib.escapeShellArg cfg.sunshine.gamescopeOutput;
  };
  sunshinePlasmaRebind = pkgs.writeShellApplication {
    name = "sunshine-plasma-rebind";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      systemctl --user restart sunshine.service
    '';
  };
in
{
  config = lib.mkIf cfg.enable {
    nixpkgs.overlays = lib.mkAfter [
      (final: prev: {
        jovianPackages = prev.jovianPackages.overrideScope (
          jovianFinal: jovianPrev: {
            gamescope-session = jovianPrev.gamescope-session.overrideAttrs (old: {
              patches =
                (old.patches or [ ])
                ++ [ ./gamescope-session-wayland.patch ]
                ++ lib.optional streaming ./gamescope-session-sunshine.patch
                ++ lib.optional fixedResolution resolutionPatch;
              postPatch =
                old.postPatch
                + lib.optionalString cfg.pauseDownloadsOnStartup ''
                  substituteInPlace steam-launcher \
                    --replace-fail '"-gamepadui")' '"-gamepadui" "+app_download_enable" "0")'
                '';
            });
          }
        );
      })
    ];

    environment.etc = lib.mkIf streaming {
      "xdg/autostart/gaming-box-sunshine-plasma-rebind.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Sunshine display handoff
        Exec=${sunshinePlasmaRebind}/bin/sunshine-plasma-rebind
        Terminal=false
        NoDisplay=true
        OnlyShowIn=KDE;
      '';
    };
    systemd.user.services = lib.mkIf streaming { sunshine.partOf = lib.mkForce [ ]; };

    services.sunshine.applications.apps = lib.mkIf streaming [ { name = "Desktop"; } ];
  };
}
