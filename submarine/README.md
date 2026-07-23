# Submariner POC

POC: connect applications in one Kubernetes cluster to a MariaDB database in a
second cluster using [Submariner](https://submariner.io/).

Run all commands from this `submarine/` directory.

## Quick start (Docker Desktop on macOS)

```bash
make up        # network, both clusters, MariaDB, Submariner mesh, exports, clients
make test      # assert mesh is connected and cross-cluster queries succeed
make teardown  # delete clusters, network, broker-info
```

`make help` lists all targets. The `up` flow runs these sub-targets in order:
`network clusters mariadb mesh export clients`.

- Requirement: `project-requirement.md`
- Design: `docs/superpowers/specs/2026-07-19-submariner-cluster-mesh-poc-design.md`
- **Runbook (step-by-step with explanations): `docs/runbook.md`**
- Scripts: `scripts/deploy-mesh.sh` (macOS in-network broker/join), `scripts/test-mesh.sh`

Two minikube clusters (`apps`, `db`) joined into one Submariner ClusterSet.
mysql-client apps in `customer-apps-{1,2}` query MariaDB in
`database-customer-{1,2}` across the mesh.
