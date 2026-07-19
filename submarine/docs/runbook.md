# Submariner Cluster-Mesh POC — Runbook

A step-by-step guide to connect apps in one minikube cluster to MariaDB in
another, using Submariner. Run every command from the `submarine/` directory
(the root of this POC). Each step ends with a **Verify** block — do not proceed
until it passes.

Pinned versions used throughout:

```bash
export SUBMARINER_VERSION=0.17.0
export APPS_PROFILE=apps
export DB_PROFILE=db
export DOCKER_NET=submariner-poc
# Shared docker network subnet + one static IP per cluster (must be free on your
# host and must NOT overlap the pod/service CIDRs below). These node IPs become
# the Submariner gateway endpoints.
export NET_SUBNET=192.168.100.0/24
export NET_GATEWAY=192.168.100.1
export APPS_STATIC_IP=192.168.100.10
export DB_STATIC_IP=192.168.100.20
```

> If `192.168.100.0/24` is already used on your host, pick another free private
> /24 (check with `docker network ls` + `docker network inspect`) and adjust the
> four variables above accordingly.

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

Create the shared docker network both clusters will attach to. It **must** be
created with an explicit `--subnet` — minikube can only pin a static IP
(`--static-ip`, used in the next steps) on a network that has a user-configured
subnet. A bare `docker network create $DOCKER_NET` gets an auto-assigned subnet
and fails later with `user specified IP address is supported only when
connecting to networks with user configured subnets`.

```bash
docker network create $DOCKER_NET --subnet=$NET_SUBNET --gateway=$NET_GATEWAY
```

**Verify:**
```bash
docker network inspect $DOCKER_NET -f '{{range .IPAM.Config}}{{.Subnet}} gw={{.Gateway}}{{end}}'
```
Expected: prints `192.168.100.0/24 gw=192.168.100.1`.

## 2. Create the apps cluster

```bash
minikube start -p $APPS_PROFILE \
  --driver=docker \
  --network=$DOCKER_NET \
  --static-ip=$APPS_STATIC_IP \
  --cni=calico \
  --service-cluster-ip-range=10.110.0.0/16 \
  --extra-config=kubeadm.pod-network-cidr=10.10.0.0/16
```

**Verify:**
```bash
kubectl --context=$APPS_PROFILE get nodes -o wide
kubectl --context=$APPS_PROFILE cluster-info dump | grep -m1 -- --cluster-cidr
# Wait for Calico to finish initializing — the IPPool is only created once
# calico-kube-controllers is Ready (takes ~1-2 min after the node goes Ready).
kubectl --context=$APPS_PROFILE -n kube-system wait --for=condition=Ready \
  pod -l k8s-app=calico-kube-controllers --timeout=240s
# Confirm Calico actually allocated the intended pod CIDR (not its 10.244.0.0/16 default)
kubectl --context=$APPS_PROFILE get ippool default-ipv4-ippool -o jsonpath='{.spec.cidr}{"\n"}'
```
Expected: node is `Ready`; the cluster-cidr shows `10.10.0.0/16`; the ippool
command prints `10.10.0.0/16`. If this shows `10.244.0.0/16` (Calico's
default), the pod-network-cidr flag was not honored — the clusters would
overlap and Submariner would misroute. Delete this profile
(`minikube delete -p $APPS_PROFILE`) and recreate after patching the Calico
installation to use the intended CIDR before continuing.

## 3. Create the db cluster

```bash
minikube start -p $DB_PROFILE \
  --driver=docker \
  --network=$DOCKER_NET \
  --static-ip=$DB_STATIC_IP \
  --cni=calico \
  --service-cluster-ip-range=10.120.0.0/16 \
  --extra-config=kubeadm.pod-network-cidr=10.20.0.0/16
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE get nodes -o wide
docker network inspect $DOCKER_NET -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}'
# Wait for Calico to finish initializing before checking the IPPool.
kubectl --context=$DB_PROFILE -n kube-system wait --for=condition=Ready \
  pod -l k8s-app=calico-kube-controllers --timeout=240s
# Confirm Calico actually allocated the intended pod CIDR (not its 10.244.0.0/16 default)
kubectl --context=$DB_PROFILE get ippool default-ipv4-ippool -o jsonpath='{.spec.cidr}{"\n"}'
```
Expected: db node is `Ready`; both `apps` and `db` node containers appear on
`submariner-poc` with IPs in the same subnet (mutually routable); the ippool
command prints `10.20.0.0/16`. If this shows `10.244.0.0/16` (Calico's
default), the pod-network-cidr flag was not honored — the clusters would
overlap and Submariner would misroute. Delete this profile
(`minikube delete -p $DB_PROFILE`) and recreate after patching the Calico
installation to use the intended CIDR before continuing.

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

The broker is co-located on the db cluster. It only stores mesh metadata.

```bash
subctl deploy-broker --context=$DB_PROFILE
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE get ns broker-submariner
ls -1 broker-info.subm
```
Expected: namespace `broker-submariner` exists; `broker-info.subm` written to
the `submarine/` directory.

