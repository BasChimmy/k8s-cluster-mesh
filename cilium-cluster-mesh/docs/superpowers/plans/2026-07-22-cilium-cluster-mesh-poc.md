# Cilium Cluster-Mesh POC Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a reproducible POC proving a mysql-client in one minikube cluster can query MariaDB in a second cluster via Cilium Cluster Mesh, and measure the latency the mesh adds versus a co-located baseline.

**Architecture:** Two minikube profiles (docker driver) on a shared docker network with non-overlapping pod CIDRs, each running Cilium (Helm) as its CNI, joined with Cilium Cluster Mesh. The MariaDB Service is a Cilium global service reachable cross-cluster by its ordinary `svc.cluster.local` name. Deliverable is a step-by-step runbook + manifests + scripts + a Makefile.

**Tech Stack:** minikube (docker driver, `--cni=false`), Cilium (Helm, pinned 1.16.5) + `cilium` CLI, kube-proxy kept, MariaDB, bash/awk probe, Markdown.

## Global Constraints

- Platform: macOS, minikube docker driver. Runs independently of the Submariner POC.
- minikube profiles: `cil-apps`, `cil-db`. Cluster IDs: apps=1, db=2. Cluster names = profile names.
- Pod CIDRs (Cilium cluster-pool IPAM): apps `10.10.0.0/16`, db `10.20.0.0/16` (non-overlapping — required by cluster mesh).
- Service CIDRs: apps `10.110.0.0/16`, db `10.120.0.0/16`.
- Shared docker network `cilium-poc`, subnet `192.168.101.0/24`, gateway `192.168.101.1`. Node static IPs: apps `192.168.101.10`, db `192.168.101.20`.
- Cilium version pinned: `1.16.5`. kube-proxy is **kept** (no `kubeProxyReplacement`).
- clustermesh-apiserver exposed as **NodePort**; its TLS cert must include the node IP (`clustermesh.apiserver.tls.server.extraIpAddresses`).
- Cross-cluster access via Cilium global services: Service `mariadb` in namespace `database-customer-1` in **both** clusters, annotated `service.cilium.io/global: "true"`; the namespace must exist on **both** clusters.
- One tenant pair only: app `customer-apps-1` → DB `database-customer-1`. MariaDB creds: db `appdb`, user `appuser`, password `apppass`, root `poc-secret-1`; seeded row `tenant_info(name='customer-1')`.
- Client DB host: `mariadb.database-customer-1.svc.cluster.local`.
- Run all commands from `cilium-cluster-mesh/`.
- Every runbook step includes a verification command and expected output.
- Makefile must be GNU Make 3.81-safe (one shell command per recipe line; loops/conditionals live in `scripts/`).
- Repo layout:
  - `cilium-cluster-mesh/README.md`, `Makefile`, `.gitignore`
  - `docs/runbook.md`
  - `manifests/db/mariadb-customer-1.yaml`
  - `manifests/apps/mariadb-global-service.yaml`, `manifests/apps/mysql-client-customer-1.yaml`
  - `manifests/probe/latency-probe.yaml`
  - `scripts/install-cilium.sh`, `scripts/connect-mesh.sh`, `scripts/bench.sh`, `scripts/test-mesh.sh`
  - `results/` (gitignored)

---

### Task 1: Scaffold — runbook skeleton, dirs, .gitignore, README stub

**Files:**
- Create: `cilium-cluster-mesh/docs/runbook.md`
- Create: `cilium-cluster-mesh/.gitignore`
- Create: `cilium-cluster-mesh/README.md`
- Create: `cilium-cluster-mesh/manifests/db/.gitkeep`, `manifests/apps/.gitkeep`, `manifests/probe/.gitkeep`, `scripts/.gitkeep`

**Interfaces:**
- Consumes: nothing.
- Produces: runbook with section headers 0–13 that later tasks fill; the pinned constants used everywhere: `CILIUM_VERSION=1.16.5`, profiles `cil-apps`/`cil-db`, network `cilium-poc`.

- [ ] **Step 1: Create directories and placeholders**

