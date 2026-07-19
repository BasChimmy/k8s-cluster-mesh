# Submariner Cluster-Mesh POC Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a reproducible POC proving that mysql-client apps in one minikube cluster can query MariaDB in a second minikube cluster, connected via Submariner.

**Architecture:** Two minikube profiles (docker driver) with non-overlapping CIDRs on a shared docker network, joined into one Submariner ClusterSet (broker co-located on the `db` cluster). MariaDB Services in the `db` cluster are exported via Lighthouse and reached from the `apps` cluster over `*.clusterset.local` DNS. Deliverable is a step-by-step Markdown runbook plus the k8s manifests it references.

**Tech Stack:** minikube (docker driver), kubectl, Calico CNI, Submariner + `subctl`, MariaDB, plain k8s manifests, Markdown.

## Global Constraints

- Platform: macOS, minikube docker driver.
- Pod/Service CIDRs are **non-overlapping** and fixed:
  - apps cluster: Pod `10.10.0.0/16`, Service `10.110.0.0/16`
  - db cluster: Pod `10.20.0.0/16`, Service `10.120.0.0/16`
- Both minikube profiles share one docker network named `submariner-poc`.
- Profile names: `apps` and `db`. Broker deployed on `db`.
- CNI: Calico (must honor the configured pod CIDR).
- Cable driver: Submariner default (libreswan/IPsec).
- No Globalnet (CIDRs are non-overlapping).
- Tenant mapping (1:1): `customer-apps-1`→`database-customer-1`, `customer-apps-2`→`database-customer-2`.
- No persistence: MariaDB uses `emptyDir`.
- Pin a single Submariner version across both joins (see Task 1); do not mix versions.
- Every runbook step must include a verification command and its expected output.
- Repo layout:
  - `docs/runbook.md`
  - `manifests/db/mariadb-customer-1.yaml`, `manifests/db/mariadb-customer-2.yaml`
  - `manifests/apps/mysql-client-customer-1.yaml`, `manifests/apps/mysql-client-customer-2.yaml`
  - `manifests/submariner/service-exports.yaml`

---

### Task 1: Prerequisites & runbook scaffold

**Files:**
- Create: `docs/runbook.md`
- Create: `manifests/db/.gitkeep`, `manifests/apps/.gitkeep`, `manifests/submariner/.gitkeep`

**Interfaces:**
- Consumes: nothing.
- Produces: the runbook skeleton with numbered section headers (0–13) that later tasks fill in; the pinned tool versions used by every later `subctl`/`minikube` command:
  - `SUBMARINER_VERSION=0.17.0`
  - `MINIKUBE`/`kubectl` any recent stable.

- [ ] **Step 1: Create the manifests directory placeholders**

```bash
mkdir -p manifests/db manifests/apps manifests/submariner
touch manifests/db/.gitkeep manifests/apps/.gitkeep manifests/submariner/.gitkeep
```

- [ ] **Step 2: Write `docs/runbook.md` section 0 (Prerequisites) and the skeleton**

Write the file with this content:

````markdown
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
````

- [ ] **Step 3: Verify the file exists and renders the headers**

Run: `grep -c '^## ' docs/runbook.md`
Expected: `14` (sections 0 through 13).

- [ ] **Step 4: Commit**

```bash
git add docs/runbook.md manifests/
git commit -m "docs: scaffold Submariner POC runbook and manifest dirs"
```

---

### Task 2: Cluster creation runbook sections (1–3)

**Files:**
- Modify: `docs/runbook.md` (sections 1, 2, 3)

**Interfaces:**
- Consumes: env vars from Task 1 (`APPS_PROFILE`, `DB_PROFILE`, `DOCKER_NET`).
- Produces: two running clusters reachable via `kubectl --context=apps` and
  `kubectl --context=db`; a shared docker network `submariner-poc`.

- [ ] **Step 1: Write section 1 (CIDR / network plan) into `docs/runbook.md`**

