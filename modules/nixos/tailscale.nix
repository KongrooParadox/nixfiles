{
  config,
  lib,
  pkgs,
  subnet,
  site,
  ...
}:
let
  cfg = config.kp.tailscale;
  keyName = "tailscale/keys/${site}";
  siteSubnets = lib.unique (lib.mapAttrsToList (_: cfg: cfg.subnet) (import ../../facts/sites.nix));
  # Tailscale looks up table 52 at 5270. Only prefer local-origin traffic
  # and reject less-specific routes (including the default) when away.
  lanRules =
    action:
    lib.concatMapStrings (
      cidr:
      let
        prefix = lib.toInt (lib.last (lib.splitString "/" cidr));
        selector = "pref 5260 iif lo to ${cidr} lookup main";
      in
      ''
        existing=$(ip -4 rule show ${selector})
        if [[ ${if action == "add" then "-z" else "-n"} "$existing" ]]; then
          ip -4 rule ${action} ${selector} suppress_prefixlength ${toString (prefix - 1)}
        fi
      ''
    ) siteSubnets;
in
{
  options.kp.tailscale = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to enable Tailscale";
    };

    autoconnect = lib.mkEnableOption "enables autoconnect via authKey";

    ssh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to enable Tailscale SSH";
    };

    exitNode = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether this node should advertise itself as an exit node";
    };

    subnetRouter = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether this node acts as a subnet router";
    };

    acceptDns = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to accept DNS config from tailscale";
    };

    acceptRoutes = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to accept routes from other subnet routers";
    };

    advertisedRoutes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ subnet ];
      example = [ "192.168.1.0/24" ];
      description = "Routes to advertise when acting as a subnet router";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.mkIf cfg.autoconnect {
      "${keyName}" = { };
    };

    networking = lib.mkIf cfg.subnetRouter {
      firewall = {
        allowedUDPPortRanges = [
          {
            from = 40000;
            to = 40010;
          }
        ];
        allowedTCPPortRanges = [
          {
            from = 40000;
            to = 40010;
          }
        ];
      };
    };

    systemd.services = {
      tailscale-lan = lib.mkIf cfg.acceptRoutes {
        description = "Prefer known site LANs before Tailscale subnet routes";
        wantedBy = [ "multi-user.target" ];
        before = [ "tailscaled.service" ];
        path = [ pkgs.iproute2 ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
        };
        script = lanRules "add";
        preStop = lanRules "del";
      };
      ethtool-tailscale = lib.mkIf (cfg.exitNode or cfg.subnetRouter) {
        description = "ethtool optimizations for tailscale performance";
        serviceConfig = {
          Type = "oneshot";
          User = "root";
          ExecStart = ''
            NETDEV=$(ip -o route get 8.8.8.8 | cut -f 5 -d " ")
            ${pkgs.ethtool}/bin/ethtool -K $NETDEV rx-udp-gro-forwarding on rx-gro-list off
          '';
        };
        wantedBy = [ "network-pre.target" ];
      };
    };

    services.tailscale = {
      authKeyFile = if cfg.autoconnect then config.sops.secrets."${keyName}".path else null;
      enable = true;
      extraUpFlags =
        lib.optional cfg.ssh "--ssh"
        ++ lib.optional cfg.acceptDns "--accept-dns"
        ++ lib.optional cfg.acceptRoutes "--accept-routes"
        ++ lib.optional cfg.subnetRouter "--advertise-routes=${lib.concatStringsSep "," cfg.advertisedRoutes}";
      extraSetFlags = lib.optional cfg.exitNode "--advertise-exit-node";
      openFirewall = true;
      useRoutingFeatures = if cfg.subnetRouter then "server" else "client";
    };
  };
}
