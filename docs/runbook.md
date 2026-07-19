# Submariner Cluster-Mesh POC — Runbook

A step-by-step guide to connect apps in one minikube cluster to MariaDB in
another, using Submariner. Run every command from the repo root. Each step ends
with a **Verify** block — do not proceed until it passes.

Pinned versions used throughout:

```bash
export SUBMARINER_VERSION=0.17.0
export APPS_PROFILE=apps
export DB_PROFILE=db
export DOCKER_NET=submariner-poc
```

## 0. Prerequisites

Install and confirm the required tools:

```bash
minikube version
kubectl version --client
docker version --format '{{.Server.Version}}'
# subctl (Submariner CLI)
curl -Ls https://get.submariner.io | VERSION=$SUBMARINER_VERSION bash
export PATH=$PATH:~/.local/bin
subctl version
```

**Verify:** every command above prints a version with no error, and
`subctl version` reports `v0.17.0`.

## 1. CIDR / network plan
## 2. Create the apps cluster
## 3. Create the db cluster
## 4. Deploy MariaDB (both tenants)
## 5. Deploy the Submariner broker (db cluster)
## 6. Join the db cluster
## 7. Join the apps cluster
## 8. Verify the mesh
## 9. Export the MariaDB services
## 10. Deploy the mysql-client apps
## 11. Verify cross-cluster queries
## 12. Troubleshooting
## 13. Teardown
