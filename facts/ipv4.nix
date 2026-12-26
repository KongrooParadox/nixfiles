# A scalar keeps the original DNS and DHCP name. Named allocations also
# publish host-interface records, independently of which address is primary.
{ lib }:
host: cfg:
let
  ipv4 = cfg.ipv4 or null;
  named = builtins.isAttrs ipv4;
  entries =
    if named then
      ipv4
    else if ipv4 == null then
      { }
    else
      {
        default = {
          address = ipv4;
          dhcpReservation = cfg.dhcpReservation or false;
        };
      };
  allocations = lib.mapAttrs (
    interface: entry:
    let
      name = if named then "${host}-${interface}" else host;
    in
    assert lib.assertMsg (
      builtins.match "[a-z0-9]([a-z0-9-]*[a-z0-9])?" interface != null && builtins.stringLength name <= 63
    ) "Invalid IPv4 allocation name ${name}";
    {
      inherit name host;
      address = entry.address or (throw "Missing IPv4 address for ${name}");
      primary = entry.primary or (builtins.length (builtins.attrNames entries) == 1);
      dhcpReservation = entry.dhcpReservation or false;
    }
  ) entries;
in
assert lib.assertMsg (
  !(cfg ? dhcpReservation && named)
) "Set dhcpReservation on each allocation of ${host}";
assert lib.assertMsg (
  ipv4 != null || !(cfg.dhcpReservation or false)
) "Missing IPv4 address for ${host}";
assert lib.assertMsg (
  ipv4 == null || lib.count (a: a.primary) (builtins.attrValues allocations) == 1
) "Expected one primary IPv4 allocation for ${host}";
allocations
