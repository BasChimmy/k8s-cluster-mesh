# Design: Cross-Cluster DB Connectivity with Submariner (POC)

**Date:** 2026-07-19
**Status:** Approved (design)

## Goal

Demonstrate that applications running in one Kubernetes cluster can connect to a
MariaDB database running in a *separate* Kubernetes cluster, using
[Submariner](https://submariner.io/) as the cluster-mesh solution. Both clusters
run locally as minikube profiles on macOS (docker driver).

Success criterion: a mysql-client running in the `apps` cluster resolves and
queries a MariaDB `Service` living in the `db` cluster, and the query result is
visible in `kubectl logs`.

## Scope

**In scope**
- Two minikube clusters joined into one Submariner ClusterSet.
- MariaDB (2 tenants) in the `db` cluster; mysql-client (2 tenants) in the `apps` cluster.
- Cross-cluster service discovery via Submariner Lighthouse (`*.clusterset.local`).
- A reproducible Markdown runbook with copy-paste commands, verification checks,
  and teardown.

**Out of scope (YAGNI for a POC)**
- Persistent storage for MariaDB (use `emptyDir`).
- TLS to the database, secrets management beyond a plain k8s Secret.
- High availability, multiple gateway nodes, production hardening.
- Globalnet (avoided by choosing non-overlapping CIDRs up front).
- A third dedicated broker cluster (broker co-located on the `db` cluster).

## Topology

```
┌─────────────────────────────┐        ┌─────────────────────────────┐
│  Cluster: apps              │        │  Cluster: db                │
│                             │        │                             │
│  ns customer-apps-1         │        │  ns database-customer-1     │
│    └ mysql-client Deploy ───┼──┐  ┌──┼──→ mariadb Deploy + Svc     │
│                             │  │  │  │                             │
│  ns customer-apps-2         │  │  │  │  ns database-customer-2     │
│    └ mysql-client Deploy ───┼─┐│  ││─┼──→ mariadb Deploy + Svc     │
│                             │ ││  ││ │                             │
│  Submariner gateway ────────┼─┼┼──┼┼─┼──── Submariner gateway      │
└─────────────────────────────┘ └┼──┼┘ └─────────────────────────────┘
                                  │  │      (Broker lives here)
                          IPsec tunnel over shared docker network
```

**Tenant mapping (1:1):**
- `customer-apps-1` → `database-customer-1`
- `customer-apps-2` → `database-customer-2`

Each cluster is single-node; that node is labeled the Submariner gateway.

## Networking design (the critical part)

Submariner requires **non-overlapping Pod and Service CIDRs** across clusters and
mutual reachability between the two gateway endpoints.

| Cluster | Pod CIDR | Service CIDR |
|---------|--------------|----------------|
| apps    | `10.10.0.0/16` | `10.110.0.0/16` |
| db      | `10.20.0.0/16` | `10.120.0.0/16` |

- CIDRs are set at cluster creation via minikube flags:
  - `--service-cluster-ip-range=<service CIDR>`
  - `--extra-config=kubeadm.pod-network-cidr=<pod CIDR>`
  - `--cni=calico` (a CNI that honors the configured pod CIDR).
- **Both minikube profiles are placed on one shared docker network**
  (`minikube start --network submariner-poc …`), so the two node IPs sit in the
  same docker bridge subnet and are mutually routable — this is what lets the
  Submariner gateways establish the tunnel.
- Because CIDRs are non-overlapping, **Globalnet is not needed**.
- Cable driver: Submariner default (libreswan / IPsec) is acceptable for the POC.

## Service discovery & connection path

1. Each `database-customer-N` namespace has a MariaDB `Service` (ClusterIP).
2. The service is exported with `subctl export service` (creates a `ServiceExport`).
3. Submariner Lighthouse makes it resolvable cluster-set-wide as
   `mariadb.database-customer-N.svc.clusterset.local`.
4. The mysql-client in `customer-apps-N` connects to that DNS name.

Packet path: client pod → local gateway → IPsec tunnel → remote gateway →
MariaDB Service → MariaDB pod.

## Components

### MariaDB (db cluster, per tenant namespace)
- `Deployment` (single replica, `emptyDir` volume — no persistence).
- `Service` (ClusterIP, port 3306).
- `Secret` holding root/user password.
- Seeded on startup with a demo database and a table containing a few rows, so a
  `SELECT` returns visible, tenant-identifiable data (e.g. a row naming the tenant).

### mysql-client (apps cluster, per tenant namespace)
- `Deployment` (single replica) running a shell loop:
  every ~10s, run `mysql -h mariadb.database-customer-N.svc.clusterset.local …
  -e "SELECT …"` and print the result.
- Continuous output means `kubectl logs -f` is the live proof of connectivity.
- Credentials injected via env/Secret matching the target MariaDB.

## Deliverable: Markdown runbook + manifests

A single ordered runbook under `docs/`, with each step containing the command,
a verification check, and expected output. Raw k8s manifests referenced by the
runbook live alongside it so every step is copy-paste.

Runbook sections:

0. **Prerequisites** — minikube, kubectl, docker, `subctl`, calico availability.
1. **CIDR / network plan** — the table above; create the shared docker network.
2. **Create `apps` cluster** — profile with CIDRs, CNI, shared network.
3. **Create `db` cluster** — same, non-overlapping CIDRs.
4. **Deploy MariaDB** — both `database-customer-N` namespaces.
5. **Deploy broker** on the `db` cluster (`subctl deploy-broker`).
6. **Join `db` cluster** to the broker (`subctl join`, label gateway node).
7. **Join `apps` cluster** to the broker.
8. **Verify mesh** — `subctl show all`, `subctl verify` (or connectivity checks).
9. **Export MariaDB services** — `subctl export service` for each tenant.
10. **Deploy mysql-client apps** — both `customer-apps-N` namespaces.
11. **Verify cross-cluster query** — `kubectl logs` shows successful SELECT results.
12. **Troubleshooting** — CIDR overlap, gateway not connecting, clusterset DNS
    not resolving, IPsec tunnel down.
13. **Teardown** — delete both minikube profiles and the shared docker network.

## Verification strategy

For a runbook-style POC, "testing" = verification checkpoints embedded in the
runbook:
- After cluster creation: nodes Ready, correct CIDRs applied.
- After join: `subctl show connections` reports the peer gateway `connected`.
- After export: `subctl show endpoints` / service import present in `apps` cluster.
- Final: mysql-client logs show tenant-specific rows fetched from the remote DB,
  and tenant isolation holds (apps-1 reaches db-1's data, apps-2 reaches db-2's).

## Repository layout (proposed)

This POC is self-contained under the `submarine/` root folder (each mesh
solution gets its own root folder). Run all commands from `submarine/`.

```
submarine/
  README.md
  project-requirement.md
  docs/
    runbook.md                     # the ordered runbook
    superpowers/specs/
      2026-07-19-submariner-cluster-mesh-poc-design.md
  manifests/
    db/
      mariadb-customer-1.yaml
      mariadb-customer-2.yaml
    apps/
      mysql-client-customer-1.yaml
      mysql-client-customer-2.yaml
    submariner/
      service-exports.yaml         # optional declarative ServiceExports
```

## Risks & mitigations

- **Gateways can't reach each other** → ensure both profiles share one docker
  network; verify node IPs are in the same subnet before joining.
- **Pod CIDR not honored by minikube** → use Calico CNI and confirm the applied
  pod CIDR post-creation; adjust if minikube ignores the flag.
- **clusterset.local DNS not resolving** → confirm Lighthouse DNS is configured
  in CoreDNS and the ServiceExport propagated to the broker.
- **subctl/Submariner version drift** → pin a known-good Submariner version in
  the prerequisites section.
