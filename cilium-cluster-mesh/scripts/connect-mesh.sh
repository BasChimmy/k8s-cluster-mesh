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