```bash
cd cilium-cluster-mesh
mkdir -p docs manifests/db manifests/apps manifests/probe scripts results
touch manifests/db/.gitkeep manifests/apps/.gitkeep manifests/probe/.gitkeep scripts/.gitkeep
```

- [ ] **Step 2: Write `.gitignore`**

```gitignore
results/
*.tmp
```

- [ ] **Step 3: Write `docs/runbook.md` skeleton (section 0 filled)**

````markdown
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
````

- [ ] **Step 4: Write `README.md`**

```markdown
# Cilium Cluster Mesh POC

POC: connect an app in one Kubernetes cluster to MariaDB in another using
[Cilium Cluster Mesh](https://docs.cilium.io/en/stable/network/clustermesh/),
and measure the latency the mesh adds. Sibling to `../submarine/` (Submariner).

Run all commands from this directory.

## Quick start (Docker Desktop on macOS)

```bash
make up        # network, both clusters, Cilium, mesh, MariaDB, global svc, client
make test      # assert mesh is connected and the cross-cluster query works
make bench     # baseline vs mesh latency + delta
make teardown  # delete clusters, network
```

- Requirement: `prompt.txt`
- Design: `docs/superpowers/specs/2026-07-22-cilium-cluster-mesh-poc-design.md`
- Runbook (step-by-step): `docs/runbook.md`
```

- [ ] **Step 5: Verify skeleton**

Run: `grep -c '^## ' docs/runbook.md`
Expected: `14` (sections 0–13).

- [ ] **Step 6: Commit**

```bash
git add cilium-cluster-mesh/
git commit -m "docs: scaffold Cilium cluster-mesh POC runbook and structure"
```

---

### Task 2: Runbook sections 1–2 — docker network + both clusters (no CNI)

**Files:**
- Modify: `cilium-cluster-mesh/docs/runbook.md` (sections 1, 2)

**Interfaces:**
- Consumes: env vars from Task 1.
- Produces: two clusters reachable via `kubectl --context=cil-apps` / `cil-db`, both nodes `NotReady` (no CNI yet — expected until Task 3), on the shared `cilium-poc` network at `.10`/`.20`.

- [ ] **Step 1: Write section 1 (docker network)**

Replace `## 1. Create the docker network` with:

````markdown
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
````

- [ ] **Step 2: Write section 2 (create both clusters, no CNI)**

Replace `## 2. Create both clusters (no CNI)` with:

````markdown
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
````

- [ ] **Step 3: Execute sections 1–2 and confirm the Verify blocks**

Run the commands. Gate: both nodes exist (NotReady is expected), both node IPs on `cilium-poc`.

- [ ] **Step 4: Commit**

```bash
git add cilium-cluster-mesh/docs/runbook.md
git commit -m "docs: add docker network + no-CNI cluster creation steps"
```

---

### Task 3: Cilium install — script + runbook section 3

**Files:**
- Create: `cilium-cluster-mesh/scripts/install-cilium.sh`
- Modify: `cilium-cluster-mesh/docs/runbook.md` (section 3)

**Interfaces:**
- Consumes: two no-CNI clusters (Task 2).
- Produces: Cilium running on both clusters, nodes `Ready`, pod IPs from `10.10.0.0/16` (apps) / `10.20.0.0/16` (db). `install-cilium.sh` takes no args and reads env vars (`APPS_PROFILE`, `DB_PROFILE`, `APPS_STATIC_IP`, `DB_STATIC_IP`, `CILIUM_VERSION`) with defaults.

- [ ] **Step 1: Write `scripts/install-cilium.sh`**

