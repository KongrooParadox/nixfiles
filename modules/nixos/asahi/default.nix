{
  config,
  lib,
  inputs,
  usesDisplaylink,
  ...
}:
let
  cfg = config.kp.asahi;
in
{
  options.kp.asahi = {
    enable = lib.mkEnableOption "asahi drivers.";
    steam = {
      enable = lib.mkEnableOption "steam-asahi flake.";
    };
  };

  imports = [
    ./steam-asahi.nix
  ];

  config = lib.mkIf cfg.enable {

    kp.desktop.hyprland.drmDevices = lib.mkForce (
      [ "/dev/dri/asahi-display" ]
      ++ lib.optionals usesDisplaylink [
        # Aquamarine's startup allowlist must include EVDI devices already present at boot.
        # Keep Apple KMS first; the EVDI paths are stable across DRM card-number changes.
        "/dev/dri/by-path/platform-evdi.0-card"
        "/dev/dri/by-path/platform-evdi.1-card"
      ]
    );

    # AQ_DRM_DEVICES uses ':' as a separator, but the Apple by-path name contains one.
    services.udev.extraRules =
      lib.mkIf (config.kp.desktop.enable && config.kp.desktop.environment == "hyprland")
        ''
          SUBSYSTEM=="drm", KERNEL=="card[0-9]*", KERNELS=="soc:display-subsystem", SYMLINK+="dri/asahi-display"
        '';

    hardware = {
      asahi = {
        avd = {
          enable = true;
          vaapi-support = true;
          codecs = [ "all" ];
        };
        enable = true;
        # Keep the DP Alt Mode kernel reproducible without changing its source hash.
        overlay = lib.composeExtensions inputs.apple-silicon.overlays.apple-silicon-overlay (
          final: prev: {
            linux-asahi = prev.linux-asahi.override {
              callPackage =
                package: args:
                final.callPackage package (
                  args
                  // {
                    fetchFromGitHub =
                      source:
                      assert source.rev == "fairydust";
                      final.fetchFromGitHub (
                        source
                        // {
                          rev = "aa80b0df8c5a2bd11e5810052282b803d5e43870";
                        }
                      );
                  }
                );
            };
          }
        );
        # Speakers and the ambient light sensor only matter on a desktop
        setupAsahiSound = config.kp.desktop.enable;
      };
      sensor.iio.enable = config.kp.desktop.enable;
      # Provide the Asahi Mesa GPU userspace (incl. the Honeykrisp Vulkan ICD in
      # /run/opengl-driver) so any Asahi host can use the GPU (e.g. llama.cpp).
      graphics.enable = lib.mkDefault true;
    };
    powerManagement = {
      powertop.enable = lib.mkForce false;
    };

    nix.settings = {
      extra-substituters = [
        "https://nixos-apple-silicon.cachix.org"
      ];
      extra-trusted-public-keys = [
        "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
      ];
    };
  };
}
