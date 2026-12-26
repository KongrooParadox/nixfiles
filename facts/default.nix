{
  lib,
  sites ? import ./sites.nix,
}:
let
  siteList = builtins.attrNames sites;
  # pi1 carries the "registry" role in k8s-nix-infra's stackedTopology; add the
  # "registry" alias so the registry FQDN resolves to the registry node.
  managedHosts = lib.recursiveUpdate (import ./machines.nix) {
    pi1.aliases = [ "registry" ];
  };
  managedHostsPerSite = builtins.listToAttrs (
    map (site: {
      name = site;
      value = lib.filterAttrs (h: cfg: cfg.site == site) managedHosts;
    }) siteList
  );
  unmanagedHostsPerSite = builtins.mapAttrs (site: siteCfg: siteCfg.unmanagedHosts or { }) sites;
  hosts = lib.mapAttrs (
    site: managed:
    let
      unmanaged = unmanagedHostsPerSite.${site};
    in
    assert lib.assertMsg (
      builtins.intersectAttrs managed unmanaged == { }
    ) "Managed and unmanaged host names overlap on ${site}";
    unmanaged // managed
  ) managedHostsPerSite;
  normalize = import ./ipv4.nix { inherit lib; };
  allocations = lib.mapAttrs (_: lib.mapAttrs normalize) hosts;
  siteAllocations = site: lib.concatMap builtins.attrValues (builtins.attrValues allocations.${site});
  addressFact = a: {
    inherit (a) name;
    ipv4 = a.address;
  };
  dnsEntriesListPerSite = builtins.listToAttrs (
    map (site: {
      name = site;
      value = helpers.dnsEntriesOf site;
    }) siteList
  );
  duplicateEntries = builtins.listToAttrs (
    map (site: {
      name = site;
      value = helpers.duplicateEntriesOf site;
    }) siteList
  );
  backingMachines = builtins.mapAttrs (n: v: builtins.listToAttrs v) dnsEntriesListPerSite;
  sambaIps = builtins.listToAttrs (
    map (site: {
      name = site;
      value = helpers.ipv4AddressOf site (helpers.hostOf site "samba");
    }) siteList
  );
  helpers = {
    aliasesOf = site: name: hosts.${site}.${name}.aliases or [ ];
    gamingControlKeysOf = site: name: hosts.${site}.${name}.gamingControlKeys or [ ];
    dnsEntriesOf =
      site:
      lib.concatLists (
        lib.mapAttrsToList (
          host: cfg:
          map (name: {
            inherit name;
            value = host;
          }) ([ host ] ++ (cfg.aliases or [ ]))
        ) hosts.${site}
      )
      ++ map (a: {
        inherit (a) name;
        value = a.host;
      }) (builtins.filter (a: a.name != a.host) (siteAllocations site));
    dhcpRangeOf =
      site:
      let
        siteCfg = helpers.siteCfgOf site;
      in
      if siteCfg ? dhcp && siteCfg.dhcp ? range then
        siteCfg.dhcp.range
      else
        throw "site ${site} has no DHCP range defined";
    dhcpReservationsOf =
      site: map addressFact (builtins.filter (a: a.dhcpReservation) (siteAllocations site));
    wiredInterfaceOf =
      host: managedHosts.${host}.wiredInterface or (throw "host ${host} has no wired interface defined");
    staticIpv4AddressesOf = site: map addressFact (siteAllocations site);
    domainOf = site: "${site}.kongroo.ovh";
    duplicateEntriesOf =
      site:
      builtins.attrNames (
        lib.filterAttrs (_: entryCfg: ((builtins.length entryCfg) > 1)) (
          builtins.groupBy (e: lib.toLower e.name) dnsEntriesListPerSite.${site}
        )
      );
    fqdnOf = name: "${name}.${helpers.domainOf name}";
    hostOf =
      site: alias: backingMachines.${site}.${alias} or (throw "host or alias ${alias} is not defined");
    ipv4AllocationsOf = site: host: allocations.${site}.${host};
    ipv4AddressesOf =
      site: host: map (a: a.address) (builtins.attrValues (helpers.ipv4AllocationsOf site host));
    ipv4AddressFor =
      site: host: interface:
      (helpers.ipv4AllocationsOf site host).${interface}.address;
    ipv4AddressOf =
      site: host:
      let
        primary = lib.findFirst (a: a.primary) (throw "host ${host} has no IPv4 address defined") (
          builtins.attrValues (helpers.ipv4AllocationsOf site host)
        );
      in
      primary.address;
    nameserversNamesOf = site: (helpers.siteCfgOf site).dns.resolvers;
    nameserversIpv4AddressOf =
      site: map (server: helpers.ipv4AddressOf site server) (helpers.nameserversNamesOf site);
    recordsOf =
      site:
      let
        addresses = siteAllocations site;
        duplicates = helpers.duplicateEntriesOf site;
      in
      assert lib.assertMsg (
        duplicates == [ ]
      ) "Duplicate DNS names on ${site}: ${lib.concatStringsSep ", " duplicates}";
      assert lib.assertMsg (lib.allUnique (
        map (a: a.address) addresses
      )) "Duplicate IPv4 address on ${site}";
      lib.concatMap (
        a:
        [ "${a.host} IN A ${a.address}" ] ++ lib.optional (a.name != a.host) "${a.name} IN A ${a.address}"
      ) addresses
      ++ lib.concatLists (
        lib.mapAttrsToList (
          host: cfg: map (alias: "${alias} IN CNAME ${host}") (cfg.aliases or [ ])
        ) hosts.${site}
      );
    siteCfgOf = site: sites.${site} or (throw "site ${site} is not defined");
    siteOf =
      host:
      let
        topLevelKeys = builtins.attrNames managedHostsPerSite;
        matchingKeys = builtins.filter (
          key: builtins.isAttrs managedHostsPerSite.${key} && builtins.hasAttr host managedHostsPerSite.${key}
        ) topLevelKeys;
      in
      if matchingKeys == [ ] then
        (throw "host ${host} is not defined in facts/machines.nix")
      else if (builtins.length matchingKeys) > 1 then
        (throw "host ${host} is defined in multiple sites")
      else
        builtins.head matchingKeys;
    zoneOf = site: ''
      $ORIGIN ${helpers.domainOf site}.
      $TTL 300
      ${builtins.concatStringsSep "\n" (helpers.recordsOf site)}
    '';
  };
  platforms = lib.partition (n: managedHosts.${n}.isLinux) (builtins.attrNames managedHosts);
in
{
  facts = {
    inherit
      duplicateEntries
      hosts
      managedHosts
      sambaIps
      sites
      ;
    darwinHosts = platforms.wrong;
    nixosHosts = platforms.right;
  };
  helpers = helpers;
}
