{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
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
    # Keep host-monitoring workload out of the isolated acceptance boot.
    kp.monitoring.nodeExporter.enable = lib.mkForce false;
    boot.kernelModules = [ "nct6687" ];
    # The LLM children inherit the parent and would build unrelated test systems.
    specialisation = lib.mkForce { };

    environment.systemPackages = [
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

    assertions = [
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
          && !config.kp.monitoring.nodeExporter.enable
          && !(lib.any (
            module: builtins.elem (module.pname or "") [ "bc250-amdgpu" "nct6687d" ]
          ) config.boot.extraModulePackages);
        message = "Mjolnir kernel test must use the pinned kernel unchanged, in-tree AMDGPU/nct6687, and no CMOS writes, legacy driver modules or node exporter.";
      }
    ];
  };
}
