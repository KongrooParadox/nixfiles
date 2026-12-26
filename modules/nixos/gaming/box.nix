{
  config,
  helpers,
  inputs,
  lib,
  pkgs,
  site,
  ...
}:
let
  cfg = config.kp.gaming.box;
  steamControl = pkgs.writeShellScript "steam-downloads" (builtins.readFile ./steam-downloads.sh);
  allowedKeys = lib.concatMap (
    alias:
    let
      controller = helpers.hostOf site alias;
      ip = helpers.ipv4AddressOf site controller;
    in
    map (key: ''restrict,from="${ip}",command="${steamControl}" ${key}'') (
      helpers.gamingControlKeysOf site controller
    )
  ) cfg.homeAssistant.allowedHosts;
in
{
  imports = [
    inputs.jovian.nixosModules.default
    ./streaming.nix
  ];

  options.kp.gaming.box = {
    enable = lib.mkEnableOption "the Gamescope gaming box profile";
    autoStart = lib.mkEnableOption "starting a local Gamescope session at boot" // {
      default = true;
    };
    user = lib.mkOption {
      type = lib.types.str;
      description = "Local user running the Steam session.";
    };
    desktopSession = lib.mkOption {
      type = lib.types.str;
      default = "hyprland";
      description = "Desktop session used when leaving Gamescope.";
    };
    sunshine = {
      enable = lib.mkEnableOption "Sunshine for the gaming box" // {
        default = true;
      };
      gamescopeOutput = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Output name in the Gamescope mode file. Set to start Gamescope at 1920×1080@60 Hz for streaming.";
      };
    };
    retrodeck.enable = lib.mkEnableOption "RetroDECK for the gaming box" // {
      default = true;
    };
    pauseDownloadsOnStartup = lib.mkEnableOption "pausing Steam downloads at Gamescope startup" // {
      default = true;
    };
    homeAssistant = {
      enable = lib.mkEnableOption "Home Assistant access to Steam download controls" // {
        default = true;
      };
      allowedHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = lib.optional (builtins.any (entry: entry.name == "home-assistant") (
          helpers.dnsEntriesOf site
        )) "home-assistant";
        description = "Same-site inventory hosts or aliases whose Steam control keys are authorized.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    jovian = {
      decky-loader.enable = lib.mkDefault false;
      devices.steamdeck.enable = lib.mkDefault false;
      steam = {
        enable = true;
        inherit (cfg) autoStart user;
        desktopSession = lib.mkIf cfg.autoStart cfg.desktopSession;
      };
      steamos = {
        enableHdmiCecIntegration = lib.mkDefault false;
        enableZram = lib.mkDefault false;
      };
    };

    kp.gaming = {
      retrodeck.enable = lib.mkDefault cfg.retrodeck.enable;
      steam.enable = lib.mkDefault false; # Jovian supplies Steam.
      sunshine.enable = lib.mkDefault cfg.sunshine.enable;
    };
    programs.hyprland.enable = lib.mkIf (cfg.desktopSession == "hyprland") (lib.mkDefault true);
    users.users.${cfg.user}.openssh.authorizedKeys.keys = lib.mkIf cfg.homeAssistant.enable allowedKeys;

    systemd.services = lib.mkIf cfg.autoStart {
      display-manager.serviceConfig.ExecStartPre = lib.mkForce [
        "${pkgs.coreutils}/bin/rm -f /etc/sddm.conf.d/zzt-steamos-temp-login.conf"
        "${pkgs.coreutils}/bin/rm -f /etc/sddm.conf.d/zzt-holo-temp-login.conf"
      ];
    };
  };
}
