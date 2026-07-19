# Submariner POC

POC: connect applications in one Kubernetes cluster to a MariaDB database in a
second cluster using [Submariner](https://submariner.io/).

Run all commands from this `submarine/` directory.

- Requirement: `project-requirement.md`
- Design: `docs/superpowers/specs/2026-07-19-submariner-cluster-mesh-poc-design.md`
- **Runbook (start here): `docs/runbook.md`**

Two minikube clusters (`apps`, `db`) joined into one Submariner ClusterSet.
mysql-client apps in `customer-apps-{1,2}` query MariaDB in
`database-customer-{1,2}` across the mesh.