Replace the `## 1. CIDR / network plan` line with:

````markdown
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
````

- [ ] **Step 2: Write section 2 (Create the apps cluster)**

Replace the `## 2. Create the apps cluster` line with:

````markdown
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
````

- [ ] **Step 3: Write section 3 (Create the db cluster)**

Replace the `## 3. Create the db cluster` line with:

````markdown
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
````

- [ ] **Step 4: Execute the runbook sections to confirm they work end-to-end**

Run the commands from sections 1–3. Confirm each **Verify** block passes.
(If minikube ignores the pod CIDR flag, note the actual applied CIDR and update
the table + Task 6/7 join commands to match before continuing.)

- [ ] **Step 5: Commit**

```bash
git add docs/runbook.md
git commit -m "docs: add cluster creation steps (CIDR, apps, db)"
```

---

### Task 3: MariaDB manifests + runbook section 4

**Files:**
- Create: `manifests/db/mariadb-customer-1.yaml`
- Create: `manifests/db/mariadb-customer-2.yaml`
- Modify: `docs/runbook.md` (section 4)

**Interfaces:**
- Consumes: running `db` cluster (Task 2).
- Produces: a `Service` named `mariadb` in each of `database-customer-1` and
  `database-customer-2` (port `3306`), backed by a MariaDB pod seeded with
  database `appdb`, table `tenant_info(id INT, name VARCHAR)`, one row naming the
  tenant. Root password `poc-secret-1` / `poc-secret-2` respectively; app user
  `appuser` / password `apppass`.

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
spec:
  selector: { app: mariadb }
  ports:
    - port: 3306
      targetPort: 3306
```

- [ ] **Step 2: Write `manifests/db/mariadb-customer-2.yaml`**

Identical structure, with every `customer-1`→`customer-2`, `database-customer-1`
→`database-customer-2`, `poc-secret-1`→`poc-secret-2`, row value `'customer-2'`,
and `id` value `2`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: database-customer-2
---
apiVersion: v1
kind: Secret
metadata:
  name: mariadb-secret
  namespace: database-customer-2
type: Opaque
stringData:
  MYSQL_ROOT_PASSWORD: poc-secret-2
  MYSQL_DATABASE: appdb
  MYSQL_USER: appuser
  MYSQL_PASSWORD: apppass
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: mariadb-init
  namespace: database-customer-2
data:
  init.sql: |
    USE appdb;
    CREATE TABLE IF NOT EXISTS tenant_info (id INT PRIMARY KEY, name VARCHAR(64));
    INSERT INTO tenant_info (id, name) VALUES (2, 'customer-2') 
      ON DUPLICATE KEY UPDATE name='customer-2';
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mariadb
  namespace: database-customer-2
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
  namespace: database-customer-2
spec:
  selector: { app: mariadb }
  ports:
    - port: 3306
      targetPort: 3306
```

- [ ] **Step 3: Write section 4 (Deploy MariaDB) into `docs/runbook.md`**

Replace the `## 4. Deploy MariaDB (both tenants)` line with:

````markdown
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
````

- [ ] **Step 4: Apply and verify against the running db cluster**

Run the section 4 commands. Confirm both **Verify** queries return the correct
tenant name.

- [ ] **Step 5: Commit**

```bash
git add manifests/db/ docs/runbook.md
git commit -m "feat: add MariaDB manifests and deploy step for both tenants"
```

---

### Task 4: Broker deploy + cluster joins (runbook sections 5–8)

**Files:**
- Modify: `docs/runbook.md` (sections 5, 6, 7, 8)

**Interfaces:**
- Consumes: both running clusters (Task 2), `subctl` (Task 1).
- Produces: `broker-info.subm` credentials file in repo root (gitignored);
  both clusters joined with cluster IDs `apps` and `db`; an established gateway
  connection reported by `subctl show connections`.

- [ ] **Step 1: Add `broker-info.subm` to `.gitignore`**

