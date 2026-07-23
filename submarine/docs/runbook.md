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

## 5. Deploy the broker and join both clusters (macOS / Docker Desktop)

The broker is co-located on the db cluster and only stores mesh metadata. On
macOS with the Docker Desktop driver, `subctl` **cannot** be run from the host
for these steps (see section 6 for why), so this is scripted to run `subctl`
from inside the db node container using kubeconfigs that point at the node IPs:

```bash
./scripts/deploy-mesh.sh
```

This deploys the broker (advertising the db node IP `192.168.100.20:8443` so the
in-cluster operators can reach it) and joins both clusters with
`--force-udp-encaps` (required — see section 6).

**Verify:**
```bash
kubectl --context=$DB_PROFILE   -n submariner-operator get pods
kubectl --context=$APPS_PROFILE -n submariner-operator get pods
```
Expected: on both clusters the `submariner-gateway`, `submariner-routeagent`,
and `submariner-lighthouse-*` pods reach `Running`.

## 6. Why the macOS workaround is needed

Three Docker-Desktop-on-macOS facts force the approach in section 5:

- **API-server cert.** minikube issues the API-server cert with 3-year
  validity. macOS's Security framework (which `subctl` uses on the host)
  rejects any server cert valid > 825 days as *"certificate is not standards
  compliant"*. Inside a Linux container this limit does not apply.
- **Broker address.** minikube's kubeconfig points at `127.0.0.1:<random-port>`.
  The host can reach that, but the in-cluster Submariner operators cannot use a
  `127.0.0.1` URL — they need the db node IP `192.168.100.20:8443`. The macOS
  host **cannot** route to docker container IPs, but pods in the other cluster
  can. So `subctl` must run from inside the docker network (the db node
  container), where that one address works for both subctl and the operators.
  `deploy-broker --broker-url https://192.168.100.20:8443` stores that reachable
  URL in `broker-info.subm`.
- **Tunnel data plane.** With libreswan (IPsec) the SAs establish but raw ESP
  (IP protocol 50) is dropped by the docker bridge (traffic counters stay at 0).
  `subctl join --force-udp-encaps` UDP-encapsulates ESP (port 4500), which the
  bridge forwards, so the tunnel actually carries traffic.

## 7. Linux note (host-run subctl)

On a **Linux** host where the host can reach the minikube node IPs and there is
no 825-day cert limit, the workaround above is unnecessary — run subctl directly:

```bash
subctl deploy-broker --context=$DB_PROFILE
subctl join broker-info.subm --context=$DB_PROFILE \
  --clusterid db   --clustercidr 10.20.0.0/16 --servicecidr 10.120.0.0/16 --natt=false
subctl join broker-info.subm --context=$APPS_PROFILE \
  --clusterid apps --clustercidr 10.10.0.0/16 --servicecidr 10.110.0.0/16 --natt=false
```
(`subctl join` auto-labels the single node as the gateway.) If the tunnel
establishes but stays unhealthy, add `--force-udp-encaps` to both joins.

## 8. Verify the mesh

`subctl` here also runs in-container (see section 5). From the repo root:

```bash
docker exec $DB_PROFILE subctl show connections --kubeconfig /root/db.kubeconfig
docker exec $DB_PROFILE subctl show all         --kubeconfig /root/db.kubeconfig
```

**Verify:** `show connections` lists the `apps` cluster with `STATUS connected`
(sub-millisecond RTT), e.g.:

```
GATEWAY   CLUSTER   REMOTE IP        NAT   CABLE DRIVER   SUBNETS                       STATUS
apps      apps      192.168.100.10   no    libreswan      10.110.0.0/16, 10.10.0.0/16   connected
```

## 9. Export the MariaDB services

Apply the ServiceExports on the db cluster (equivalent to
`subctl export service`):

```bash
kubectl --context=$DB_PROFILE apply -f manifests/submariner/service-exports.yaml
```

Lighthouse distributes the imported `ServiceImport`/`EndpointSlice` into the
**same namespace as the exported service**, so those namespaces must also exist
on the apps (client) cluster — otherwise the agent logs
`Unable to distribute resource ... due to missing namespace` and DNS never
resolves. Create them (empty) on the apps cluster:

```bash
kubectl --context=$APPS_PROFILE create namespace database-customer-1
kubectl --context=$APPS_PROFILE create namespace database-customer-2
```

**Verify:**
```bash
kubectl --context=$DB_PROFILE -n database-customer-1 get serviceexport mariadb \
  -o jsonpath='{.status.conditions[?(@.type=="Valid")].status}{"\n"}'
kubectl --context=$APPS_PROFILE get serviceimport -A
```
Expected: ServiceExport condition `Valid` is `True`; a `mariadb` `ServiceImport`
appears on the apps cluster in `database-customer-1` and `database-customer-2`.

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

> The issues below marked **(macOS)** are the ones actually hit while
> validating this runbook on Docker Desktop for macOS.

**(macOS) `subctl` fails with `certificate is not standards compliant`:**
- Do not run `subctl` from the macOS host — use the in-container flow in
  section 5 (`./scripts/deploy-mesh.sh`). Cause: minikube's 3-year API-server
  cert exceeds Apple's 825-day limit; the limit does not apply inside Linux.

**`docker network create` fails / `minikube start` errors with
`user specified IP address is supported only when connecting to networks with
user configured subnets`:**
- The network must be created with an explicit `--subnet` (section 1); a bare
  `docker network create` gets an auto-subnet that rejects `--static-ip`.

**Gateway shows `connecting`/`error`, or `subctl show connections` reports
`No connections found` (section 8):**
- Confirm both node containers are on `submariner-poc` and can reach each other:
  `docker exec $APPS_PROFILE ping -c1 $DB_STATIC_IP`.
- **(macOS)** If IPsec SAs exist but carry no traffic — check with
  `kubectl --context=$DB_PROFILE -n submariner-operator exec ds/submariner-gateway \
  -- ip -s xfrm state` (bytes stay 0) — the docker bridge is dropping raw ESP.
  Re-join both clusters with `--force-udp-encaps` (section 6). `deploy-mesh.sh`
  already does this.
- Check gateway logs: `kubectl --context=$DB_PROFILE -n submariner-operator \
  logs ds/submariner-gateway`.

**CIDR overlap error during `subctl join`:**
- Re-check applied CIDRs: `kubectl --context=<ctx> cluster-info dump | grep cidr`
  and the Calico IPPool (section 2/3). CIDRs must match section 1 and the
  `--clustercidr` / `--servicecidr` join flags.

**(macOS) `*.clusterset.local` does not resolve (section 11):**
- Most common cause: the `database-customer-N` namespaces do not exist on the
  **apps** cluster. The lighthouse-agent log shows
  `Unable to distribute resource ... due to missing namespace`. Create them
  (section 9) and re-check `kubectl --context=$APPS_PROFILE get serviceimport -A`.
- Check lighthouse-coredns: `kubectl --context=$APPS_PROFILE -n submariner-operator \
  get pods | grep lighthouse`.
- Test resolution from a client pod:
  `kubectl --context=$APPS_PROFILE -n customer-apps-1 exec deploy/mysql-client -- \
  getent hosts mariadb.database-customer-1.svc.clusterset.local`.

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
