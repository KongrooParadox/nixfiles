{
  config,
  gateway,
  helpers,
  lib,
  pkgs,
  site,
  ...
}:
let
  ha = config.kp.home-assistant;
  cfg = ha.gaming;
  dir = config.services.home-assistant.configDir;
  recoveryBoxes = lib.filterAttrs (_: box: box.recovery.enable) cfg.boxes;
  outletIds = lib.mapAttrsToList (_: box: box.recovery.switch) recoveryBoxes;
  button = name: command: {
    inherit name;
    unique_id = command;
    press = [
      {
        action = "shell_command.${command}";
        response_variable = "result";
      }
      {
        "if" = "{{ result.returncode != 0 }}";
        "then" = [
          {
            action = "persistent_notification.create";
            data.message = "${name} failed. Check the Steam session and SSH access.";
          }
        ];
      }
    ];
  };
  boxConfig =
    name: box:
    let
      target = helpers.ipv4AddressOf site (helpers.hostOf site box.host);
      knownHosts = pkgs.writeText "${name}-known-hosts" ''
        ${target} ${box.downloads.hostKey}
      '';
      ssh = "${pkgs.openssh}/bin/ssh -4 -F none -T -o BatchMode=yes -o ConnectTimeout=5 -o IdentitiesOnly=yes -o IdentityAgent=none -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${knownHosts} -o GlobalKnownHostsFile=none -i ${lib.escapeShellArg "${dir}/steam-control"} ${box.downloads.user}@${target}";
      commands = lib.genAttrs [ "pause" "resume" ] (verb: "${name}_${verb}_downloads");
    in
    {
      downloads = lib.optionalAttrs box.downloads.enable {
        services.home-assistant = {
          extraComponents = [
            "shell_command"
            "template"
          ];
          config = {
            shell_command = {
              ${commands.pause} = "${ssh} pause";
              ${commands.resume} = "${ssh} resume";
            };
            template = [
              {
                button = map (verb: button "${box.label} ${verb} Steam downloads" commands.${verb}) [
                  "pause"
                  "resume"
                ];
              }
            ];
          };
        };
      };
      recovery = lib.optionalAttrs box.recovery.enable (
        import ./recovery.nix {
          inherit
            config
            name
            box
            target
            gateway
            lib
            pkgs
            ;
        }
      );
    };
  fragments = lib.concatMap (box: [
    box.downloads
    box.recovery
  ]) (lib.mapAttrsToList boxConfig cfg.boxes);
in
{
  options.kp.home-assistant.gaming = {
    enable = lib.mkEnableOption "gaming box integrations in Home Assistant";
    boxes = lib.mkOption {
      default = { };
      description = "Gaming boxes managed by this Home Assistant instance, keyed by entity ID prefix.";
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }: {
            options = {
              host = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Same-site inventory host or alias for the gaming box.";
              };
              label = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Display name in Home Assistant.";
              };
              downloads = {
                enable = lib.mkEnableOption "SSH-backed Steam pause and resume buttons";
                user = lib.mkOption {
                  type = lib.types.strMatching "[a-z_][a-z0-9_-]*";
                  default = "ops";
                  description = "Remote user running the Steam session.";
                };
                hostKey = lib.mkOption {
                  type = lib.types.strMatching "ssh-ed25519 [A-Za-z0-9+/]+={0,2}";
                  description = "Pinned SSH Ed25519 host public key, without a comment.";
                };
              };
              recovery = {
                enable = lib.mkEnableOption "budgeted autonomous power recovery";
                webhookIdFile = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = "Runtime file containing the webhook ID. Defaults to BOX_ID-recovery-id in the Home Assistant config directory.";
                };
                switch = lib.mkOption {
                  type = lib.types.strMatching "switch\\.[a-z0-9_]+";
                  description = "Outlet entity that powers only this gaming box.";
                };
                defaultPowerCycleBudget = lib.mkOption {
                  type = lib.types.ints.between 1 20;
                  default = 5;
                  description = "Initial power-cycle allowance before the operator sets a budget in Home Assistant.";
                };
                powerOffSeconds = lib.mkOption {
                  type = lib.types.ints.between 120 600;
                  default = 120;
                  description = "Minimum off time in seconds, bounded by the recovery ticket lifetime.";
                };
              };
            };
          }
        )
      );
    };
  };

  config = lib.mkIf (ha.enable && cfg.enable) {
    assertions = [
      {
        assertion = builtins.all (name: builtins.match "[a-z][a-z0-9_]*" name != null) (
          builtins.attrNames cfg.boxes
        );
        message = "Home Assistant gaming box IDs must start with a lowercase letter and contain only lowercase letters, digits or underscores.";
      }
      {
        assertion = lib.unique outletIds == outletIds;
        message = "Home Assistant recovery outlets must be exclusive to a single gaming box.";
      }
    ];
    services.home-assistant = {
      config = lib.mkMerge (map (fragment: fragment.services.home-assistant.config or { }) fragments);
      extraComponents = lib.unique (
        lib.concatMap (fragment: fragment.services.home-assistant.extraComponents or [ ]) fragments
      );
    };
    services.nginx.virtualHosts."home-assistant.${ha.domain}".locations = lib.mkMerge (
      map (fragment: fragment.webhookLocations or { }) fragments
    );
  };
}
