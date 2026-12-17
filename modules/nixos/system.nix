{
  config,
  lib,
  pkgs,
  stateVersion,
  ...
}:
let
  cfg = config.kp.system;
in
{
  options.kp.system = {
    encoding = lib.mkOption {
      type = lib.types.str;
      default = "UTF-8";
      description = "Encoding to be used throughout the system";
    };
    language = lib.mkOption {
      type = lib.types.str;
      default = "en_GB";
      description = "Language to be used throughout the system";
    };
  };

  config = {
    system.stateVersion = stateVersion;

    boot.zfs.forceImportRoot = false;

    nix = {
      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        trusted-users = [
          "root"
          "@wheel"
        ];
      };
      # Perform garbage collection weekly to maintain low disk usage
      gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 7d";
      };
      optimise.automatic = true;
    };

    powerManagement = {
      enable = true;
      powertop.enable = true;
    };

    # Dynamic timezone (pulls in geoclue, so desktops only)
    time.timeZone = lib.mkDefault "Africa/Casablanca";
    services.automatic-timezoned.enable = config.kp.desktop.enable;

    # The registry and NIX_PATH entries pin a copy of the nixpkgs source (~200 MiB);
    # servers fetch it on demand instead
    nixpkgs.flake = {
      setFlakeRegistry = config.kp.desktop.enable;
      setNixPath = config.kp.desktop.enable;
    };

    # Keep man pages everywhere, drop the heavier docs and the NixOS manual on servers
    documentation = {
      doc.enable = lib.mkDefault config.kp.desktop.enable;
      info.enable = lib.mkDefault config.kp.desktop.enable;
      nixos.enable = lib.mkDefault config.kp.desktop.enable;
    };

    # Select internationalisation properties.
    i18n = {
      defaultLocale = lib.mkDefault "${cfg.language}.${cfg.encoding}";
      extraLocaleSettings = lib.mkDefault {
        LC_ADDRESS = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_COLLATE = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_CTYPE = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_IDENTIFICATION = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_MEASUREMENT = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_MESSAGES = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_MONETARY = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_NAME = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_NUMERIC = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_PAPER = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_TELEPHONE = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_TIME = lib.mkDefault "${cfg.language}.${cfg.encoding}";
      };
    };

    environment = {
      variables = {
        LANG = lib.mkDefault "${cfg.language}.${cfg.encoding}";
        LC_ALL = lib.mkDefault "${cfg.language}.${cfg.encoding}";
      };
      localBinInPath = true;
      systemPackages = with pkgs; [
        acpi
        age
        attic-client
        bat
        btop
        curl
        direnv
        dnsutils
        fd
        fzf
        ipcalc
        iptables
        jq
        lftp
        lsb-release
        nettools
        nix-output-monitor
        nmap
        openssl
        ripgrep
        rsync
        sops
        ssh-to-age
        sudo
        tcpdump
        tldr
        traceroute
        tree
        unzip
        w3m
        wget
        yq
        zip
      ];
    };

    # Enable the OpenSSH daemon.
    services.openssh = {
      enable = true;
      openFirewall = true;
      settings = {
        PasswordAuthentication = false;
        PermitRootLogin = "prohibit-password";
      };
    };

    programs.gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
      settings = {
        default-cache-ttl = 7200;
        max-cache-ttl = 43200;
      };
    };

    programs.zsh.enable = true;
    # Unfree packages whitelist
    nixpkgs.config.allowUnfreePredicate =
      pkg:
      builtins.elem (lib.getName pkg) [
        "displaylink"
        "steam-asahi-x86"
        "steam-jupiter-unwrapped"
        "steam"
        "steamdeck-hw-theme"
      ];
    # gtk2 is marked broken in current unstable; allow it until dependents migrate.
    nixpkgs.config.problems.handlers."gtk+".broken = "warn";
  };
}
