# Design: Cross-Cluster DB Connectivity with Cilium Cluster Mesh (POC)

**Date:** 2026-07-22
**Status:** Approved (design)

## Goal

Demonstrate that an application in one Kubernetes cluster can reach a MariaDB
database in a *separate* cluster using **Cilium Cluster Mesh**, and **measure the
latency overhead** the mesh introduces versus a co-located (no-mesh) baseline.

This is a sibling to the Submariner POC (`submarine/`), using the same
split-cluster scenario but a different mesh technology, so the two can be
compared qualitatively.

Success criteria:
1. An app in the `apps` cluster resolves and queries the MariaDB Service living
   in the `db` cluster via a Cilium **global service**, using the ordinary
   in-cluster DNS name.
2. A benchmark reports app→DB latency for a co-located baseline and across the
   mesh, and the delta (the mesh overhead).

## Scope

**In scope**
- Two minikube clusters joined with Cilium Cluster Mesh.
- One tenant pair: app in `customer-apps-1` → MariaDB in `database-customer-1`.
- Cross-cluster reachability via Cilium global services.
- A latency benchmark: baseline (co-located) vs mesh, TCP-connect + DB query.
- A reproducible runbook + manifests + Makefile, mirroring the Submariner POC.

**Out of scope (YAGNI for a POC)**
- Multi-tenant fan-out (only one app/DB pair; the Submariner POC covers 2).
- kube-proxy replacement (kept in place — see "Cilium install").
- Persistent storage for MariaDB (`emptyDir`), TLS to the DB, HA, hardening.
- Encryption of mesh traffic (WireGuard/IPsec) — default unencrypted for the POC.
- Standing up Submariner simultaneously for a head-to-head latency comparison.

## Environment & isolation

Same host as the Submariner POC: minikube, Docker Desktop driver, macOS. To run
**independently of** the Submariner clusters, this POC uses distinct names:

| | minikube profile | Cluster ID | Cluster name | Pod CIDR | Service CIDR | Node static IP |
|---|---|---|---|---|---|---|
| apps | `cil-apps` | 1 | `cil-apps` | `10.10.0.0/16` | `10.110.0.0/16` | `192.168.101.10` |
| db   | `cil-db`   | 2 | `cil-db`   | `10.20.0.0/16` | `10.120.0.0/16` | `192.168.101.20` |

- Shared docker network: `cilium-poc`, subnet `192.168.101.0/24`, created with an
  explicit `--subnet`/`--gateway` (lesson from Submariner: `--static-ip` requires
  a user-configured subnet).
- Pod/Service CIDRs are non-overlapping across clusters (Cilium Cluster Mesh
  requires unique Pod CIDRs).
- Both node IPs sit on `cilium-poc`, so each cluster's Cilium agents can reach
  the peer's `clustermesh-apiserver` at the node IP.

## Cilium install

- Start each cluster with **`minikube start --cni=false`** (Cilium is the CNI),
  with `--service-cluster-ip-range` set per the table and a distinct
  `--static-ip` on the `cilium-poc` network.
- **Install Cilium via Helm** (pinned recent stable, e.g. 1.16.x/1.17.x) with
  explicit values:
  - `cluster.name`, `cluster.id` (per table)
  - `ipam.mode=cluster-pool`, `ipam.operator.clusterPoolIPv4PodCIDRList={<pod CIDR>}`
  - `clustermesh.useAPIServer=true`, `clustermesh.apiserver.service.type=NodePort`
  - kube-proxy **kept** (no `kubeProxyReplacement`) — lowest-risk on minikube and
    keeps the baseline vs mesh comparison honest (same Service dataplane on both
    paths). `k8sServiceHost`/`k8sServicePort` therefore not required.
- Wait for Cilium to be ready and confirm pods get IPs from the intended pod CIDR
  before meshing.

## Cluster mesh connect

- Use the **`cilium` CLI** for the mesh handshake:
  `cilium clustermesh enable` (deploys/exposes `clustermesh-apiserver` as
  NodePort) on each cluster, then `cilium clustermesh connect` between the two —
  it automates the CA/cert/secret exchange, which is painful in pure Helm.