```bash
#!/usr/bin/env bash
# Install Cilium via Helm on both clusters, with cluster-mesh-ready values.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"
: "${APPS_STATIC_IP:=192.168.101.10}"; : "${DB_STATIC_IP:=192.168.101.20}"
: "${CILIUM_VERSION:=1.16.5}"

helm repo add cilium https://helm.cilium.io/ >/dev/null 2>&1 || true
helm repo update >/dev/null

install_one() {
  local ctx="$1" name="$2" id="$3" pod_cidr="$4" node_ip="$5"
  echo "==> installing Cilium on $ctx (id=$id, pods=$pod_cidr)"
  helm install cilium cilium/cilium --version "$CILIUM_VERSION" \
    --namespace kube-system --kube-context "$ctx" \
    --set cluster.name="$name" --set cluster.id="$id" \
    --set operator.replicas=1 \
    --set ipam.mode=cluster-pool \
    --set ipam.operator.clusterPoolIPv4PodCIDRList="{$pod_cidr}" \
    --set clustermesh.useAPIServer=true \
    --set clustermesh.apiserver.service.type=NodePort \
    --set clustermesh.apiserver.tls.server.extraIpAddresses="{$node_ip}"
}

install_one "$APPS_PROFILE" cil-apps 1 10.10.0.0/16 "$APPS_STATIC_IP"
install_one "$DB_PROFILE"   cil-db   2 10.20.0.0/16 "$DB_STATIC_IP"

for ctx in "$APPS_PROFILE" "$DB_PROFILE"; do
  echo "==> waiting for Cilium on $ctx"
  kubectl --context="$ctx" -n kube-system rollout status ds/cilium --timeout=240s
  kubectl --context="$ctx" wait --for=condition=Ready nodes --all --timeout=180s
done
echo "==> Cilium installed on both clusters"
```

- [ ] **Step 2: Write runbook section 3**

Replace `## 3. Install Cilium (Helm)` with:

````markdown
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
````

- [ ] **Step 3: Make executable and run**

```bash
chmod +x scripts/install-cilium.sh
./scripts/install-cilium.sh
```
Gate: both nodes `Ready`; pod CIDRs match the constraints.

- [ ] **Step 4: Commit**

```bash
git add cilium-cluster-mesh/scripts/install-cilium.sh cilium-cluster-mesh/docs/runbook.md
git commit -m "feat: add Cilium Helm install script and runbook step"
```

---

### Task 4: Cluster mesh connect — script + runbook section 4

**Files:**
- Create: `cilium-cluster-mesh/scripts/connect-mesh.sh`
- Modify: `cilium-cluster-mesh/docs/runbook.md` (section 4)

**Interfaces:**
- Consumes: Cilium installed on both clusters (Task 3).
- Produces: the two clusters connected; `cilium clustermesh status` reports the peer connected. `connect-mesh.sh` reads env vars with defaults.

- [ ] **Step 1: Write `scripts/connect-mesh.sh`**

```bash
#!/usr/bin/env bash
# Enable + connect Cilium Cluster Mesh between the two clusters.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"

echo "==> enabling clustermesh on both clusters"
cilium clustermesh enable --context "$APPS_PROFILE" --service-type NodePort
cilium clustermesh enable --context "$DB_PROFILE"   --service-type NodePort
cilium clustermesh status --context "$APPS_PROFILE" --wait
cilium clustermesh status --context "$DB_PROFILE"   --wait

echo "==> connecting the two clusters"
cilium clustermesh connect --context "$APPS_PROFILE" --destination-context "$DB_PROFILE"
cilium clustermesh status --context "$APPS_PROFILE" --wait
echo "==> cluster mesh connected"
```

- [ ] **Step 2: Write runbook section 4**

Replace `## 4. Connect the cluster mesh` with:

````markdown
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
````

- [ ] **Step 3: Make executable and run**

```bash
chmod +x scripts/connect-mesh.sh
./scripts/connect-mesh.sh
```
Gate: `cilium clustermesh status` shows the peer connected/reachable. If not, follow section 12.

- [ ] **Step 4: Commit**

```bash
git add cilium-cluster-mesh/scripts/connect-mesh.sh cilium-cluster-mesh/docs/runbook.md
git commit -m "feat: add cluster mesh connect script and runbook step"
```

---

### Task 5: Workloads + global service — manifests + runbook sections 5–8