```bash
echo "broker-info.subm" >> .gitignore
```

- [ ] **Step 2: Write section 5 (Deploy the broker) into `docs/runbook.md`**

Replace the `## 5. Deploy the Submariner broker (db cluster)` line with:

````markdown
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
the repo root.
````

- [ ] **Step 3: Write section 6 (Join the db cluster)**

Replace the `## 6. Join the db cluster` line with:

````markdown
## 6. Join the db cluster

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
````

- [ ] **Step 4: Write section 7 (Join the apps cluster)**

Replace the `## 7. Join the apps cluster` line with:

````markdown
## 7. Join the apps cluster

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
````

- [ ] **Step 5: Write section 8 (Verify the mesh)**

Replace the `## 8. Verify the mesh` line with:

````markdown
## 8. Verify the mesh

```bash
subctl show all --context=$APPS_PROFILE
subctl show connections --context=$APPS_PROFILE
```

**Verify:** `subctl show connections` lists the `db` cluster endpoint with
status `connected`. Optionally run `subctl verify --context=$APPS_PROFILE \
--tocontext=$DB_PROFILE --only connectivity --verbose` and confirm it passes.
````

- [ ] **Step 6: Execute sections 5–8 and confirm the tunnel is connected**

Run the commands. The gate for this task: `subctl show connections` reports
`connected` between `apps` and `db`. If it shows `error`/`connecting`, follow
section 12 (troubleshooting) before proceeding.

- [ ] **Step 7: Commit**

```bash
git add docs/runbook.md .gitignore
git commit -m "docs: add broker deploy, cluster joins, and mesh verification"
```

---

### Task 5: Service export + mysql-client apps + verification (sections 9–11)

**Files:**
- Create: `manifests/submariner/service-exports.yaml`
- Create: `manifests/apps/mysql-client-customer-1.yaml`
- Create: `manifests/apps/mysql-client-customer-2.yaml`
- Modify: `docs/runbook.md` (sections 9, 10, 11)

**Interfaces:**
- Consumes: connected mesh (Task 4); MariaDB Services named `mariadb` in each
  db namespace (Task 3).
- Produces: `ServiceExport` for each MariaDB Service, making them resolvable as
  `mariadb.database-customer-N.svc.clusterset.local`; a `mysql-client`
  Deployment in each `customer-apps-N` namespace looping a SELECT and logging it.

- [ ] **Step 1: Write `manifests/submariner/service-exports.yaml`**

```yaml
apiVersion: multicluster.x-k8s.io/v1alpha1
kind: ServiceExport
metadata:
  name: mariadb
  namespace: database-customer-1
---
apiVersion: multicluster.x-k8s.io/v1alpha1
kind: ServiceExport
metadata:
  name: mariadb
  namespace: database-customer-2
```

- [ ] **Step 2: Write section 9 (Export the MariaDB services)**

Replace the `## 9. Export the MariaDB services` line with:

````markdown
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
````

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
              value: mariadb.database-customer-1.svc.clusterset.local
          command: ["/bin/sh", "-c"]
          args:
            - |
              while true; do
                echo "[$(date)] querying $DB_HOST";
                mysql -h "$DB_HOST" -uappuser -papppass appdb \
                  -e "SELECT name FROM tenant_info;" \
                  && echo "OK" || echo "FAIL";
                sleep 10;
              done
```

- [ ] **Step 4: Write `manifests/apps/mysql-client-customer-2.yaml`**

Identical with `customer-apps-1`→`customer-apps-2` and the host pointing at
`database-customer-2`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: customer-apps-2
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mysql-client
  namespace: customer-apps-2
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
              value: mariadb.database-customer-2.svc.clusterset.local
          command: ["/bin/sh", "-c"]
          args:
            - |
              while true; do
                echo "[$(date)] querying $DB_HOST";
                mysql -h "$DB_HOST" -uappuser -papppass appdb \
                  -e "SELECT name FROM tenant_info;" \
                  && echo "OK" || echo "FAIL";
                sleep 10;
              done
```

