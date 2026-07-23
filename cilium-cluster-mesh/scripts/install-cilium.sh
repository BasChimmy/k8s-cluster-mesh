#!/usr/bin/env bash
# Install Cilium via Helm on both clusters, with cluster-mesh-ready values.
#
# IMPORTANT: Cilium Cluster Mesh requires ALL clusters to share the SAME Cilium
# CA. We install cil-apps first, extract its generated cilium-ca, and install
# cil-db with that same CA. Without this, `cilium clustermesh connect` fails with
# "Cilium CA certificates do not match" (and --allow-mismatching-ca does NOT work
# with KVStoreMesh, the default in Cilium 1.16+).
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"
: "${APPS_STATIC_IP:=192.168.101.10}"; : "${DB_STATIC_IP:=192.168.101.20}"
: "${CILIUM_VERSION:=1.16.5}"

helm repo add cilium https://helm.cilium.io/ >/dev/null 2>&1 || true
helm repo update >/dev/null

# install_one <ctx> <name> <id> <pod_cidr> <node_ip> [ca_crt_b64 ca_key_b64]
install_one() {
  local ctx="$1" name="$2" id="$3" pod_cidr="$4" node_ip="$5" ca_crt="${6:-}" ca_key="${7:-}"
  echo "==> installing Cilium on $ctx (id=$id, pods=$pod_cidr)"
  local ca_args=()
  if [ -n "$ca_crt" ]; then
    ca_args=(--set-string "tls.ca.cert=$ca_crt" --set-string "tls.ca.key=$ca_key")
  fi
  helm upgrade --install cilium cilium/cilium --version "$CILIUM_VERSION" \
    --namespace kube-system --kube-context "$ctx" \
    --set cluster.name="$name" --set cluster.id="$id" \
    --set operator.replicas=1 \
    --set ipam.mode=cluster-pool \
    --set ipam.operator.clusterPoolIPv4PodCIDRList="{$pod_cidr}" \
    --set clustermesh.useAPIServer=true \
    --set clustermesh.apiserver.service.type=NodePort \
    --set clustermesh.apiserver.tls.server.extraIpAddresses="{$node_ip}" \
    ${ca_args[@]+"${ca_args[@]}"}
}

# 1) Install cil-apps and wait for its Cilium CA to be generated.
install_one "$APPS_PROFILE" cil-apps 1 10.10.0.0/16 "$APPS_STATIC_IP"
echo "==> waiting for cilium-ca on $APPS_PROFILE"
for i in $(seq 1 30); do
  kubectl --context="$APPS_PROFILE" -n kube-system get secret cilium-ca >/dev/null 2>&1 && break
  sleep 2
done
CA_CRT=$(kubectl --context="$APPS_PROFILE" -n kube-system get secret cilium-ca -o jsonpath='{.data.ca\.crt}')
CA_KEY=$(kubectl --context="$APPS_PROFILE" -n kube-system get secret cilium-ca -o jsonpath='{.data.ca\.key}')
[ -n "$CA_CRT" ] && [ -n "$CA_KEY" ] || { echo "ERROR: could not read cilium-ca from $APPS_PROFILE"; exit 1; }

# 2) Install cil-db with the SAME CA (shared CA — required for cluster mesh).
install_one "$DB_PROFILE" cil-db 2 10.20.0.0/16 "$DB_STATIC_IP" "$CA_CRT" "$CA_KEY"

# 3) Wait for Cilium ready on both.
for ctx in "$APPS_PROFILE" "$DB_PROFILE"; do
  echo "==> waiting for Cilium on $ctx"
  kubectl --context="$ctx" -n kube-system rollout status ds/cilium --timeout=240s
  kubectl --context="$ctx" wait --for=condition=Ready nodes --all --timeout=180s
done

# 4) Restart coredns so it drops any pre-Cilium (podman-bridge) IP and gets a
#    proper Cilium pod IP — otherwise cluster DNS sits off the Cilium datapath.
for ctx in "$APPS_PROFILE" "$DB_PROFILE"; do
  echo "==> restarting coredns on $ctx"
  kubectl --context="$ctx" -n kube-system rollout restart deploy/coredns
  kubectl --context="$ctx" -n kube-system rollout status deploy/coredns --timeout=120s
done
echo "==> Cilium installed on both clusters (shared CA)"