**Files:**
- Create: `cilium-cluster-mesh/manifests/db/mariadb-customer-1.yaml`
- Create: `cilium-cluster-mesh/manifests/apps/mariadb-global-service.yaml`
- Create: `cilium-cluster-mesh/manifests/apps/mysql-client-customer-1.yaml`
- Modify: `cilium-cluster-mesh/docs/runbook.md` (sections 5, 6, 7, 8)

**Interfaces:**
- Consumes: connected mesh (Task 4).
- Produces: MariaDB in `db` (namespace `database-customer-1`, Service `mariadb` global, seeded row `customer-1`); a matching global Service stub + namespace on `apps`; a `mysql-client` Deployment in `customer-apps-1` that logs the cross-cluster query result.

- [ ] **Step 1: Write `manifests/db/mariadb-customer-1.yaml`**

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: database-customer-1
---
apiVersion: v1
kind: Secret
metadata:
  name: mariadb-secret
  namespace: database-customer-1
type: Opaque
stringData:
  MYSQL_ROOT_PASSWORD: poc-secret-1
  MYSQL_DATABASE: appdb
  MYSQL_USER: appuser
  MYSQL_PASSWORD: apppass
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: mariadb-init
  namespace: database-customer-1
data:
  init.sql: |
    USE appdb;
    CREATE TABLE IF NOT EXISTS tenant_info (id INT PRIMARY KEY, name VARCHAR(64));
    INSERT INTO tenant_info (id, name) VALUES (1, 'customer-1')
      ON DUPLICATE KEY UPDATE name='customer-1';
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mariadb
  namespace: database-customer-1
spec:
  replicas: 1
  selector:
    matchLabels: { app: mariadb }
  template:
    metadata:
      labels: { app: mariadb }
    spec:
      containers:
        - name: mariadb
          image: mariadb:11
          envFrom:
            - secretRef: { name: mariadb-secret }
          ports:
            - containerPort: 3306
          volumeMounts:
            - name: data
              mountPath: /var/lib/mysql
            - name: init
              mountPath: /docker-entrypoint-initdb.d
      volumes:
        - name: data
          emptyDir: {}
        - name: init
          configMap: { name: mariadb-init }
---
apiVersion: v1
kind: Service
metadata:
  name: mariadb
  namespace: database-customer-1
  annotations:
    service.cilium.io/global: "true"
spec:
  selector: { app: mariadb }
  ports:
    - port: 3306
      targetPort: 3306
```

- [ ] **Step 2: Write `manifests/apps/mariadb-global-service.yaml`**

Namespace + a global Service with the same name/namespace/selector but no local
backends, so Cilium routes to the remote (db) endpoints:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: database-customer-1
---
apiVersion: v1
kind: Service
metadata:
  name: mariadb
  namespace: database-customer-1
  annotations:
    service.cilium.io/global: "true"
spec:
  selector: { app: mariadb }
  ports:
    - port: 3306
      targetPort: 3306
```

- [ ] **Step 3: Write `manifests/apps/mysql-client-customer-1.yaml`**

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: customer-apps-1
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mysql-client
  namespace: customer-apps-1
spec:
  replicas: 1
  selector:
    matchLabels: { app: mysql-client }
  template:
    metadata:
      labels: { app: mysql-client }
    spec:
      containers:
        - name: mysql-client
          image: mariadb:11
          env:
            - name: DB_HOST
              value: mariadb.database-customer-1.svc.cluster.local
          command: ["/bin/sh", "-c"]
          args:
            - |
              while true; do
                echo "[$(date)] querying $DB_HOST";
                mariadb -h "$DB_HOST" -uappuser -papppass appdb \
                  -e "SELECT name FROM tenant_info;" \
                  && echo "OK" || echo "FAIL";
                sleep 10;
              done
```

- [ ] **Step 4: Write runbook section 5 (deploy MariaDB on db)**

Replace `## 5. Deploy MariaDB (db) as a global service` with:

````markdown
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
````

- [ ] **Step 5: Write runbook section 6 (make reachable from apps)**

Replace `## 6. Make the service reachable from apps` with:

````markdown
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
````

