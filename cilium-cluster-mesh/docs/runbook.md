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
cilium version --client   # cilium CLI (see below to install)
```

If the `cilium` CLI is missing, install it (macOS/arm64 shown):

```bash
CILIUM_CLI_VERSION=$(curl -sL https://raw.githubusercontent.com/cilium/cilium-cli/main/stable.txt)
curl -sL -o /tmp/cilium-cli.tar.gz \
  "https://github.com/cilium/cilium-cli/releases/download/${CILIUM_CLI_VERSION}/cilium-darwin-arm64.tar.gz"
tar xzf /tmp/cilium-cli.tar.gz -C ~/.local/bin && chmod +x ~/.local/bin/cilium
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

The script does two extra things that are **required** for the mesh to work
(learned the hard way — see section 12):

- **Shared CA:** it installs `cil-apps` first, extracts its generated
  `cilium-ca`, and installs `cil-db` with that *same* CA. Cluster Mesh requires
  all clusters to share one Cilium CA; otherwise `connect` fails with a CA
  mismatch and `--allow-mismatching-ca` does not help (KVStoreMesh, the 1.16
  default, still rejects it).
- **coredns restart:** minikube's `--cni=false` kicbase ships an
  `87-podman-bridge` CNI, so pods created before Cilium (like coredns) get a
  non-Cilium IP. The script restarts coredns after Cilium is up so DNS lives on
  the Cilium datapath.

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
# both clusters share one CA (md5 must match):
kubectl --context=$APPS_PROFILE -n kube-system get secret cilium-ca -o jsonpath='{.data.ca\.crt}' | md5
kubectl --context=$DB_PROFILE   -n kube-system get secret cilium-ca -o jsonpath='{.data.ca\.crt}' | md5
```
Expected: both nodes `Ready`; apps CiliumNode podCIDR `["10.10.0.0/..."]`, db
`["10.20.0.0/..."]`; the two `cilium-ca` md5 sums are identical.

## 4. Connect the cluster mesh

`cilium clustermesh connect` exchanges access info and writes the peer config
secret in each cluster. The peer's Cilium agents/KVStoreMesh then reach the
remote clustermesh-apiserver at the **node IP** over `cilium-poc`.

Note: the script does **not** run `cilium clustermesh enable` — the Helm install
already deployed the clustermesh-apiserver (`clustermesh.useAPIServer=true`), and
running the CLI `enable` on top re-triggers a Helm upgrade whose cert-gen hook
can time out. It just waits for the apiserver and connects. Because both clusters
share one CA (section 3), `connect` needs no `--allow-mismatching-ca`.

```bash
./scripts/connect-mesh.sh
```

**Verify:**
```bash
cilium clustermesh status --context=$APPS_PROFILE
```
Expected: `cil-db: 1/1 configured, 1/1 connected` and
`All 1 nodes are connected to all clusters`.

> macOS / Docker Desktop note: the `connect` handshake mostly uses the k8s API
> (host-reachable). If it fails reaching the clustermesh-apiserver at the node IP
> (the host cannot route to container IPs), run the `cilium` CLI from inside a
> container attached to the `cilium-poc` docker network (copy the linux `cilium`
> binary + a kubeconfig whose server points at the node IP into the container,
> then run `cilium clustermesh connect` there) — the same approach used for
> `subctl` in the Submariner POC (see section 12).

> macOS / Docker Desktop note: the `connect` handshake mostly uses the k8s API
> (host-reachable). If it fails reaching the clustermesh-apiserver at the node IP
> (the host cannot route to container IPs), run the `cilium` CLI from inside a
> container attached to the `cilium-poc` docker network (copy the linux `cilium`
> binary + a kubeconfig whose server points at the node IP into the container,
> then run `cilium clustermesh connect` there) — the same approach used for
> `subctl` in the Submariner POC (see section 12).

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

Instead of running sections 1–9 by hand:

```bash
make up        # network -> clusters -> cilium -> mesh -> workloads
make test      # assert mesh connected + cross-cluster query returns customer-1
make bench     # baseline vs mesh latency + delta
make teardown  # delete both clusters and the docker network
```
`make help` lists targets. Sub-targets: `network clusters cilium mesh workloads`.

## 12. Troubleshooting

**`cilium clustermesh connect` fails: "Cilium CA certificates do not match":**
This is the failure to expect if the clusters were installed with independent
CAs. Cluster Mesh requires a **shared Cilium CA**. `install-cilium.sh` handles
this (installs cil-apps, then installs cil-db with cil-apps's `cilium-ca`). Do
NOT rely on `--allow-mismatching-ca`: with KVStoreMesh (Cilium 1.16 default) the
remote CA is still not trusted and KVStoreMesh stays `0/1 connected` with
`x509: certificate signed by unknown authority`. To confirm a shared CA, the two
`cilium-ca` `ca.crt` md5 sums (section 3 Verify) must be identical. To diagnose
a stuck connection: `kubectl exec -n kube-system <clustermesh-apiserver-pod> -c
kvstoremesh -- /usr/bin/clustermesh-apiserver kvstoremesh-dbg troubleshoot cil-db`.

**`cilium clustermesh enable` times out ("post-upgrade hooks failed ... Job in
progress"):** the Helm install already deploys clustermesh-apiserver
(`clustermesh.useAPIServer=true`), so running the CLI `enable` on top is
redundant and its cert-gen hook can time out. `connect-mesh.sh` skips `enable`
and only runs `connect` — do the same if driving it by hand.

**Cross-cluster query FAILS / connection refused:** In our testing with
kube-proxy kept, Cilium 1.16 routed the global service to the remote backend
correctly, so this did not occur. But if you hit connection-refused on a
no-local-endpoint global ClusterIP, the likely cause is kube-proxy (iptables)
handling the ClusterIP instead of Cilium. Remedy: reinstall Cilium with
kube-proxy replacement — in `scripts/install-cilium.sh` add
`--set kubeProxyReplacement=true --set k8sServiceHost=<node-ip> --set k8sServicePort=8443`
(node IP = 192.168.101.10 for cil-apps, .20 for cil-db), then re-run
`make cilium mesh workloads`. Note the baseline is then also Cilium-LB'd.

**coredns / a pod has a non-Cilium IP (e.g. 10.244.x):** minikube's
`--cni=false` kicbase still ships an `87-podman-bridge` CNI, so pods created
before Cilium get a non-Cilium IP. `install-cilium.sh` restarts coredns after
Cilium is up; restart any other such pod (`kubectl rollout restart`) so it gets
a `10.10.x`/`10.20.x` IP.

**Nodes show `Ready` right after section 2 (before Cilium):** expected on this
kicbase — the podman-bridge CNI makes the node Ready even with `--cni=false`.
Cilium takes over on install (it renames the podman conflist to `.cilium_bak`).

**`cilium clustermesh status` not connected / TLS errors to the apiserver:**
- The peer reaches clustermesh-apiserver at the **node IP**; confirm the node IP
  is in the apiserver cert SANs (`clustermesh.apiserver.tls.server.extraIpAddresses`
  in `scripts/install-cilium.sh`).
- **(macOS)** If the `cilium clustermesh connect` handshake cannot reach the node
  IP from the host, run the `cilium` CLI from inside a container attached to the
  `cilium-poc` docker network (copy the linux `cilium` binary + a kubeconfig
  whose server points at the node IP into the container, then run
  `cilium clustermesh connect` there), the same approach used for `subctl` in
  the Submariner POC.
- Check agents: `kubectl --context=$APPS_PROFILE -n kube-system logs ds/cilium -c cilium-agent | grep -i clustermesh`.

**`mariadb.database-customer-1.svc.cluster.local` does not resolve / query FAILs:**
- The `database-customer-1` namespace and the global `mariadb` Service must exist
  on **both** clusters (sections 5 and 6).
- Confirm the annotation on both: `kubectl --context=<ctx> -n database-customer-1
  get svc mariadb -o jsonpath='{.metadata.annotations}'` includes
  `service.cilium.io/global:true`.
- Check global endpoints: `cilium clustermesh status --context=$APPS_PROFILE`.

**Pod CIDR wrong / pods not getting IPs:** confirm
`kubectl --context=<ctx> get ciliumnode -o jsonpath='{.items[0].spec.ipam.podCIDRs}'`
matches the intended CIDR (section 3).

## 13. Teardown

```bash
minikube delete -p $APPS_PROFILE
minikube delete -p $DB_PROFILE
docker network rm $DOCKER_NET || true
```
**Verify:**
```bash
minikube profile list 2>/dev/null | grep -E 'cil-apps|cil-db' || echo "clusters gone"
```
Expected: prints `clusters gone`.
