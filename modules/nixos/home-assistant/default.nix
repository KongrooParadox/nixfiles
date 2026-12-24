{
  config,
  domain,
  lib,
  ...
}:
let
  cfg = config.kp.home-assistant;
in
{
  imports = [ ./gaming.nix ];

  options.kp.home-assistant = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to enable HA instance.";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = domain;
      example = "example.org";
      description = ''
        FQDN domain for the HA instance.
        This will be used as the base url for NGINX reverse proxy.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    kp = {
      impermanence = lib.mkIf config.kp.impermanence.enable {
        extraDirectories = [ "/var/lib/hass" ];
      };
      reverseProxy = {
        enable = true;
        domain = cfg.domain;
        services.home-assistant = {
          port = 8123;
        };
      };
    };
    services = {
      mosquitto = {
        enable = true;
        listeners = [
          {
            users.mosquitto = {
              acl = [
                "readwrite #"
              ];
              hashedPasswordFile = config.sops.secrets."mosquitto/password".path;
            };
          }
        ];
      };
      home-assistant = {
        enable = cfg.enable;
        extraComponents = [
          "apcupsd"
          "esphome"
          "met"
          "mqtt"
          "shelly"
          "tasmota"
        ];
        config = {
          default_config = { };
          automation = "!include automations.yaml";
          http = {
            server_host = [
              "127.0.0.1"
              "::1"
            ];
            trusted_proxies = [
              "127.0.0.1"
              "::1"
            ];
            use_x_forwarded_for = true;
          };
          mqtt = { };
        };
      };
    };
    systemd.tmpfiles.rules = [
      "f ${config.services.home-assistant.configDir}/automations.yaml 0600 hass hass - []"
    ];
    networking = {
      firewall.allowedTCPPorts = [ 1883 ];
    };
    sops.secrets."mosquitto/password" = { };
  };
}
