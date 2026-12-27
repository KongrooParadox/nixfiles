{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # Use the same module variant that NixOS pairs with this OpenZFS userspace.
  zfsModule = config.boot.kernelPackages.${pkgs.zfs.kernelModuleAttribute};
  pinnedKernel = inputs.bc250-kernel-test.packages.x86_64-linux.bc250-kernel;
  kernelForNixos = pinnedKernel // {
    # Keep the CI kernel when NixOS extends kernelPackages; assertions below guard the ignored overrides.
    override = _: kernelForNixos;
    buildDTBs = pinnedKernel.buildDTBs or false;
    target = pinnedKernel.target or "bzImage";
  };
in
{
  config = {
    boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor kernelForNixos);
    mjolnir.virtualDisplay.enable = false;
    # Keep SSH and the local TTY up without starting the gaming session.
    systemd.defaultUnit = lib.mkForce "multi-user.target";
    jovian.steam = {
      autoStart = lib.mkForce false;
      # Without SDDM, Jovian has no session list to validate the gaming value.
      desktopSession = lib.mkForce null;
    };
    kp.gaming.sunshine.enable = lib.mkForce false;
    services.moonshine.enable = lib.mkForce false;
    # Keep host-monitoring workload out of the isolated acceptance boot.
    kp.monitoring.nodeExporter.enable = lib.mkForce false;
    boot.kernelModules = [ "nct6687" ];
    # Package the module without enabling ZFS mounts, imports, or root support.
    boot.extraModulePackages = [ zfsModule ];
    # The LLM children inherit the parent and would build unrelated test systems.
    specialisation = lib.mkForce { };

    environment.systemPackages = [
      pkgs.zfs
      pkgs.pciutils
      pkgs.rocmPackages.rocminfo
      pkgs.vulkan-tools
    ];

    hardware.bc250.features = {
      gpuPatches.enable = lib.mkForce false;
      coreUnlock.enable = lib.mkForce false;
      gpuGovernor.enable = lib.mkForce false;
      sensors.enable = lib.mkForce false;
      smuPatch.enable = lib.mkForce false;
      vramSplit = lib.mkForce null;
    };
    hardware.bc250-amdgpu.enable = lib.mkForce false;
    hardware.bc250-mesa.enable = lib.mkForce false;

    assertions = [
      {
        assertion =
          config.systemd.defaultUnit == "multi-user.target"
          && !config.jovian.steam.autoStart
          && !config.services.sunshine.enable
          && !config.services.moonshine.enable;
        message = "Mjolnir kernel test must boot to a TTY without Steam autostart, Sunshine or Moonshine.";
      }
      {
        assertion = lib.any (module: module.drvPath == zfsModule.drvPath) config.boot.extraModulePackages;
        message = "Mjolnir kernel test must include OpenZFS built for the candidate kernel.";
      }
      {
        assertion =
          config.boot.kernelPackages.kernel.drvPath == pinnedKernel.drvPath
          && pinnedKernel.drvPath == "/nix/store/c44cw1jkwc2xd4sczlm06icbd7qwj0k8-linux-bc250-7.3.8.drv"
          && config.boot.kernelPatches == [ ]
          && config.boot.kernel.randstructSeed == ""
          && config.boot.kernel.features == { }
          && !config.hardware.bc250.features.gpuPatches.enable
          && builtins.elem "nct6687" config.boot.kernelModules
          && !(lib.any (lib.hasPrefix "amdgpu.virtual_display=") config.boot.kernelParams)
          && !config.hardware.bc250.features.coreUnlock.enable
          && !config.hardware.bc250.features.gpuGovernor.enable
          && !config.hardware.bc250.features.sensors.enable
          && !config.hardware.bc250.features.smuPatch.enable
          && config.hardware.bc250.features.vramSplit == null
          && !config.hardware.bc250-amdgpu.enable
          && !config.hardware.bc250-mesa.enable
          && !config.kp.monitoring.nodeExporter.enable
          && !(lib.any (
            module:
            builtins.elem (module.pname or "") [
              "bc250-amdgpu"
              "nct6687d"
            ]
          ) config.boot.extraModulePackages);
        message = "Mjolnir kernel test must use the pinned kernel unchanged, in-tree AMDGPU/nct6687, and no CMOS writes, legacy driver modules or node exporter.";
      }
    ];
  };
}
