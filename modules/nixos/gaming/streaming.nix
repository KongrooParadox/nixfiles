{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.kp.gaming.box;
  streaming = config.kp.gaming.sunshine.enable;
  clientResolution = streaming && cfg.sunshine.gamescopeOutput != null;
  sunshineGamescopeMode = pkgs.writeShellApplication {
    name = "sunshine-gamescope-mode";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
      pkgs.util-linux
    ];
    text = ''
      output=${lib.escapeShellArg cfg.sunshine.gamescopeOutput}
    ''
    + builtins.readFile ./sunshine-gamescope-mode.sh;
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
                ++ lib.optional clientResolution ./gamescope-session-resolution.patch;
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

    environment.systemPackages = lib.optionals clientResolution [ sunshineGamescopeMode ];

    environment.etc."xdg/autostart/gaming-box-sunshine-plasma-rebind.desktop".text =
      lib.mkIf streaming ''
        [Desktop Entry]
        Type=Application
        Name=Sunshine display handoff
        Exec=${sunshinePlasmaRebind}/bin/sunshine-plasma-rebind
        Terminal=false
        NoDisplay=true
        OnlyShowIn=KDE;
      '';

    systemd.user.services.sunshine.partOf = lib.mkIf streaming (lib.mkForce [ ]);

    services.sunshine.applications.apps = lib.mkIf streaming (
      [ { name = "Desktop"; } ]
      ++ lib.optionals clientResolution [
        {
          name = "Steam (client resolution)";
          prep-cmd = [
            {
              do = "${sunshineGamescopeMode}/bin/sunshine-gamescope-mode set-client";
              undo = "${sunshineGamescopeMode}/bin/sunshine-gamescope-mode restore";
            }
          ];
        }
      ]
    );
  };
}
