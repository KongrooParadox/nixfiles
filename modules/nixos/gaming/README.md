# Gaming box profile

Import `modules/nixos/gaming/box.nix` on a host that can run the pinned Jovian
module. Set `kp.gaming.box.enable = true` and `kp.gaming.box.user` to the local
Steam session user. Hyprland, Sunshine, RetroDECK and startup download pausing
are on by default. Set `sunshine.gamescopeOutput` to the output name from
Gamescope's saved mode file to start the session at 1920×1080@60 Hz. Select
**Desktop** in Moonlight. Sunshine scales the stream without restarting
Gamescope or Steam. The session uses a private mode file and leaves Steam's
saved mode untouched.

Add each Home Assistant host's dedicated Steam control **public** key to
`gamingControlKeys` in the site inventory. The profile authorizes keys from
the same-site `home-assistant` alias by default. Each key is restricted to
the inventory IP and the forced Steam pause/resume command. Hosts with no
registered key get no SSH access from the profile. Override `allowedHosts`
to authorize a different same-site controller, or disable
`kp.gaming.box.homeAssistant` to opt out.

## Mjolnir PyroWave

On Njord, connect Nightjar to `192.168.2.25:37989` with PyroWave at
1920×1080, 30 FPS. Launch **Steam** for the existing `ops` library or
**PengVIn Benchmark** for a Tour with disposable saves. The Tour needs the
`7952987A` profile under `~/.local/state/PengVIn/tour-saves`.

Mjolnir starts Moonshine without a display manager or Sunshine. Opening a
stream starts Ferriscope. Disconnect to resume the same Steam session later;
quit the session in Nightjar to release Steam and the compositor. Downloads
start paused.

For pairing, forward the local-only control panel from Njord:

```sh
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:37990:127.0.0.1:37990 ops@mjolnir.oujda.kongroo.ovh
```

Open `http://127.0.0.1:37990` and approve only your Nightjar request.
Close the tunnel after pairing. The panel can launch commands as `ops`.

Mjolnir accepts direct streams from Njord on Ethernet (`192.168.2.52`)
or Wi-Fi (`192.168.2.54`). Deploy Vili's DHCP reservation and renew the
Wi-Fi lease before testing. Check `ip route get 192.168.2.25` for the
local interface and source. Vili hides the client address over Tailscale;
do not allow its address through the streaming firewall.

Hosts accepting Tailscale routes prefer main-table routes at least as
specific as a known site subnet. An unrelated network using the same
subnet can therefore win while travelling. Check the route before connecting.

Quit the session before rolling back. Generation 63 restores Gamescope,
Sunshine and **Steam (isolated)**. It retains Moonshine and its firewall
rules. Keep `~ops/.local/share/moonshine/profiles/pyrowave` for local saves.

## Home Assistant

Enable `kp.home-assistant.gaming` on the controller and add each target under
`boxes`. For download controls, enable `downloads` and set `downloads.hostKey`
to the box's independently verified Ed25519 host key. Set `downloads.user` if
the Steam session runs as someone other than `ops`. Before testing the buttons,
install the controller's matching private key as `steam-control` under the
Home Assistant config directory, owned by the Home Assistant service user and
mode `0600`. Never put private keys in Nix or Git.

Recovery is separate and opt-in. Confirm that the configured outlet powers only
the intended box and that the box boots when power returns. The webhook ID
must have the form `BOX_ID-<64 lowercase hex digits>`.

For Mjolnir, SOPS deploys the existing ID to `/run/secrets/mjolnir-recovery-id`,
owned by `hass` on Vili and `robot` on Njord, with mode `0600`. The encrypted
file is restricted to their age recipients. Vili reads this path instead of
its former config-directory file. After rotating the secret, reload
automations while disarmed and with no recovery pending.

For other boxes, set `recovery.webhookIdFile` to a readable runtime secret
path, or provision `BOX_ID-recovery-id` under Home Assistant's config directory.
The runner uses `/run/secrets/BOX_ID-recovery-id` if present, otherwise
`~/.config/BOX_ID-recovery/recovery-id`. Keep both ends on the same ID and make
each file readable only by its service or runner account.

### Autonomous recovery

Deploy the controller and runner together, with the switch disabled, no
pending power operation and the outlet on. Verify Steam stays paused after
a cold start. The optional `scripts/gaming-box-recovery.sh BOX_ID BOX_HOST
HA_HOST OFF_SECONDS probe` only tests notification delivery. Check for a
fresh notification; HTTP success does not mean recovery was authorized.

If the budget file is missing (including first setup), recovery stays blocked.
Home Assistant checks at startup, every minute and on budget operations.
Disarm recovery, check the outlet and any pending restoration, then choose
a new allowance in `input_number.mjolnir_recovery_budget` and press **Initialize
Mjolnir recovery budget** (`input_button.mjolnir_recovery_provision`). This
starts a new count at zero and dismisses the alert. Pressing Initialize again
leaves the limit and used count unchanged. Neither rearming nor
pressing Reset replaces lost accounting.

For Mjolnir, set `input_number.mjolnir_recovery_budget` (1–20) and turn on
`input_boolean.mjolnir_recovery_armed`. The Nix option
`recovery.defaultPowerCycleBudget` defaults to 5. The operator's limit takes
precedence after provisioning. Each manual OFF → ON transition or press of
`input_button.mjolnir_recovery_reset` starts a fresh allowance. Changing the
limit keeps the used count. Midnight and restarts do not reset it. Disable
recovery when the campaign ends; exhaustion leaves the switch on.

`counter.mjolnir_recovery_used` and `sensor.mjolnir_recovery_remaining` show
usage. The controller's `BOX_ID-recovery-budget` file in the Home Assistant
config directory is authoritative. Editing the counter cannot grant more
cycles. A failed network check costs nothing. Once reserved, a cycle stays
charged even if the outlet command fails or is interrupted. Disarming blocks
new cuts but does not cancel pending restoration.

The box and gateway must share a directly connected controller interface.
In each of three rounds, the gateway must answer, the box must not answer
ping, and TCP port 22 must time out or report `No route to host` with an
unresolved ARP entry (`FAILED` or `INCOMPLETE`). A disconnected cable can
look like a hung box. Check the physical link before arming.

Run `scripts/gaming-box-recovery.sh BOX_ID BOX_HOST HA_HOST OFF_SECONDS
recover` once per incident. Use the configured SSH names and `powerOffSeconds`.
No prior probe or boot ID is required. SSH returning does not prove a power
cycle occurred. Check Home Assistant, the outlet and system health before
continuing. Stop on an ambiguous outcome; do not resend or reset the budget.
For rollback, disarm, finish any pending restoration and restore the previous
controller and runner together. Keep the budget file intact.
