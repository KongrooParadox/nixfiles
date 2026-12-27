# Nixfiles

My flake that is supports my homelab infra-as-code, and dotfiles.

Despite having played around with Nix for a few years in my spare time, this is still very much a work in progress !

## Build config for current host

```shell
just build
```

## Switch to new config for current host

```shell
just switch
```

## Build config for remote host

```shell
just build-remote HOSTNAME
```

## Deploy new config for remote host

```shell
just deploy-remote FQDN COMMAND
```

## Build iso live environment

```shell
# x86
nix build .#nixosConfigurations.iso-x86.config.system.build.isoImage |& nom
# arm
nix build .#nixosConfigurations.iso-arm.config.system.build.isoImage |& nom
```

## Build OCI image

```shell
# arm
nix build .#nixosConfigurations.oci-arm.config.system.build.OCIImage |& nom
```

## IPv4 allocations

Managed hosts in `facts/machines.nix` and unmanaged hosts in `facts/sites.nix`
accept the same `ipv4` field. Keep `ipv4 = "192.168.2.1";` for a single
address. For multiple addresses, name each allocation and mark one primary:

```nix
{
  ipv4 = {
    ethernet = {
      address = "192.168.2.52";
      primary = true;
      dhcpReservation = true;
    };
    wifi = {
      address = "192.168.2.54";
      dhcpReservation = true;
    };
  };
}
```

For Njord, the encrypted `oujda-dhcp-macs` entries must use `njord-ethernet`
and `njord-wifi`. Scalar reservations still use the host name. The DHCP
renderer checks private identities at activation, outside the Nix store.

`helpers.ipv4AddressOf` returns the primary address. `ipv4AddressesOf`
returns all addresses, and `ipv4AddressFor` takes an allocation name as
its third argument. DNS publishes both addresses for `njord`, even when
one interface is disconnected. Use `njord-ethernet` or `njord-wifi` when
a client needs a particular interface. DNS answer order isn't guaranteed.

## Homelab monitoring

See [host node metrics](docs/node-exporter.md) for per-host opt-out,
private node-exporter listeners, the generated Skynet Prometheus scrape job,
and rollout checks. Grafana uses the Kubernetes Prometheus datasource.