- [ ] **Step 6: Write runbook section 7 (deploy client)**

Replace `## 7. Deploy the mysql-client app` with:

````markdown
## 7. Deploy the mysql-client app

```bash
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-1.yaml
kubectl --context=$APPS_PROFILE -n customer-apps-1 rollout status deploy/mysql-client --timeout=180s
```
**Verify:** the deployment reports `successfully rolled out`.
````

- [ ] **Step 7: Write runbook section 8 (verify cross-cluster query)**

Replace `## 8. Verify cross-cluster query` with:

````markdown
## 8. Verify cross-cluster query

```bash
kubectl --context=$APPS_PROFILE -n customer-apps-1 logs deploy/mysql-client --tail=6
```
**Verify:** logs show `customer-1` and `OK`. This proves the app in the apps
cluster reached MariaDB in the db cluster across the Cilium mesh via the global
service. If it shows `FAIL` / name resolution errors, see section 12.
````

- [ ] **Step 8: Apply and verify against the live clusters**

Run sections 5–8 commands. Gate: client logs show `customer-1` + `OK`.

- [ ] **Step 9: Commit**

```bash
git add cilium-cluster-mesh/manifests/ cilium-cluster-mesh/docs/runbook.md
git commit -m "feat: add MariaDB global service, apps stub, client, and verify steps"
```

---

### Task 6: Latency benchmark — probe manifest + bench script + runbook section 9–10

**Files:**
- Create: `cilium-cluster-mesh/manifests/probe/latency-probe.yaml`
- Create: `cilium-cluster-mesh/scripts/bench.sh`
- Modify: `cilium-cluster-mesh/docs/runbook.md` (sections 9, 10)

**Interfaces:**
- Consumes: working mesh + MariaDB (Task 5).
- Produces: a probe Deployment in `db` (namespace `database-customer-1`, `probe-baseline`) and one in `apps` (namespace `customer-apps-1`, `probe-mesh`), each mounting a `probe.sh` from a ConfigMap. `bench.sh` execs `probe.sh <host>` in both and prints results + delta to stdout and `results/`.

- [ ] **Step 1: Write `manifests/probe/latency-probe.yaml`**

`probe.sh` measures TCP-connect and MariaDB query round-trip over N iterations
and prints `min/avg/p95/max` in ms (awk only; no `bc`). Two Deployments mount it.

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: latency-probe
  namespace: default
data:
  probe.sh: |
    #!/usr/bin/env bash
    HOST="$1"; N="${2:-50}"
    tcp=$(mktemp); q=$(mktemp)
    mariadb -h "$HOST" -uappuser -papppass appdb -N -e "SELECT 1" >/dev/null 2>&1 || true
    for i in $(seq 1 "$N"); do
      s=$(date +%s%N); (exec 3<>/dev/tcp/"$HOST"/3306) 2>/dev/null && exec 3>&-; e=$(date +%s%N)
      awk -v s="$s" -v e="$e" 'BEGIN{printf "%.3f\n",(e-s)/1000000}' >> "$tcp"
      s=$(date +%s%N); mariadb -h "$HOST" -uappuser -papppass appdb -N -e "SELECT 1" >/dev/null 2>&1; e=$(date +%s%N)
      awk -v s="$s" -v e="$e" 'BEGIN{printf "%.3f\n",(e-s)/1000000}' >> "$q"
    done
    stats(){ sort -n "$1" | awk '{a[NR]=$1;s+=$1} END{printf "  min=%.3f avg=%.3f p95=%.3f max=%.3f ms (n=%d)\n",a[1],s/NR,a[int(NR*0.95)?int(NR*0.95):1],a[NR],NR}'; }
    echo "TCP-connect:"; stats "$tcp"
    echo "DB query:";    stats "$q"
```

Append the two Deployments to the same file (both mount the ConfigMap at
`/probe`, sleep forever, use the `mariadb:11` image):

```yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: probe-baseline
  namespace: database-customer-1
