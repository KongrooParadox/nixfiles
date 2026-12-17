{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  localModel = "gemma-4-E4B-it-qat-GGUF";
  contextSize = 24576;
  zfsPkgs = inputs.nixpkgs-zfs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  zfsKernelModule = zfsPkgs.callPackage (inputs.nixpkgs-zfs.outPath + "/pkgs/os-specific/linux/zfs/unstable.nix") {
    configFile = "kernel";
    kernel = config.boot.kernelPackages.kernel;
  };
in
{
  imports = [
    ../../modules/nixos/asahi
    ./hardware-configuration.nix
    inputs.apple-silicon.nixosModules.default
  ];

  config = {
    # Nixpkgs 2.4.4 stops at Linux 7.2; this Asahi kernel is 7.3.4.
    boot.zfs = {
      package = zfsPkgs.zfs_unstable;
      modulePackage = zfsKernelModule;
    };

    home-manager.users.robot.kp = {
      claude.enable = true;
      emacs.enable = false;
      obsidian.enable = true;
      pentest.enable = true;
      hyprland.bar = "noctalia";
      opencode.enable = true;
    };
    # WiFi, BT and the rest load Apple vendor firmware from the ESP; linux-firmware
    # (~0.8 GiB) had no users. Revisit if a USB device needs firmware.
    hardware.enableRedistributableFirmware = false;
    kp = {
      asahi = {
        enable = true;
        steam.enable = true;
      };
      desktop.enable = true;
      home-manager.enable = true;
      impermanence.enable = true;
      llm = {
        enable = false;
        llamaCpp = {
          enable = true;
          alias = localModel;
          modelFile = "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf";
          modelUrl = "https://huggingface.co/unsloth/gemma-4-E4B-it-qat-GGUF/resolve/main/gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf";
          contextSize = contextSize;
        };
      };
      podman.enable = true;
      samba.client.enable = true;
      tailscale = {
        autoconnect = true;
        acceptRoutes = true;
      };
      virtualization.enable = true;
      wireguard.enable = true;
      zfs = {
        enable = true;
        hostId = "720320e5";
      };
    };

    # Disable this when on the go
    time.timeZone = lib.mkForce "UTC";
    services.automatic-timezoned.enable = lib.mkForce false;

    sops.secrets."wireguard/proton/ar-25" = { };
    networking.wg-quick.interfaces.wg-ar-25 = {
      address = [ "10.2.0.2/32" ];
      autostart = false;
      dns = [
        "10.2.0.1"
      ];
      privateKeyFile = config.sops.secrets."wireguard/proton/ar-25".path;
      peers = [
        {
          publicKey = "0qOv5inT/bLBy2/vjMfwvhWTTN+qA2c/vgKMCqFYd1g=";
          allowedIPs = [
            "0.0.0.0/0"
            "::/0"
          ];
          endpoint = "103.106.58.163:51820";
          persistentKeepalive = 25;
        }
      ];
    };
  };
}