- [ ] **Step 5: Write section 10 (Deploy the mysql-client apps)**

Replace the `## 10. Deploy the mysql-client apps` line with:

````markdown
## 10. Deploy the mysql-client apps

```bash
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-1.yaml
kubectl --context=$APPS_PROFILE apply -f manifests/apps/mysql-client-customer-2.yaml
kubectl --context=$APPS_PROFILE -n customer-apps-1 rollout status deploy/mysql-client
kubectl --context=$APPS_PROFILE -n customer-apps-2 rollout status deploy/mysql-client
```

**Verify:** both deployments report `successfully rolled out`.
````

- [ ] **Step 6: Write section 11 (Verify cross-cluster queries)**

Replace the `## 11. Verify cross-cluster queries` line with:

````markdown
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
````

- [ ] **Step 7: Execute sections 9–11 and confirm the cross-cluster query works**

Run the commands. Task gate: both clients log the correct tenant name + `OK`.
If DNS fails to resolve `*.clusterset.local`, follow section 12.

- [ ] **Step 8: Commit**

```bash
git add manifests/submariner/ manifests/apps/ docs/runbook.md
git commit -m "feat: add service exports, mysql-client apps, and connectivity verification"
```

---

### Task 6: Troubleshooting + teardown + top-level README (sections 12–13)

**Files:**
- Modify: `docs/runbook.md` (sections 12, 13)
- Modify: `README.md`

**Interfaces:**
- Consumes: everything above.
- Produces: documented failure remedies and a clean teardown; a README that
  points to the runbook.

- [ ] **Step 1: Write section 12 (Troubleshooting) into `docs/runbook.md`**

Replace the `## 12. Troubleshooting` line with:

````markdown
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
````

- [ ] **Step 2: Write section 13 (Teardown)**

Replace the `## 13. Teardown` line with:

````markdown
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
````

- [ ] **Step 3: Update `README.md`**

```markdown
# k8s-cluster-mesh

POC: connect applications in one Kubernetes cluster to a MariaDB database in a
second cluster using [Submariner](https://submariner.io/).

- Design: `docs/superpowers/specs/2026-07-19-submariner-cluster-mesh-poc-design.md`
- **Runbook (start here): `docs/runbook.md`**

Two minikube clusters (`apps`, `db`) joined into one Submariner ClusterSet.
mysql-client apps in `customer-apps-{1,2}` query MariaDB in
`database-customer-{1,2}` across the mesh.
```

- [ ] **Step 4: Verify the runbook is complete (no unfilled headers)**

Run: `grep -nE '^## [0-9]+\. ' docs/runbook.md | wc -l` and
`grep -c 'Verify' docs/runbook.md`
Expected: 14 section headers; at least one `Verify` block per operational section.

- [ ] **Step 5: Commit**

```bash
git add docs/runbook.md README.md
git commit -m "docs: add troubleshooting, teardown, and README pointer"
```

---

## Self-Review Notes

- **Spec coverage:** topology (Tasks 2–5), non-overlapping CIDRs + shared docker
  network (Tasks 1–2, 4), broker on db (Task 4), Lighthouse export + clusterset
  DNS (Task 5), MariaDB with seeded demo data (Task 3), looping mysql-client
  proof via logs (Task 5), verification checkpoints (every task), troubleshooting
  + teardown (Task 6), repo layout (Task 1 + per-task file creation). All spec
  sections mapped.
- **Placeholder scan:** all manifests and commands are complete; no TBD/TODO.
  The one conditional ("if minikube ignores the pod CIDR flag") is a documented
  runbook branch with a concrete remedy, not a plan gap.
- **Type/name consistency:** Service name `mariadb`, namespaces, secret keys,
  DB `appdb`, table `tenant_info`, user `appuser`/`apppass`, and the
  `*.clusterset.local` host names are consistent across Tasks 3, 5, and 6.