## 6. Join the db cluster

`subctl join` auto-labels the single node as the Submariner gateway
(`submariner.io/gateway=true`) when no node is labeled; on multi-node clusters
label it explicitly first.

```bash
subctl join broker-info.subm \
  --context=$DB_PROFILE \
  --clusterid db \
  --clustercidr 10.20.0.0/16 \
  --servicecidr 10.120.0.0/16 \
  --natt=false
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE -n submariner-operator get pods
```
Expected: `submariner-gateway`, `submariner-routeagent`, and
`submariner-lighthouse-*` pods are `Running`.

## 7. Join the apps cluster

`subctl join` auto-labels the single node as the Submariner gateway
(`submariner.io/gateway=true`) when no node is labeled; on multi-node clusters
label it explicitly first.

```bash
subctl join broker-info.subm \
  --context=$APPS_PROFILE \
  --clusterid apps \
  --clustercidr 10.10.0.0/16 \
  --servicecidr 10.110.0.0/16 \
  --natt=false
```

**Verify:**
```bash
kubectl --context=$APPS_PROFILE -n submariner-operator get pods
```
Expected: gateway, routeagent, and lighthouse pods are `Running`.

## 8. Verify the mesh

```bash
subctl show all --context=$APPS_PROFILE
subctl show connections --context=$APPS_PROFILE
```

**Verify:** `subctl show connections` lists the `db` cluster endpoint with
status `connected`. Optionally run `subctl verify --context=$APPS_PROFILE \
--tocontext=$DB_PROFILE --only connectivity --verbose` and confirm it passes.

## 9. Export the MariaDB services

Apply the ServiceExports on the db cluster (equivalent to
`subctl export service`):

```bash
kubectl --context=$DB_PROFILE apply -f manifests/submariner/service-exports.yaml
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE -n database-customer-1 get serviceexport mariadb \
  -o jsonpath='{.status.conditions[?(@.type=="Valid")].status}{"\n"}'
kubectl --context=$APPS_PROFILE -n database-customer-1 get serviceimport 2>/dev/null || \
  kubectl --context=$APPS_PROFILE get serviceimport -A
```
Expected: ServiceExport condition `Valid` is `True`; a matching `ServiceImport`
appears in the apps cluster.

## 10. Deploy the mysql-client apps

```bash
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-1.yaml
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-2.yaml
kubectl --context=$APPS_PROFILE -n customer-apps-1 rollout status deploy/mysql-client
kubectl --context=$APPS_PROFILE -n customer-apps-2 rollout status deploy/mysql-client
```

**Verify:** both deployments report `successfully rolled out`.

## 11. Verify cross-cluster queries

```bash
kubectl --context=$APPS_PROFILE -n customer-apps-1 logs deploy/mysql-client --tail=6
kubectl --context=$APPS_PROFILE -n customer-apps-2 logs deploy/mysql-client --tail=6
```

**Verify:**
- customer-apps-1 logs show `customer-1` and `OK`.
- customer-apps-2 logs show `customer-2` and `OK`.

This proves the app in the apps cluster reached MariaDB in the db cluster across
the Submariner mesh, with tenant isolation intact.

## 12. Troubleshooting

**Gateway shows `connecting`/`error` (section 8):**
- Confirm both node containers are on `submariner-poc` and can ping each other:
  `docker exec ${APPS_PROFILE} ping -c1 <db-node-ip>`.
- Check gateway logs: `kubectl --context=$APPS_PROFILE -n submariner-operator \
  logs ds/submariner-gateway`.

**CIDR overlap error during `subctl join`:**
- Re-check applied CIDRs: `kubectl --context=<ctx> cluster-info dump | grep cidr`.
- If minikube ignored the pod-network-cidr flag, recreate the cluster with the
  correct value; CIDRs must match the table in section 1 and the `--clustercidr`
  / `--servicecidr` join flags.

**`*.clusterset.local` does not resolve (section 11):**
- Confirm ServiceImport exists in the apps cluster (section 9).
- Check lighthouse-coredns: `kubectl --context=$APPS_PROFILE -n submariner-operator \
  get pods | grep lighthouse`.
- Test resolution from a client pod:
  `kubectl --context=$APPS_PROFILE -n customer-apps-1 exec deploy/mysql-client -- \
  nslookup mariadb.database-customer-1.svc.clusterset.local`.

**MariaDB not ready:** `kubectl --context=$DB_PROFILE -n database-customer-1 \
logs deploy/mariadb`.

## 13. Teardown

```bash
minikube delete -p $APPS_PROFILE
minikube delete -p $DB_PROFILE
docker network rm $DOCKER_NET || true
rm -f broker-info.subm
```

**Verify:**
```bash
minikube profile list 2>/dev/null | grep -E 'apps|db' || echo "clusters gone"
```
Expected: prints `clusters gone`.
