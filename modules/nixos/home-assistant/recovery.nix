{
  config,
  gateway,
  box,
  lib,
  name,
  pkgs,
  target,
}:
let
  dir = config.services.home-assistant.configDir;
  ticket = "${dir}/${name}-power-pending";
  plug = box.recovery.switch;
  inherit (box.recovery) powerOffSeconds;
  arm = "input_boolean.${name}_recovery_armed";
  offElapsed = "as_timestamp(now()) - as_timestamp(states.${plug}.last_changed)";
  offLongEnough = "is_state('${plug}', 'off') and ${offElapsed} >= ${toString powerOffSeconds}";
  # After a restart, HA may need to observe a fresh uninterrupted off interval.
  ticketLifetime = toString (lib.max 900 (2 * powerOffSeconds + 300));
  gate = pkgs.writeShellApplication {
    name = "gaming-box-recovery-gate";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.iputils
      pkgs.netcat-openbsd
    ];
    text = builtins.readFile ./recovery-gate.sh;
  };
  notify = message: {
    action = "persistent_notification.create";
    data = {
      title = "${box.label} recovery";
      inherit message;
    };
  };
  checkPending = [
    {
      action = "shell_command.${name}_pending";
      response_variable = "pending";
    }
    { condition = "{{ pending.returncode == 0 }}"; }
  ];
  power = state: {
    action = "switch.turn_${state}";
    target.entity_id = plug;
  };
in
{
  webhookLocations."^~ /api/webhook/${name}-".extraConfig = ''
    access_log off;
    return 404;
  '';

  services.home-assistant = {
    extraComponents = [
      "input_boolean"
      "shell_command"
      "webhook"
    ];
    config = {
      input_boolean."${name}_recovery_armed" = {
        name = "Arm one ${box.label} power cycle";
        initial = false;
      };
      shell_command = {
        "${name}_recovery_gate" =
          "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} ${target} ${gateway}";
        "${name}_confirm_off" = "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} confirm";
        "${name}_pending" =
          "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} pending ${ticketLifetime}";
        "${name}_clear_pending" = "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} clear";
      };
      "automation ${name}" = [
        {
          id = "${name}_emergency_recovery";
          alias = "${box.label} emergency recovery";
          mode = "single";
          triggers = [
            {
              trigger = "webhook";
              webhook_id = "!include ${name}-recovery-id";
              local_only = true;
              allowed_methods = [ "POST" ];
            }
          ];
          actions = [
            { condition = "{{ trigger.platform == 'webhook' }}"; }
            {
              "if" = "{{ (trigger.json | default({})).get('action') == 'probe' }}";
              "then" = [
                (notify "Notification test received. No power action requested.")
                { stop = "Probe only"; }
              ];
            }
            {
              condition = "{{ (trigger.json | default({})).get('action') == 'recover' and is_state('${arm}', 'on') }}";
            }
            {
              action = "input_boolean.turn_off";
              target.entity_id = arm;
            }
            { condition = "{{ is_state('${arm}', 'off') and is_state('${plug}', 'on') }}"; }
            {
              action = "shell_command.${name}_recovery_gate";
              response_variable = "gate";
            }
            {
              "if" = "{{ gate.returncode != 0 }}";
              "then" = [
                (notify "Recovery refused. Check host reachability and pending recovery state before rearming.")
                { stop = "Safety gate refused"; }
              ];
            }
            { condition = "{{ is_state('${plug}', 'on') }}"; }
            (power "off")
            {
              wait_template = "{{ is_state('${plug}', 'off') }}";
              timeout = "00:00:15";
            }
            {
              "if" = "{{ not wait.completed }}";
              "then" = [
                (notify "Power off not confirmed. Inspect the outlet manually.")
                { stop = "No confirmed shutdown"; }
              ];
            }
            {
              action = "shell_command.${name}_confirm_off";
              response_variable = "confirmed";
            }
            { condition = "{{ confirmed.returncode == 0 }}"; }
            {
              event = "${name}_power_off_confirmed";
            }
          ];
        }
        {
          alias =
            if powerOffSeconds == 120 then
              "Restore ${box.label} power after two minutes off"
            else
              "Restore ${box.label} power after ${toString powerOffSeconds} seconds off";
          mode = "single";
          max_exceeded = "silent";
          triggers = [
            {
              trigger = "event";
              event_type = "${name}_power_off_confirmed";
            }
            {
              trigger = "time_pattern";
              minutes = "/1";
            }
          ];
          actions = [
            { condition = "{{ is_state('${plug}', 'off') }}"; }
          ]
          ++ checkPending
          ++ [
            {
              delay.seconds = "{{ [0, ${toString powerOffSeconds} - (${offElapsed})] | max | round(0, 'ceil') | int }}";
            }
          ]
          ++ checkPending
          ++ [
            {
              condition = "{{ ${offLongEnough} }}";
            }
            {
              action = "shell_command.${name}_clear_pending";
              response_variable = "claimed";
            }
            { condition = "{{ claimed.returncode == 0 and ${offLongEnough} }}"; }
            (power "on")
            {
              wait_template = "{{ is_state('${plug}', 'on') }}";
              timeout = "00:00:15";
            }
            {
              "if" = "{{ wait.completed }}";
              "then" = [
                (notify "Outlet reports on. Verify ${box.label}'s boot ID and SSH before rearming.")
              ];
              "else" = [ (notify "Power on not confirmed. Check the outlet.") ];
            }
          ];
        }
        {
          alias = "Cancel pending ${box.label} recovery when power returns";
          triggers = [
            {
              trigger = "state";
              entity_id = plug;
              to = "on";
            }
          ];
          actions = checkPending ++ [ { action = "shell_command.${name}_clear_pending"; } ];
        }
      ];
    };
  };
}
