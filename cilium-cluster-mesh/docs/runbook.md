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

The network **must** have an explicit `--subnet` so minikube can assign
`--static-ip` (a bare `docker network create` gets an auto-subnet that rejects
static IPs).

```bash
docker network inspect $DOCKER_NET >/dev/null 2>&1 || \
  docker network create $DOCKER_NET --subnet=$NET_SUBNET --gateway=$NET_GATEWAY
```
**Verify:**
```bash
docker network inspect $DOCKER_NET -f '{{range .IPAM.Config}}{{.Subnet}} gw={{.Gateway}}{{end}}'
```
Expected: prints `192.168.101.0/24 gw=192.168.101.1`.

## 2. Create both clusters (no CNI)

Cilium is the CNI, so start with `--cni=false`. Pod CIDRs are managed by Cilium
(Task 3), not kubeadm.

```bash
minikube start -p $APPS_PROFILE --driver=docker --network=$DOCKER_NET \
  --static-ip=$APPS_STATIC_IP --cni=false \
  --service-cluster-ip-range=10.110.0.0/16
minikube start -p $DB_PROFILE --driver=docker --network=$DOCKER_NET \
  --static-ip=$DB_STATIC_IP --cni=false \
  --service-cluster-ip-range=10.120.0.0/16
```
**Verify:**
```bash
kubectl --context=$APPS_PROFILE get nodes
kubectl --context=$DB_PROFILE get nodes
docker network inspect $DOCKER_NET -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}'
```
Expected: both nodes exist and are `NotReady` (no CNI yet — fixed in section 3);
the two node containers appear on `cilium-poc` at `192.168.101.10` and `.20`.

## 3. Install Cilium (Helm)

Installs Cilium on both clusters with cluster-mesh-ready values (cluster
id/name, cluster-pool IPAM with the pod CIDR, clustermesh-apiserver as NodePort,
and the node IP added to the apiserver TLS SANs). kube-proxy is kept.

```bash
./scripts/install-cilium.sh
```

**Verify:**
```bash
kubectl --context=$APPS_PROFILE get nodes            # Ready
kubectl --context=$DB_PROFILE   get nodes            # Ready
# pod CIDR actually used by Cilium:
kubectl --context=$APPS_PROFILE get ciliumnode -o jsonpath='{.items[0].spec.ipam.podCIDRs}{"\n"}'
kubectl --context=$DB_PROFILE   get ciliumnode -o jsonpath='{.items[0].spec.ipam.podCIDRs}{"\n"}'
```
Expected: both nodes `Ready`; apps CiliumNode podCIDR `["10.10.0.0/..."]`, db
`["10.20.0.0/..."]`.

## 4. Connect the cluster mesh

`cilium clustermesh enable` finishes wiring the clustermesh-apiserver (NodePort)
and `cilium clustermesh connect` exchanges the CA/certs and writes the peer
config secret in each cluster. The peer's Cilium agents then reach the remote
clustermesh-apiserver at the **node IP** over `cilium-poc`.

```bash
./scripts/connect-mesh.sh
```

**Verify:**
```bash
cilium clustermesh status --context=$APPS_PROFILE
```
Expected: `Cluster Connections: 1/1` with `cil-db` listed and `reachable`.

> macOS / Docker Desktop note: the `connect` handshake mostly uses the k8s API
> (host-reachable). If it fails reaching the clustermesh-apiserver at the node IP
> (the host cannot route to container IPs), run the `cilium` CLI from inside the
> docker network — the same pattern the Submariner POC used for `subctl`
> (see section 12).

## 5. Deploy MariaDB (db) as a global service

```bash
kubectl --context=$DB_PROFILE apply -f manifests/db/mariadb-customer-1.yaml
kubectl --context=$DB_PROFILE -n database-customer-1 rollout status deploy/mariadb --timeout=180s
```
**Verify:**
```bash
kubectl --context=$DB_PROFILE -n database-customer-1 exec deploy/mariadb -- \
  mariadb -uappuser -papppass appdb -N -e "SELECT name FROM tenant_info;"
```
Expected: prints `customer-1`.

## 6. Make the service reachable from apps

Create the same namespace + a global `mariadb` Service on the apps cluster (no
local backends). Cilium aggregates endpoints cluster-wide, so this name resolves
to the remote MariaDB.

```bash
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mariadb-global-service.yaml
```
**Verify:**
```bash
kubectl --context=$APPS_PROFILE -n database-customer-1 get svc mariadb \
  -o jsonpath='{.metadata.annotations.service\.cilium\.io/global}{"\n"}'
```
Expected: prints `true`.

## 7. Deploy the mysql-client app

```bash
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-1.yaml
kubectl --context=$APPS_PROFILE -n customer-apps-1 rollout status deploy/mysql-client --timeout=180s
```
**Verify:** the deployment reports `successfully rolled out`.

## 8. Verify cross-cluster query

```bash
kubectl --context=$APPS_PROFILE -n customer-apps-1 logs deploy/mysql-client --tail=6
```
**Verify:** logs show `customer-1` and `OK`. This proves the app in the apps
cluster reached MariaDB in the db cluster across the Cilium mesh via the global
service. If it shows `FAIL` / name resolution errors, see section 12.

## 9. Latency benchmark (baseline vs mesh)

Runs the same probe in two places: co-located in the db cluster (baseline) and
across the mesh from the apps cluster.

```bash
./scripts/bench.sh 50
```
**Verify:** both runs print `TCP-connect` and `DB query` stats; the SUMMARY
shows baseline and mesh `DB query` lines. Results saved under `results/`.

## 10. Interpreting results

- **Baseline** = pod → local ClusterIP → local MariaDB (no mesh).
- **Mesh** = pod → global service → remote cluster → MariaDB.
- The **delta** (mesh avg − baseline avg) is the latency the Cilium mesh adds:
  the extra network hop between the two minikube containers plus mesh dataplane
  overhead.
- This is indicative, not a rigorous benchmark: a warm-up query is discarded and
  p95 is reported alongside avg, but numbers vary with host load. Re-run a few
  times.
## 11. Makefile shortcuts
## 12. Troubleshooting
## 13. Teardown
