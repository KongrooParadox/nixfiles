{
  config,
  domain,
  helpers,
  isUnstable,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.kp.arr;
  withPodman = cfg.bazarr.subgen.enable || cfg.dispatcharr.enable;
  oujdaDnsIp = helpers.ipv4AddressOf "oujda" (helpers.hostOf "oujda" "dns");
  pernesDnsIp = helpers.ipv4AddressOf "pernes" (helpers.hostOf "pernes" "dns");
in
{
  options.kp.arr = {
    bazarr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Bazarr.";
      };
      subgen.enable = lib.mkEnableOption "Subgen for transcription/translation";
    };
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to enable the arr suite (Prowlarr, Radarr, Sonarr, Lidarr).";
    };

    dispatcharr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether to enable Dispatcharr.";
      };
    };

    deluge = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Deluge torrent download client.";
      };

      wireguardInterface = lib.mkOption {
        type = lib.types.str;
        default = "wg-arr-oujda";
        description = "Name of Wireguard interface to use for deluge traffic";
      };
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = domain;
      example = "my-server.example.org";
      description = ''
        FQDN domain of arr server.
        This will be used as the base url for NGINX reverse proxy.
      '';
    };

    mediaBasePath = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/media";
      example = "/var/lib/media";
      description = ''
        Base path of media folder (used for downloads).
      '';
    };

    computeBasePath = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/compute";
      description = ''
        Base path for arr apps (aka compute path).
      '';
    };

    prowlarr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Prowlarr.";
      };
    };

    radarr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Radarr.";
      };
    };

    sonarr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Sonarr.";
      };
    };

    lidarr = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable lidarr.";
      };
    };

    nzbget = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable Nzbget.";
      };
    };

    sabnzbd = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether to enable Sabnzbd.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.mkMerge [
      (lib.mkIf cfg.nzbget.enable {
        "newshosting/username" = { };
        "newshosting/password" = { };
      })
      (lib.mkIf cfg.deluge.enable {
        "deluge-auth" = {
          mode = "0440";
          group = "media";
        };
        "wireguard/proton/arr-oujda" = { };
        "wireguard/proton/p2p-2" = { };
      })
    ];

    users.groups.media = { };

    kp = {
      impermanence = lib.mkIf config.kp.impermanence.enable {
        extraDirectories =
          lib.optionals (!lib.strings.hasPrefix "/mnt" cfg.mediaBasePath) [ cfg.mediaBasePath ]
          ++ lib.optionals (!lib.strings.hasPrefix "/mnt" cfg.computeBasePath) [
            cfg.computeBasePath
            "${cfg.computeBasePath}/prowlarr"
          ]
          ++ lib.optionals cfg.nzbget.enable [ "/var/lib/nzbget" ]
          ++ lib.optionals cfg.prowlarr.enable [
            "/var/lib/private"
          ];
      };

      podman = lib.mkIf withPodman {
        enable = true;
      };

      reverseProxy = {
        enable = true;
        domain = cfg.domain;
        services = {
          bazarr.port = 6767;
          deluge.port = 8112;
          dispatcharr.port = 9191;
          lidarr.port = 8686;
          nzbget.port = 6789;
          prowlarr.port = 9696;
          radarr.port = 7878;
          sonarr.port = 8989;
        };
      };
      # Deluge vpn setup does not work if any other wireguard tunnel is enabled
      tailscale = lib.mkIf cfg.deluge.enable {
        enable = lib.mkForce false;
      };
    };

    services = {
      bazarr = lib.mkIf cfg.bazarr.enable {
        dataDir = "${cfg.computeBasePath}/bazarr";
        enable = true;
        group = "media";
        openFirewall = false;
      };

      deluge = lib.mkIf cfg.deluge.enable {
        authFile = config.sops.secrets."deluge-auth".path;
        config = {
          allow_remote = false;
          download_location = "${cfg.mediaBasePath}/downloads/torrents/current";
          max_half_open_connections = 100;
          max_connections_per_second = 100;
          move_completed = true;
          move_completed_path = "${cfg.mediaBasePath}/downloads/torrents/completed";
          outgoing_interface = cfg.deluge.wireguardInterface;
          pre_allocate_storage = false; # ZFS doesn't support fallocate
          torrentfiles_location = "${cfg.mediaBasePath}/downloads/torrents/files";
          enabled_plugins = [ "Label" ];
        };
        dataDir = "${cfg.computeBasePath}/deluge/";
        declarative = true;
        enable = true;
        group = "media";
        openFilesLimit = 2000;
        openFirewall = false;
        package = pkgs.deluged.overrideAttrs (
          lib.optionalAttrs isUnstable {
            # Both Deluge variants install the same Python distribution.
            pname = "deluge";
          }
        );
        web = {
          enable = true;
          openFirewall = false;
        };
      };

      prowlarr = lib.mkIf cfg.prowlarr.enable {
        enable = true;
        openFirewall = false;
      };

      radarr = lib.mkIf cfg.radarr.enable {
        dataDir = "${cfg.computeBasePath}/radarr/.config/Radarr";
        enable = true;
        group = "media";
        openFirewall = false;
      };

      sonarr = lib.mkIf cfg.sonarr.enable {
        dataDir = "${cfg.computeBasePath}/sonarr/.config/Sonarr";
        enable = true;
        group = "media";
        openFirewall = false;
      };

      lidarr = lib.mkIf cfg.lidarr.enable {
        dataDir = "${cfg.computeBasePath}/lidarr/.config/Lidarr";
        enable = true;
        group = "media";
        openFirewall = false;
      };

      nzbget = lib.mkIf cfg.nzbget.enable {
        enable = true;
        group = "media";
        settings = {
          MainDir = "${cfg.mediaBasePath}/downloads";
          "Server1.Name" = "Newshosting";
          "Server1.Host" = "news.newshosting.com";
          "Server1.Port" = "563";
          "Server1.Username" = config.sops.secrets."newshosting/username".path;
          "Server1.Password" = config.sops.secrets."newshosting/password".path;
        };
      };

      sabnzbd = lib.mkIf cfg.sabnzbd.enable {
        enable = true;
        group = "media";
        openFirewall = false;
      };
    };

    networking = {
      firewall = {
        allowedUDPPorts = [ 51820 ]; # Clients and peers can use the same port, see listenport
        allowedTCPPorts = lib.mkIf cfg.nzbget.enable [ 6789 ];
      };
      wg-quick.interfaces = lib.mkIf cfg.deluge.enable {
        wg-arr-oujda = lib.mkIf (cfg.deluge.wireguardInterface == "wg-arr-oujda") {
          address = [ "10.2.0.2/32" ];
          autostart = true;
          dns = [
            oujdaDnsIp
            pernesDnsIp
          ];
          privateKeyFile = config.sops.secrets."wireguard/proton/arr-oujda".path;
          peers = [
            {
              # FR#501
              publicKey = "hr/tdXvYAhoX6gCmdViw+uLXIYfGuC4W0kOIwagj0Dk=";
              allowedIPs = [
                "0.0.0.0/0"
                "::/0"
              ];
              endpoint = "178.249.212.170:51820";
              persistentKeepalive = 25;
            }
          ];
        };
        wg-p2p-2 = lib.mkIf (cfg.deluge.wireguardInterface == "wg-p2p-2") {
          address = [ "10.2.0.2/32" ];
          autostart = true;
          dns = [
            pernesDnsIp
            oujdaDnsIp
            "10.2.0.1"
          ];
          privateKeyFile = config.sops.secrets."wireguard/proton/p2p-2".path;
          peers = [
            {
              publicKey = "l9w95rYPoGJs5rStJHdsXRrwdhtqPYnvnmrVQZFEljw=";
              allowedIPs = [
                "0.0.0.0/0"
                "::/0"
              ];
              endpoint = "217.79.104.1:51820";
              persistentKeepalive = 25;
            }
          ];
        };
      };
    };

    virtualisation.oci-containers.containers = lib.mkIf withPodman {
      dispatcharr = lib.mkIf cfg.dispatcharr.enable {
        environment = {
          DISPATCHARR_ENV = "aio";
          REDIS_HOST = "localhost";
          CELERY_BROKER_URL = "redis://localhost:6379/0";
          DISPATCHARR_LOG_LEVEL = "info";
        };
        image = "ghcr.io/dispatcharr/dispatcharr:latest";
        ports = [ "127.0.0.1:9191:9191" ];
        volumes = [
          "dispatcharr_data:/data"
        ];
      };
      subgen = lib.mkIf cfg.bazarr.subgen.enable {
        environment = {
          CONCURRENT_TRANSCRIPTIONS = "2";
          TRANSCRIBE_DEVICE = "cpu";
          TRANSCRIBE_OR_TRANSLATE = "translate";
          WHISPER_MODEL = "medium";
        };
        image = "mccloud/subgen:cpu";
        ports = [ "127.0.0.1:9000:9000" ];
        volumes = [
          "${cfg.mediaBasePath}/anime:/${cfg.mediaBasePath}/anime"
          "${cfg.mediaBasePath}/series:/${cfg.mediaBasePath}/series"
          "${cfg.mediaBasePath}/movies:/${cfg.mediaBasePath}/movies"
          "${cfg.mediaBasePath}/kids:/${cfg.mediaBasePath}/kids"
        ];
      };
    };
  };
}
