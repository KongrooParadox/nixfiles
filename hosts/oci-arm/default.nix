{ lib, modulesPath, ... }:
{
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

  kp.tailscale.enable = false;
  # There is not yet a private scrape route from Skynet to this VCN.
  # Keep metrics local until that route is configured and verified.
  kp.monitoring.nodeExporter.listenAddress = "127.0.0.1";

  imports = [
    (modulesPath + "/virtualisation/oci-image.nix")
  ];

  services.cloud-init.enable = true;
}
