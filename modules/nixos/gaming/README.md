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
the intended box and that the box boots when power returns. Before deploying
an enabled recovery configuration, install a random
`BOX_ID-<64 lowercase hex digits>` webhook ID as `BOX_ID-recovery-id` under
the Home Assistant config directory, owned by the service user and mode `0600`.
Keep the same value on the operator machine at
`~/.config/BOX_ID-recovery/recovery-id`, also mode `0600`.

With recovery disarmed, run `scripts/gaming-box-recovery.sh BOX_ID BOX_HOST
HA_HOST OFF_SECONDS probe`. Use the configured `powerOffSeconds` and SSH
hostnames for `BOX_HOST` and `HA_HOST`; the script
connects as `ops` and sends the request to Home Assistant over the controller's
loopback interface. Verify the persistent notification in Home Assistant.
HTTP success alone does not prove delivery. The probe also records the box's
current boot ID for later recovery verification.

Verify that Steam stays paused on a coordinated cold start before arming
recovery. Arm only for one intended attempt. If recovery fails after power
was cut, inspect the outlet and Home Assistant before taking further action.
If Home Assistant was down during manual outlet intervention, clear any
pending recovery ticket before relying on the outlet staying off.
