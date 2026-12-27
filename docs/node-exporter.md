# Host metrics: Skynet Prometheus + Grafana

Node exporter exposes a Prometheus pull endpoint, it does **not** send metrics
to Grafana. Each persistent NixOS/macOS host gets node exporter; the existing
Kubernetes monitoring stack on Skynet should scrape the generated job and
Grafana should query that Prometheus datasource. The `k8s` site alias is the
cluster/API VIP, not a Prometheus remote-write endpoint or scrape source.
This repository imports the private Kubernetes infrastructure flake, but
does not define the monitoring chart's workload or Grafana datasource.
The generated job is the interface for the existing cluster configuration;
the specific chart integration and live reachability must be verified there.
Do not add a second Prometheus/Grafana installation.

## Host settings

The common `kp.monitoring.nodeExporter.enable` option defaults to true,
including `isSmall` machines. Set it false to remove the service and its
scrape target, e.g. in a constrained host's module:

```nix
kp.monitoring.nodeExporter.enable = false;
```

Install media and the isolated Mjolnir kernel acceptance configuration opt
out explicitly. OCI's exporter is loopback-only because no private route
to Skynet is configured. A roaming host without a stable inventory IP
also defaults to loopback. Both need an explicit routable private address
before central scraping; the exporter can be disabled independently.

The per-host options are:

- `listenAddress`: defaults to the primary site allocation, or loopback
  where none exists. Exact private IPv4 only; never wildcard/public.
  On multi-homed hosts the primary allocation is used, so a Wi-Fi-only or
  roaming host may be temporarily down. Override with a verified stable
  private/Tailscale address if appropriate.
- `scrapeAddress`: defaults to the same address, or null for loopback.
  Can be null to omit an exporter even while it runs.
- `port`: 9100 by default.
- `allowedScraperCidrs` (NixOS): defaults to Skynet's three node IPs and
  pod CIDR. The service is source-restricted and the Linux firewall only
  opens that port on the chosen address for these sources. The local
  address can also self-probe. There is no global allowed port.
  If a cross-site route is SNATed by a subnet router, explicitly add the
  observed private egress IP as /32 after verifying the route and its
  ACLs; do not broadly open the site's LAN or public Internet.
- macOS uses an unprivileged launchd daemon bound to the exact private
  address. Linux's source allowlist does not apply on macOS; the existing
  private LAN/firewall is the security boundary. Use an owner-approved
  scoped firewall policy or keep it loopback-only if this LAN is not
  trusted. No system-wide macOS packet-filter policy is altered here.

The eventual kernel/journal log pipeline is independent. This module
does not collect logs, game FPS or Vulkan memory budgets; it provides
host CPU, memory, filesystem, network and other supported node metrics.

## Build and inspect before activation

From an authorized nixfiles checkout with access to its locked private
inputs, in Bash:

```bash
set -eu
nix build --no-link --no-update-lock-file .#checks.x86_64-linux.monitoring-fixtures
nix build --no-link --no-update-lock-file .#checks.aarch64-linux.monitoring-fixtures
nix eval --json --no-update-lock-file \
  .#nixosConfigurations.mjolnir.config.services.prometheus.exporters.node \
  --apply 'cfg: { inherit (cfg) enable listenAddress port openFirewall; }'
nix eval --json --no-update-lock-file \
  .#nixosConfigurations.mjolnir-kernel-test.config.kp.monitoring.nodeExporter.enable
```

Expected: synthetic module checks pass, Mjolnir exporter enabled on its
private address and port 9100, `openFirewall=false` (scoped rules are
defined separately), and kernel-test exporter false. Build the actual
candidate closure on the appropriate architecture before activation.
Stop if the host address differs from the inventory, the firewall is not
active, or the candidate is missing the expected service. The fixtures
do not change or probe a live machine.

## Generate the central scrape job

The flake derives this from **final** NixOS and Darwin module options,
not a duplicate host list. Disabled or null-scrape-address hosts are omitted.
Each target has a stable instance (host name), site and OS label.
The scrape pool is named `nixfiles-nodes`. Fixed relabeling adds
`exporter_source="nixfiles"` to every target and gives Linux series
`job="node-exporter"` for compatibility with existing Linux node rules;
Darwin retains `job="nixfiles-nodes"`. This does not create a second scrape
or guarantee historical series continuity across the migration.
The job has 30-second interval and 10-second timeout. Store generated data
privately; do not commit real topology or upload it as a public CI artifact.

