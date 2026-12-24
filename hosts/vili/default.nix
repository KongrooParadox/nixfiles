{
  config,
  gateway,
  helpers,
  host,
  ipv4,
  lib,
  subnet,
  ...
}:
let
  interface = helpers.wiredInterfaceOf host;
  prefixLength = builtins.fromJSON (builtins.elemAt (lib.splitString "/" subnet) 1);
in
{
  imports = [
    ./hardware-configuration.nix
  ];

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

  networking = {
    defaultGateway = {
      address = gateway;
      inherit interface;
    };
    interfaces.${interface} = {
      ipv4.addresses = [
        {
          address = ipv4;
          inherit prefixLength;
        }
      ];
      useDHCP = false;
    };
  };

  boot = {
    tmp.cleanOnBoot = true;
    growPartition = true;
    loader = {
      grub = {
        enable = false;
        device = lib.mkDefault "/dev/vda";
      };
      systemd-boot.enable = lib.mkForce false;
      generic-extlinux-compatible.enable = true;
    };
  };

  sops.secrets."mjolnir-recovery-id" = {
    sopsFile = ../../secrets/mjolnir-recovery.bin;
    format = "binary";
    owner = "hass";
    mode = "0600";
  };

  kp = {
    dhcp-server.enable = true;
    networking.networkmanager.useDHCP = false;
    dns-server.enable = true;
    home-assistant = {
      enable = true;
      gaming = {
        enable = true;
        boxes.mjolnir = {
          label = "Mjolnir";
          downloads = {
            enable = true;
            hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDLYX/uJgP/vo2WEJTevPkB8gm07m3H5NRQpU0vfSl5E";
          };
          recovery = {
            enable = true;
            webhookIdFile = config.sops.secrets."mjolnir-recovery-id".path;
            switch = "switch.tasmota_f046e0_1760_alimentation_prusa";
            powerOffSeconds = 120;
          };
        };
      };
    };
    tailscale = {
      autoconnect = true;
      exitNode = false;
      subnetRouter = true;
    };
  };
}
