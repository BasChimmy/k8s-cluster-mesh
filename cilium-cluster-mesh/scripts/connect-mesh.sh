#!/usr/bin/env bash
# Connect Cilium Cluster Mesh between the two clusters.
#
# We do NOT run `cilium clustermesh enable` here: the Helm install already sets
# clustermesh.useAPIServer=true + NodePort, so the clustermesh-apiserver is
# already deployed. Running the CLI `enable` on top re-triggers a Helm upgrade
# whose cert-gen hook can time out ("post-upgrade hooks failed ... Job in
# progress"). We just wait for the apiserver to be ready, then connect.
#
# Because install-cilium.sh gives both clusters a SHARED Cilium CA, `connect`
# succeeds without --allow-mismatching-ca.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"

echo "==> waiting for clustermesh-apiserver on both clusters"
kubectl --context="$APPS_PROFILE" -n kube-system rollout status deploy/clustermesh-apiserver --timeout=240s
kubectl --context="$DB_PROFILE"   -n kube-system rollout status deploy/clustermesh-apiserver --timeout=240s

echo "==> connecting the two clusters"
cilium clustermesh connect --context "$APPS_PROFILE" --destination-context "$DB_PROFILE"

echo "==> waiting for the mesh to become connected"
cilium clustermesh status --context "$APPS_PROFILE" --wait
echo "==> cluster mesh connected"
