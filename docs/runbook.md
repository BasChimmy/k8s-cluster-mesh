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

| Cluster | Pod CIDR | Service CIDR |
|---------|--------------|----------------|
| apps    | `10.10.0.0/16` | `10.110.0.0/16` |
| db      | `10.20.0.0/16` | `10.120.0.0/16` |

Create the shared docker network both clusters will attach to:

```bash
docker network create $DOCKER_NET || true
```

**Verify:**
```bash
docker network inspect $DOCKER_NET -f '{{.Name}}'
```
Expected: prints `submariner-poc`.

## 2. Create the apps cluster

```bash
minikube start -p $APPS_PROFILE \
  --driver=docker \
  --network=$DOCKER_NET \
  --cni=calico \
  --service-cluster-ip-range=10.110.0.0/16 \
  --extra-config=kubeadm.pod-network-cidr=10.10.0.0/16
```

**Verify:**
```bash
kubectl --context=$APPS_PROFILE get nodes -o wide
kubectl --context=$APPS_PROFILE cluster-info dump | grep -m1 -- --cluster-cidr
```
Expected: node is `Ready`; the cluster-cidr shows `10.10.0.0/16`.

## 3. Create the db cluster

```bash
minikube start -p $DB_PROFILE \
  --driver=docker \
  --network=$DOCKER_NET \
  --cni=calico \
  --service-cluster-ip-range=10.120.0.0/16 \
  --extra-config=kubeadm.pod-network-cidr=10.20.0.0/16
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE get nodes -o wide
docker network inspect $DOCKER_NET -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}'
```
Expected: db node is `Ready`; both `apps` and `db` node containers appear on
`submariner-poc` with IPs in the same subnet (mutually routable).

## 4. Deploy MariaDB (both tenants)

```bash
kubectl --context=$DB_PROFILE apply -f manifests/db/mariadb-customer-1.yaml
kubectl --context=$DB_PROFILE apply -f manifests/db/mariadb-customer-2.yaml
kubectl --context=$DB_PROFILE -n database-customer-1 rollout status deploy/mariadb
kubectl --context=$DB_PROFILE -n database-customer-2 rollout status deploy/mariadb
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE -n database-customer-1 exec deploy/mariadb -- \
  mysql -uappuser -papppass appdb -e "SELECT name FROM tenant_info;"
```
Expected: prints `customer-1`. Repeat for `database-customer-2` → `customer-2`.

## 5. Deploy the Submariner broker (db cluster)
## 6. Join the db cluster
## 7. Join the apps cluster
## 8. Verify the mesh
## 9. Export the MariaDB services
## 10. Deploy the mysql-client apps
## 11. Verify cross-cluster queries
## 12. Troubleshooting
## 13. Teardown
