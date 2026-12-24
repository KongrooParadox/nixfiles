{ config, lib, ... }:
{
  config = lib.mkIf (config.mjolnir.role == "gaming") {
    kp.gaming.box = {
      enable = true;
      user = "ops";
      sunshine.gamescopeOutput = "BCV BC250 VKMS";
    };

    boot.kernelParams = [ "amdgpu.virtual_display=0000:01:00.0,1" ];
  };
}
