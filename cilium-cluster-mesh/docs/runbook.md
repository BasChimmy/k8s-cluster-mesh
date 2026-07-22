# Cilium Cluster-Mesh POC — Runbook

Connect an app in one minikube cluster to MariaDB in another using Cilium
Cluster Mesh, then measure the added latency. Run every command from the
`cilium-cluster-mesh/` directory. Each step ends with a **Verify** block.

Pinned config (keep in sync with the Makefile):

```bash
export CILIUM_VERSION=1.16.5
export APPS_PROFILE=cil-apps
export DB_PROFILE=cil-db
export DOCKER_NET=cilium-poc
export NET_SUBNET=192.168.101.0/24
export NET_GATEWAY=192.168.101.1
export APPS_STATIC_IP=192.168.101.10
export DB_STATIC_IP=192.168.101.20
```

## 0. Prerequisites

```bash
minikube version
kubectl version --client
docker version --format '{{.Server.Version}}'
helm version --short
cilium version --client   # cilium CLI; install from https://github.com/cilium/cilium-cli
```
**Verify:** every command prints a version with no error.

## 1. Create the docker network
## 2. Create both clusters (no CNI)
## 3. Install Cilium (Helm)
## 4. Connect the cluster mesh
## 5. Deploy MariaDB (db) as a global service
## 6. Make the service reachable from apps
## 7. Deploy the mysql-client app
## 8. Verify cross-cluster query
## 9. Latency benchmark (baseline vs mesh)
## 10. Interpreting results
## 11. Makefile shortcuts
## 12. Troubleshooting
## 13. Teardown