spec:
  replicas: 1
  selector:
    matchLabels: { app: probe-baseline }
  template:
    metadata:
      labels: { app: probe-baseline }
    spec:
      containers:
        - name: probe
          image: mariadb:11
          command: ["sleep", "infinity"]
          volumeMounts:
            - name: probe
              mountPath: /probe
      volumes:
        - name: probe
          configMap: { name: latency-probe }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: probe-mesh
  namespace: customer-apps-1
spec:
  replicas: 1
  selector:
    matchLabels: { app: probe-mesh }
  template:
    metadata:
      labels: { app: probe-mesh }
    spec:
      containers:
        - name: probe
          image: mariadb:11
          command: ["sleep", "infinity"]
          volumeMounts:
            - name: probe
              mountPath: /probe
      volumes:
        - name: probe
          configMap: { name: latency-probe }
```

> Note: the ConfigMap is in `default`, but a ConfigMap must exist in the same
> namespace as the pod that mounts it. In Step 2 apply the ConfigMap into BOTH
> `database-customer-1` (db cluster) and `customer-apps-1` (apps cluster); the
> manifest's `default` metadata is overridden by `-n` on apply.

- [ ] **Step 2: Write `scripts/bench.sh`**

```bash
#!/usr/bin/env bash
# Run the latency probe in both placements (baseline in db, mesh in apps) and
# print results side-by-side. Assumes `make up` completed.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"
N="${1:-50}"
HOST=mariadb.database-customer-1.svc.cluster.local
mkdir -p results

# Ensure the ConfigMap exists in each pod's namespace, then the probe pods.
kubectl --context=$DB_PROFILE   -n database-customer-1 apply -f manifests/probe/latency-probe.yaml
kubectl --context=$APPS_PROFILE -n customer-apps-1    apply -f manifests/probe/latency-probe.yaml
kubectl --context=$DB_PROFILE   -n database-customer-1 rollout status deploy/probe-baseline --timeout=120s
kubectl --context=$APPS_PROFILE -n customer-apps-1    rollout status deploy/probe-mesh --timeout=120s

echo "=== BASELINE (db cluster, co-located, n=$N) ===" | tee results/latency-baseline.txt
kubectl --context=$DB_PROFILE -n database-customer-1 exec deploy/probe-baseline -- \
  bash /probe/probe.sh "$HOST" "$N" | tee -a results/latency-baseline.txt

echo "=== MESH (apps cluster, across mesh, n=$N) ===" | tee results/latency-mesh.txt
kubectl --context=$APPS_PROFILE -n customer-apps-1 exec deploy/probe-mesh -- \
  bash /probe/probe.sh "$HOST" "$N" | tee -a results/latency-mesh.txt

echo ""
echo "=== SUMMARY ==="
echo "baseline: $(grep -A1 'DB query' results/latency-baseline.txt | tail -1)"
echo "mesh:     $(grep -A1 'DB query' results/latency-mesh.txt | tail -1)"
echo "(delta = mesh avg - baseline avg; the latency the mesh adds)"
```

- [ ] **Step 3: Write runbook sections 9 and 10**

Replace `## 9. Latency benchmark (baseline vs mesh)` with:

````markdown
## 9. Latency benchmark (baseline vs mesh)

Runs the same probe in two places: co-located in the db cluster (baseline) and
across the mesh from the apps cluster.

```bash
./scripts/bench.sh 50
```
**Verify:** both runs print `TCP-connect` and `DB query` stats; the SUMMARY
shows baseline and mesh `DB query` lines. Results saved under `results/`.
````

Replace `## 10. Interpreting results` with:

````markdown
## 10. Interpreting results

- **Baseline** = pod → local ClusterIP → local MariaDB (no mesh).
- **Mesh** = pod → global service → remote cluster → MariaDB.
- The **delta** (mesh avg − baseline avg) is the latency the Cilium mesh adds:
  the extra network hop between the two minikube containers plus mesh dataplane
  overhead.
- This is indicative, not a rigorous benchmark: a warm-up query is discarded and
  p95 is reported alongside avg, but numbers vary with host load. Re-run a few
  times.
````

- [ ] **Step 4: Make executable and run**