```bash
set -eu
umask 077
work=$(mktemp -d)
nix eval --json --no-update-lock-file .#monitoring.nodeExporterTargets \
  > "$work/nixfiles-node-targets.json"
nix eval --json --no-update-lock-file .#monitoring.nodeExporterScrapeConfig \
  > "$work/nixfiles-node-scrape-config.json"
jq -e 'length > 0 and all(.[]; (.targets | length) == 1)' \
  "$work/nixfiles-node-targets.json"
jq -e 'length == 1 and .[0].job_name == "nixfiles-nodes"' \
  "$work/nixfiles-node-scrape-config.json"
printf 'Private generated scrape job: %s\n' "$work/nixfiles-node-scrape-config.json"
```

Expected: one job and one target per eligible host. The job file is a
JSON list (also valid YAML), suitable for the existing Prometheus
`scrape_configs` list or an operator chart's additional scrape configs
input. **Integrate the generated job into the existing Kubernetes
Prometheus workload configuration** using its actual chart/Secret/config
interface. Do not guess an ingress URL or push to the Grafana service.
For a standalone Prometheus configuration, a local dry-run is:

```bash
jq '{scrape_configs: .}' "$work/nixfiles-node-scrape-config.json" \
  > "$work/prometheus.yml"
nix shell --no-update-lock-file "github:NixOS/nixpkgs/$(jq -r '.nodes[.nodes[.root].inputs["nixpkgs-unstable"]].locked.rev' flake.lock)#prometheus^cli" -c \
  promtool check config "$work/prometheus.yml"
```

If the chart uses Prometheus Operator, feed the list into its supported
`additionalScrapeConfigs` interface rather than replacing the existing
configuration. Grafana retains the existing Kubernetes Prometheus data
source. In Grafana Explore, query:

```promql
up{exporter_source="nixfiles"}
```

Use the labels `instance`, `site`, and `os` to filter nodes. Example
Linux-only CPU utilization query:

```promql
100 * (1 - avg by (instance, site) (rate(node_cpu_seconds_total{exporter_source="nixfiles",job="node-exporter",os="linux",mode="idle"}[5m])))
```

This is a target/job definition, not evidence that Prometheus/Grafana
has already been configured or that cross-site routes work.

## Deployment validation (only during an approved rollout)

Before enabling the Pi exporters, inspect the existing cluster workloads:

```bash
kubectl get daemonsets -A
kubectl get services -A
```

Stop if another node-exporter DaemonSet already binds host port 9100 or
scrapes the same nodes. Reconcile the cluster chart to use one exporter
and one scrape job for those nodes, not two competing sources. No chart
changes are made by this PR.

On each selected NixOS host, after the approved NixOS activation:

```bash
systemctl is-active prometheus-node-exporter
sudo ss -ltnp 'sport = :9100'
```

Expected: active, one listener on the configured private address (or
loopback for local-only hosts), no 0.0.0.0 or IPv6 wildcard. From the
same host, replace the prompted address with the listener shown:

```bash
read -rp 'Exporter private IPv4 displayed by ss: ' addr
curl --fail --silent --show-error --max-time 10 "http://$addr:9100/metrics" \
  | grep '^node_exporter_build_info'
```

On the Mac, after an approved Darwin switch:

```bash
sudo launchctl print system/org.nixos.kp-node-exporter
sudo lsof -nP -iTCP:9100 -sTCP:LISTEN
```

From the actual Prometheus pod or its verified egress context, probe the
same private URL and confirm the target becomes `UP` in the Prometheus
targets page and then Grafana Explore. For Linux, also confirm an
unauthorized source cannot read that endpoint, including a trusted Wi-Fi
interface. Check firewall and systemd IP filtering on each backend;
the fixture checks validate generated config only, not runtime packet
filtering. Verify the actual origin of cross-site traffic before adding
a router IP to `allowedScraperCidrs`. If a site has no route, leave its
target down or set `scrapeAddress = null` until the route is approved.

No remote deployment, Kubernetes changes, firewall activation, kernel
log collection or hardware acceptance is performed by the draft PR.
