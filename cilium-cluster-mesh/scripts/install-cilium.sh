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
  helm upgrade --install cilium cilium/cilium --version "$CILIUM_VERSION" \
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