```bash
chmod +x scripts/bench.sh
./scripts/bench.sh 50
```
Gate: SUMMARY prints baseline and mesh DB-query stats; `results/` files written.

- [ ] **Step 5: Commit**

```bash
git add cilium-cluster-mesh/manifests/probe/ cilium-cluster-mesh/scripts/bench.sh cilium-cluster-mesh/docs/runbook.md
git commit -m "feat: add latency probe, bench script, and benchmark runbook steps"
```

---

### Task 7: Makefile + test script + runbook sections 11–13

**Files:**
- Create: `cilium-cluster-mesh/Makefile`
- Create: `cilium-cluster-mesh/scripts/test-mesh.sh`
- Modify: `cilium-cluster-mesh/docs/runbook.md` (sections 11, 12, 13)

**Interfaces:**
- Consumes: everything above.
- Produces: `make up/test/bench/teardown`; `test-mesh.sh` asserts mesh + query; documented troubleshooting and teardown.

- [ ] **Step 1: Write `scripts/test-mesh.sh`**

```bash
#!/usr/bin/env bash
# Assert the Cilium mesh is connected and the cross-cluster query works.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"

echo "==> [test] cluster mesh status"
if cilium clustermesh status --context "$APPS_PROFILE" 2>/dev/null | grep -qiE 'connected|reachable'; then
  echo "    mesh: connected"
else
  echo "    FAIL: mesh not connected"; exit 1
fi

echo "==> [test] cross-cluster query"
out=$(kubectl --context="$APPS_PROFILE" -n customer-apps-1 exec deploy/mysql-client -- \
  mariadb -h mariadb.database-customer-1.svc.cluster.local \
  -uappuser -papppass appdb -N -e "SELECT name FROM tenant_info;" 2>/dev/null | tr -d '[:space:]')
if [ "$out" = "customer-1" ]; then
  echo "    customer-apps-1 -> $out  OK"
else
  echo "    FAIL: got '$out' (expected customer-1)"; exit 1
fi
echo "==> ALL TESTS PASSED"
```

- [ ] **Step 2: Write `Makefile`** (GNU Make 3.81-safe: one shell command per recipe line; logic in scripts)

```makefile
SHELL := /usr/bin/env bash

CILIUM_VERSION ?= 1.16.5
APPS_PROFILE   ?= cil-apps
DB_PROFILE     ?= cil-db
DOCKER_NET     ?= cilium-poc
NET_SUBNET     ?= 192.168.101.0/24
NET_GATEWAY    ?= 192.168.101.1
APPS_STATIC_IP ?= 192.168.101.10
DB_STATIC_IP   ?= 192.168.101.20

export CILIUM_VERSION APPS_PROFILE DB_PROFILE DOCKER_NET NET_SUBNET NET_GATEWAY APPS_STATIC_IP DB_STATIC_IP

K_APPS := kubectl --context=$(APPS_PROFILE)
K_DB   := kubectl --context=$(DB_PROFILE)

.PHONY: help up network clusters cilium mesh workloads test bench status teardown

help:
	@echo "Cilium POC targets:"
	@echo "  make up        network, clusters, Cilium, mesh, MariaDB, global svc, client"
	@echo "  make test      assert mesh connected + cross-cluster query"
	@echo "  make bench     baseline vs mesh latency + delta"
	@echo "  make teardown  delete clusters and network"

up: network clusters cilium mesh workloads
	@echo ""
	@echo "==> POC is up. Run 'make test' then 'make bench'."

network:
	docker network inspect $(DOCKER_NET) >/dev/null 2>&1 || docker network create $(DOCKER_NET) --subnet=$(NET_SUBNET) --gateway=$(NET_GATEWAY)

clusters:
	minikube start -p $(APPS_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(APPS_STATIC_IP) --cni=false --service-cluster-ip-range=10.110.0.0/16
	minikube start -p $(DB_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(DB_STATIC_IP) --cni=false --service-cluster-ip-range=10.120.0.0/16

cilium:
	./scripts/install-cilium.sh

mesh:
	./scripts/connect-mesh.sh

workloads:
	$(K_DB) apply -f manifests/db/mariadb-customer-1.yaml
	$(K_DB) -n database-customer-1 rollout status deploy/mariadb --timeout=180s
	$(K_APPS) apply -f manifests/apps/mariadb-global-service.yaml
	$(K_APPS) apply -f manifests/apps/mysql-client-customer-1.yaml
	$(K_APPS) -n customer-apps-1 rollout status deploy/mysql-client --timeout=180s

test:
	@./scripts/test-mesh.sh

bench:
	@./scripts/bench.sh 50

status:
	-cilium clustermesh status --context=$(APPS_PROFILE)
	-$(K_APPS) -n customer-apps-1 logs deploy/mysql-client --tail=4

teardown:
	-minikube delete -p $(APPS_PROFILE)
	-minikube delete -p $(DB_PROFILE)
	-docker network rm $(DOCKER_NET)
	@echo "==> teardown complete"
```

