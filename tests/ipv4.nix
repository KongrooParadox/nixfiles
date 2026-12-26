{ lib, helpers }:
let
  site = "oujda";
  records = helpers.recordsOf site;
  fixture =
    host:
    (import ../facts {
      inherit lib;
      sites.test = {
        subnet = "192.168.8.0/24";
        unmanagedHosts.printer = host;
      };
    }).helpers;
  printer = {
    aliases = [ "print" ];
    ipv4 = {
      ethernet.address = "192.168.8.10";
      wifi = {
        address = "192.168.8.11";
        primary = true;
        dhcpReservation = true;
      };
    };
  };
  h = fixture printer;
  rejects =
    host: !(builtins.tryEval (builtins.deepSeq ((fixture host).recordsOf "test") true)).success;
in
assert
  builtins.filter (lib.hasPrefix "njord IN A ") records == [
    "njord IN A 192.168.2.52"
    "njord IN A 192.168.2.54"
  ];
assert builtins.elem "njord-ethernet IN A 192.168.2.52" records;
assert builtins.elem "njord-wifi IN A 192.168.2.54" records;
assert helpers.ipv4AddressOf site "njord" == "192.168.2.52";
assert helpers.ipv4AddressFor site "njord" "wifi" == "192.168.2.54";
assert
  builtins.filter (
    r:
    builtins.elem r.name [
      "njord-ethernet"
      "njord-wifi"
    ]
  ) (helpers.dhcpReservationsOf site) == [
    {
      name = "njord-ethernet";
      ipv4 = "192.168.2.52";
    }
    {
      name = "njord-wifi";
      ipv4 = "192.168.2.54";
    }
  ];
assert helpers.hostOf site "njord-wifi" == "njord";
assert helpers.ipv4AddressesOf site "box" == [ "192.168.2.1" ];
assert h.ipv4AddressOf "test" "printer" == "192.168.8.11";
assert
  h.dhcpReservationsOf "test" == [
    {
      name = "printer-wifi";
      ipv4 = "192.168.8.11";
    }
  ];
assert builtins.elem "print IN CNAME printer" (h.recordsOf "test");
assert rejects (lib.recursiveUpdate printer { ipv4.wifi.primary = false; });
assert rejects (lib.recursiveUpdate printer { ipv4.ethernet.primary = true; });
assert rejects (printer // { aliases = [ "printer-wifi" ]; });
assert rejects (lib.recursiveUpdate printer { ipv4.wifi.address = "192.168.8.10"; });
true
