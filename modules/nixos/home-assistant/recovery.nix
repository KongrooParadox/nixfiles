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
  webhookIdFile =
    if box.recovery.webhookIdFile == null then "${name}-recovery-id" else box.recovery.webhookIdFile;
  arm = "input_boolean.${name}_recovery_armed";
  budget = "input_number.${name}_recovery_budget";
  used = "counter.${name}_recovery_used";
  reset = "input_button.${name}_recovery_reset";
  present = "binary_sensor.${name}_recovery_ledger_present";
  noticeId = "${name}_recovery_budget_missing";
  missingNotice = {
    action = "persistent_notification.create";
    data = {
      notification_id = noticeId;
      title = "${box.label} recovery blocked: set a new budget";
      message = ''
        The recovery ledger is missing. Previous usage is unknown.
        Disable autonomous recovery, check the outlet and any pending restoration,
        choose a new power-cycle budget (1–20), then press Initialize ${box.label} recovery budget.
        Resetting or rearming alone will not restore recovery.
      '';
    };
  };
  dismissNotice = {
    action = "persistent_notification.dismiss";
    data.notification_id = noticeId;
  };
  stopIfMissing = {
    "if" = "{{ allowance.returncode == 3 }}";
    "then" = [
      missingNotice
      { stop = "Missing recovery ledger"; }
    ];
  };
  remaining = "[0, states('${budget}') | int(0) - states('${used}') | int(20)] | max";
  ledger = pkgs.writeShellApplication {
    name = "gaming-box-recovery-budget";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.util-linux
    ];
    text = builtins.readFile ./recovery-budget.sh;
  };
  ledgerCommand = "${ledger}/bin/gaming-box-recovery-budget ${lib.escapeShellArg "${dir}/${name}-recovery-budget"}";
  currentLimit = "{{ states('${budget}') | int(0) }}";
  updateCounter = {
    action = "counter.set_value";
    target.entity_id = used;
    data.value = "{{ allowance.stdout.split()[1] | int }}";
  };
  authorized = "is_state('${arm}', 'on') and is_state('${plug}', 'on') and states.${arm}.last_changed.isoformat() == armed_since";
  offElapsed = "as_timestamp(now()) - as_timestamp(states.${plug}.last_changed)";
  offLongEnough = "is_state('${plug}', 'off') and ${offElapsed} >= ${toString powerOffSeconds}";
  # After a restart, HA may need to observe a fresh uninterrupted off interval.
  ticketLifetime = toString (lib.max 900 (2 * powerOffSeconds + 300));
  gate = pkgs.writeShellApplication {
    name = "gaming-box-recovery-gate";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.iproute2
      pkgs.netcat-openbsd
      # Home Assistant blocks iputils ping's capset. Keep BusyBox after ip and nc.
      pkgs.busybox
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
      "counter"
      "input_boolean"
      "input_button"
      "input_number"
      "shell_command"
      "template"
      "webhook"
    ];
    config = {
      input_button."${name}_recovery_provision".name = "Initialize ${box.label} recovery budget";
      input_boolean."${name}_recovery_armed".name = "Allow autonomous ${box.label} recovery";
      input_number."${name}_recovery_budget" = {
        name = "${box.label} power-cycle budget";
        min = 1;
        max = 20;
        step = 1;
        mode = "box";
      };
      input_button."${name}_recovery_reset".name = "Reset ${box.label} recovery budget";
      counter."${name}_recovery_used" = {
        name = "${box.label} recoveries used";
        minimum = 0;
        maximum = 20;
      };
      template = [
        {
          triggers = [
            {
              trigger = "homeassistant";
              event = "start";
            }
            {
              trigger = "time_pattern";
              minutes = "/1";
            }
            {
              trigger = "event";
              event_type = "${name}_budget_provisioned";
            }
          ];
          actions = [
            {
              action = "shell_command.${name}_budget_check";
              response_variable = "ledger";
            }
          ];
          binary_sensor = [
            {
              name = "${box.label} recovery ledger present";
              default_entity_id = present;
              unique_id = "${name}_recovery_ledger_present";
              availability = "{{ ledger.returncode == 0 }}";
              state = "{{ ledger.stdout == 'present' }}";
            }
          ];
        }
        {
          sensor = [
            {
              name = "${box.label} recovery remaining";
              availability = "{{ is_state('${present}', 'on') }}";
              default_entity_id = "sensor.${name}_recovery_remaining";
              unique_id = "${name}_recovery_remaining";
              state = "{{ ${remaining} }}";
            }
          ];
        }
      ];
      shell_command = {
        "${name}_budget_check" = "${ledgerCommand} check";
        "${name}_budget_provision" = "${ledgerCommand} provision ${currentLimit} {{ states('${arm}') }}";
        "${name}_budget_load" = "${ledgerCommand} load";
        "${name}_budget_limit" = "${ledgerCommand} limit ${currentLimit}";
        "${name}_budget_reset" = "${ledgerCommand} reset ${currentLimit}";
        "${name}_budget_reserve" = "${ledgerCommand} reserve ${currentLimit}";
        "${name}_recovery_gate" =
          "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} ${target} ${gateway}";
        "${name}_confirm_off" = "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} confirm";
        "${name}_pending" =
          "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} pending ${ticketLifetime}";
        "${name}_clear_pending" = "${gate}/bin/gaming-box-recovery-gate ${lib.escapeShellArg ticket} clear";
      };
      "automation ${name}" = [
        {
          alias = "Manage ${box.label} recovery allowance";
          mode = "queued";
          triggers = [
            {
              trigger = "homeassistant";
              event = "start";
              id = "load";
            }
            {
              trigger = "state";
              entity_id = arm;
              from = "off";
              to = "on";
              id = "arm";
            }
            {
              trigger = "state";
              entity_id = reset;
              id = "reset";
            }
            {
              trigger = "state";
              entity_id = budget;
              id = "limit";
            }
            {
              trigger = "state";
              entity_id = present;
              to = "off";
              id = "lost";
            }
            {
              trigger = "state";
              entity_id = present;
              to = "on";
              id = "restored";
            }
            {
              trigger = "state";
              entity_id = "input_button.${name}_recovery_provision";
              id = "provision";
            }
          ];
          # Restoring helper state must not start a new allowance.
          conditions = [
            "{{ trigger.id in ['load', 'lost', 'restored'] or (trigger.from_state is not none and trigger.to_state is not none and trigger.to_state.context.user_id is not none) }}"
            "{{ trigger.id != 'provision' or is_state('${arm}', 'off') }}"
          ];
          actions = [
            {
              "if" = "{{ trigger.id == 'restored' }}";
              "then" = [
                dismissNotice
                { stop = "Ledger present"; }
              ];
            }
            {
              "if" = "{{ trigger.id == 'lost' }}";
              "then" = [
                missingNotice
                { stop = "Ledger disappeared"; }
              ];
            }
            {
              action = "shell_command.${name}_budget_{{ 'reset' if trigger.id == 'arm' else trigger.id }}";
              response_variable = "allowance";
            }
            {
              "if" =
                "{{ trigger.id == 'provision' and allowance.returncode == 0 and allowance.stdout == 'already_initialized' }}";
              "then" = [
                (notify "Recovery budget already initialized. Use the power-cycle budget number control to change the limit, or press Reset ${box.label} recovery budget to clear the used count.")
                { stop = "Budget already initialized"; }
              ];
            }
            {
              "if" = "{{ trigger.id == 'load' and allowance.returncode == 3 }}";
              "then" = [
                {
                  action = "input_number.set_value";
                  target.entity_id = budget;
                  data.value = box.recovery.defaultPowerCycleBudget;
                }
              ];
            }
            stopIfMissing
            {
              "if" = "{{ allowance.returncode != 0 }}";
              "then" = [
                (notify "Recovery budget unavailable. Check the controller's budget file.")
                { stop = "Budget update failed"; }
              ];
            }
            {
              "if" = "{{ trigger.id == 'load' }}";
              "then" = [
                {
                  action = "input_number.set_value";
                  target.entity_id = budget;
                  data.value = "{{ allowance.stdout.split()[0] | int }}";
                }
              ];
            }
            updateCounter
            {
              "if" = "{{ trigger.id == 'provision' }}";
              "then" = [
                dismissNotice
                {
                  event = "${name}_budget_provisioned";
                }
              ];
            }
          ];
        }
        {
          id = "${name}_emergency_recovery";
          alias = "${box.label} emergency recovery";
          mode = "single";
          triggers = [
            {
              trigger = "webhook";
              webhook_id = "!include ${webhookIdFile}";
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
              condition = "{{ (trigger.json | default({})).get('action') == 'recover' }}";
            }
            {
              "if" = "{{ not is_state('${arm}', 'on') or not is_state('${plug}', 'on') }}";
              "then" = [
                (notify "Recovery refused. Check the authorization switch and outlet state.")
                { stop = "Not authorized or outlet not on"; }
              ];
            }
            {
              "if" = "{{ ${remaining} == 0 }}";
              "then" = [
                (notify "Recovery budget exhausted or unavailable. No power action requested.")
                { stop = "No allowance"; }
              ];
            }
            { variables.armed_since = "{{ states.${arm}.last_changed.isoformat() }}"; }
            {
              action = "shell_command.${name}_recovery_gate";
              response_variable = "gate";
            }
            {
              "if" = "{{ gate.returncode != 0 }}";
              "then" = [
                (notify "Recovery refused (gate {{ gate.returncode }}). Check reachability and pending recovery state.")
                { stop = "Safety gate refused"; }
              ];
            }
            { condition = "{{ ${authorized} }}"; }
            {
              action = "shell_command.${name}_budget_reserve";
              response_variable = "allowance";
            }
            stopIfMissing
            {
              "if" = "{{ allowance.returncode != 0 }}";
              "then" = [
                (notify "Recovery refused. Budget exhausted or reservation failed.")
                { stop = "No durable reservation"; }
              ];
            }
            updateCounter
            {
              condition = "{{ ${authorized} and states('${budget}') | int(0) >= allowance.stdout.split()[1] | int }}";
            }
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
                (notify "Outlet reports on. Verify SSH and system health before continuing. {{ ${remaining} }} cycles remaining.")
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