- [ ] **Step 3: Write runbook section 11 (Makefile shortcuts)**

Replace `## 11. Makefile shortcuts` with:

````markdown
## 11. Makefile shortcuts

Instead of running sections 1–9 by hand:

```bash
make up        # network -> clusters -> cilium -> mesh -> workloads
make test      # assert mesh connected + cross-cluster query returns customer-1
make bench     # baseline vs mesh latency + delta
make teardown  # delete both clusters and the docker network
```
`make help` lists targets. Sub-targets: `network clusters cilium mesh workloads`.
````

- [ ] **Step 4: Write runbook section 12 (Troubleshooting)**

Replace `## 12. Troubleshooting` with:

````markdown
## 12. Troubleshooting

**Nodes stay `NotReady` after section 2:** expected — there is no CNI until
Cilium is installed (section 3).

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
````

- [ ] **Step 5: Write runbook section 13 (Teardown)**

Replace `## 13. Teardown` with:

````markdown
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
````

- [ ] **Step 6: Make executable, verify Makefile parses, run test/bench**

```bash
chmod +x scripts/test-mesh.sh
make help
make test
make bench
```
Gate: `make test` prints `ALL TESTS PASSED`; `make bench` prints the SUMMARY.

- [ ] **Step 7: Verify runbook completeness**

Run: `grep -cE '^## [0-9]+\. ' docs/runbook.md`
Expected: `14`.

- [ ] **Step 8: Commit**

```bash
git add cilium-cluster-mesh/Makefile cilium-cluster-mesh/scripts/test-mesh.sh cilium-cluster-mesh/docs/runbook.md
git commit -m "feat: add Makefile (up/test/bench/teardown), test script, troubleshooting, teardown"
```

---

## Self-Review Notes

- **Spec coverage:** environment/isolation (Task 2, constraints), Cilium Helm install with cluster id/name/IPAM/clustermesh values + kept kube-proxy (Task 3), cluster mesh connect via CLI with node-IP addressing (Task 4), global-service reachability + namespaces on both clusters (Task 5), MariaDB seeded tenant + mysql-client proof (Task 5), latency baseline-vs-mesh probe + bench + delta (Task 6), runbook + Makefile + scripts deliverable (Tasks 1,6,7), verification checkpoints (every task), troubleshooting incl. the macOS in-network-CLI fallback + teardown (Task 7). All spec sections mapped.
- **Placeholder scan:** all manifests, scripts, Makefile, and commands are complete; no TBD/TODO. The macOS in-network-CLI fallback is a documented branch with a concrete pattern reference, not a gap.
- **Type/name consistency:** profiles `cil-apps`/`cil-db`, network `cilium-poc`, IPs `.10`/`.20`, namespaces `database-customer-1`/`customer-apps-1`, Service `mariadb` (global), DB `appdb`/`appuser`/`apppass`, host `mariadb.database-customer-1.svc.cluster.local`, probe deployments `probe-baseline`/`probe-mesh`, and Cilium `1.16.5` are consistent across all tasks, scripts, and the Makefile.