- The peer cluster's agents must reach `clustermesh-apiserver` at the **node IP**
  (`192.168.101.x:<nodePort>`), not a `127.0.0.1` kubeconfig address. Ensure the
  advertised endpoint is the node IP; if the `connect` handshake cannot run from
  the macOS host (host can't route to container IPs), run the CLI from inside the
  docker network — the proven pattern from the Submariner POC.
- Verify with `cilium clustermesh status` (both clusters connected) and
  `cilium status`.

## Cross-cluster DB reachability (global services)

Cilium routes cross-cluster traffic via **global services** rather than a
separate DNS domain:

- The `mariadb` Service exists in namespace `database-customer-1` in **both**
  clusters, annotated `service.cilium.io/global: "true"`.
- Backends (MariaDB pods) live only in the `db` cluster. The app in the `apps`
  cluster connects to the ordinary in-cluster name
  **`mariadb.database-customer-1.svc.cluster.local`**; Cilium aggregates
  endpoints cluster-wide and routes to the remote backend.
- The `database-customer-1` namespace must exist in **both** clusters (same
  lesson as Submariner's namespace requirement).

## Components

### MariaDB (db cluster, namespace `database-customer-1`)
- `Deployment` (single replica, `emptyDir`), `Service` (ClusterIP :3306,
  annotated global), `Secret`, `ConfigMap` seeding `appdb.tenant_info` with one
  row `('customer-1')`. Reused/adapted from the Submariner POC manifests.

### App / mesh Service (apps cluster)
- `database-customer-1` namespace + a `mariadb` Service (annotated global, no
  local backends) so the name resolves and routes across the mesh.
- A `mysql-client` Deployment in `customer-apps-1` that loops a query against
  `mariadb.database-customer-1.svc.cluster.local` and logs `OK`/tenant row — the
  functional proof (mirrors Submariner).

### Latency probe
- A single probe script (in a `ConfigMap`, run on the `mariadb:11` image — no
  custom build) that performs N iterations of:
  - **TCP-connect** time to the DB `host:3306` via bash `/dev/tcp`, and
  - **MariaDB query** round-trip (`SELECT 1`) timed with `date +%s%3N`,
  then prints `min/avg/p95` for each, computed with `awk`.
- Run in two placements:
  - **Baseline:** in the **db** cluster against the local `mariadb` service.
  - **Mesh:** in the **apps** cluster against the global service across the mesh.
- `make bench` runs both and prints them side-by-side plus the **delta**; output
  is also written to `results/latency-<placement>.txt`.

## Deliverable & repo layout

Self-contained under `cilium-cluster-mesh/`, mirroring the Submariner POC:

```
cilium-cluster-mesh/
  README.md
  prompt.txt                         # original request (kept)
  Makefile                           # up / test / bench / teardown
  docs/
    runbook.md                       # step-by-step with explanations
    superpowers/specs/
      2026-07-22-cilium-cluster-mesh-poc-design.md
  manifests/
    db/    mariadb-customer-1.yaml    # Deployment/Service(global)/Secret/ConfigMap
    apps/  mysql-client-customer-1.yaml
           mariadb-global-service.yaml   # global Service stub (no backends)
    probe/ latency-probe.yaml + probe ConfigMap
  scripts/
    install-cilium.sh                # helm install per cluster (values)
    connect-mesh.sh                  # cilium clustermesh enable + connect
    bench.sh                         # run probe in both placements, print delta
  results/                           # benchmark output (gitignored)
```

The `Makefile` uses the Make-3.81-safe style from the Submariner POC (one shell
command per recipe line; loops/conditionals live in `scripts/`).

## Verification strategy

Embedded checkpoints in the runbook:
- After install: Cilium ready on both clusters; pod IPs from the intended CIDR.
- After connect: `cilium clustermesh status` shows both clusters connected.
- Functional: `mysql-client` logs show the `customer-1` row fetched across the
  mesh; `mariadb.database-customer-1.svc.cluster.local` resolves in the app pod.
- `make test` asserts the mesh is up and the cross-cluster query returns
  `customer-1`.
- `make bench` produces baseline vs mesh latency and the delta.

## Risks & mitigations

- **clustermesh-apiserver addressing on Docker Desktop macOS** → advertise the
  node IP; if the `connect` handshake can't run from the host, run the `cilium`
  CLI inside the docker network (proven Submariner pattern).
- **Cilium CNI on minikube (`--cni=false` + cluster-pool IPAM)** → confirm pods
  get IPs from the intended pod CIDR before meshing; pin a known-good Cilium
  version.
- **Global-service semantics** → confirm the app routes to the remote backend
  with no local endpoints (annotation on both clusters, namespace present on
  both).
- **Benchmark noise** → fixed iteration count, warm-up run discarded, report p95
  not just avg; note this is indicative, not a rigorous benchmark.
