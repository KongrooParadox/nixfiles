{
  config,
  helpers,
  includeMjolnirPorts,
  inputs,
  lib,
  pkgs,
  site,
  ...
}:
{
  disabledModules = [ "services/networking/moonshine.nix" ];

  imports = lib.optional includeMjolnirPorts ./ports.nix ++ [ inputs.moonshine.nixosModules.default ];

  options.mjolnir.virtualDisplay.enable = lib.mkEnableOption "the gaming virtual connector" // {
    default = true;
  };

  config = lib.mkIf (config.mjolnir.role == "gaming") {
    kp.gaming.box = {
      enable = true;
      user = "ops";
      autoStart = false;
      sunshine.enable = false;
    };

    boot.kernelParams = lib.optional config.mjolnir.virtualDisplay.enable "amdgpu.virtual_display=0000:01:00.0,1";

    environment.systemPackages = lib.mkIf includeMjolnirPorts [
      (pkgs.writeShellApplication {
        name = "pengvin-benchmark";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnutar
        ];
        text = ''
          umask 077
          state="$HOME/.local/state/PengVIn"
          saves=$(mktemp -d "$state/tour.XXXXXXXX")
          trap 'rm -rf -- "$saves"' EXIT

          # A completed Tour writes a story save that diverts the next launch into a mission.
          tar -C "$state/tour-saves" --exclude='SARC*' -cf - 7952987A | tar -C "$saves" -xf -

          # Back Slot 2 before the first graphics submission on the BC-250.
          /run/current-system/sw/bin/pengvin run --bench tour --precompile smart \
            --set "paths.saves=$saves" \
            --set experiments.slot2_demand=off \
            --set dev.keys.always=42-46:Enter,57-60:Enter,73-77:Enter,90-94:Enter
        '';
      })
    ];

    services.moonshine = {
      enable = true;
      user = "ops";
      uid = 1000;
      openFirewall = false;
      package = inputs.moonshine.packages.x86_64-linux.default.overrideAttrs (old: {
        # BC-250 exposes compute queues but no Vulkan Video queue.
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/gpu.rs --replace-fail \
            'video_builder().build_on(&instance)' \
            'video_builder().require_pyrowave().build_on(&instance)'
        '';
      });
      settings = {
        name = "Mjolnir PyroWave";
        address = "0.0.0.0";
        allow_sleep = false;
        allow_restart_shutdown = false;
        webserver = {
          port = 37989;
          port_https = 37984;
          certificate = "$HOME/.config/moonshine/cert.pem";
          private_key = "$HOME/.config/moonshine/key.pem";
        };
        ui = {
          port = 37990;
          allowed_networks = [ "127.0.0.1/32" ];
          streaming = false;
        };
        stream = {
          port = 38010;
          video.port = 37998;
          control.port = 37999;
          audio.port = 38000;
          audio.microphone = false;
          audio.microphone_port = 38001;
        };
        application_scanner = [ ];
        application = [
          {
            title = "Vulkan Cube";
            boxart = "${inputs.big-files}/boxart/vulkan-cube.png";
            command = [
              "${pkgs.vulkan-tools}/bin/vkcube"
              "--wsi"
              "wayland"
            ];
          }
          {
            title = "Steam";
            boxart = "${inputs.big-files}/boxart/steam.png";
            steam_integration = true;
            command = [
              "/run/current-system/sw/bin/steam"
              "-steamos3"
              "+app_download_enable"
              "0"
              "steam://open/bigpicture"
            ];
          }
        ]
        ++ lib.optional includeMjolnirPorts [
          {
            title = "PengVIn Benchmark";
            boxart = "${inputs.big-files}/boxart/benchmark.png";
            command = [ "/run/current-system/sw/bin/pengvin-benchmark" ];
          }
        ];
      };
    };

    # Without a logged-in seat, only the streaming service needs virtual input access.
    services.udev.extraRules = lib.mkIf config.services.moonshine.enable ''
      SUBSYSTEM=="misc", KERNEL=="uhid", GROUP="moonshine", MODE="0660"
    '';

    systemd.services = lib.mkIf config.services.moonshine.enable {
      "moonshine@ops" = {
        serviceConfig.SupplementaryGroups = [ "uinput" ];
        serviceConfig.UMask = "0077";
        # Ferriscope receives black frames from Steam Big Picture with Xwayland Glamor.
        environment.XWAYLAND_NO_GLAMOR = "1";
      };
    };

    # Only direct traffic from Njord: Vili source-NATs subnet-routed clients.
    networking.firewall.extraCommands = lib.mkIf config.services.moonshine.enable (
      let
        clients = helpers.ipv4AddressesOf site "njord";
      in
      lib.concatMapStrings (client: ''
        iptables -w -A nixos-fw -i enp4s0 -s ${client}/32 -p tcp -m multiport --dports 37984,37989,38010 -j nixos-fw-accept
        iptables -w -A nixos-fw -i enp4s0 -s ${client}/32 -p udp -m multiport --dports 37998,37999,38000 -j nixos-fw-accept
      '') clients
    );
  };
}
