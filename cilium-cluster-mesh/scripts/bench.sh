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
