#!/usr/bin/env bash
# Deploy the Submariner broker and join both clusters — Docker Desktop on macOS.
#
# WHY THIS SCRIPT EXISTS (macOS / Docker Desktop constraints):
#   1. subctl run from the macOS host cannot verify minikube's API-server cert
#      (3-year validity > Apple's 825-day limit → "certificate is not standards
#      compliant").
#   2. The macOS host cannot route to docker container IPs, but the in-cluster
#      Submariner operators cannot use minikube's 127.0.0.1:<port> kubeconfig URL.
#   The only address that works for BOTH subctl and the operators is the node's
#   docker-network IP (192.168.100.x:8443) — reachable only from inside the
#   docker network. So we run subctl from INSIDE the db node container, using
#   kubeconfigs rewritten to point at the node IPs.
#
# On a Linux host where the host CAN reach the minikube node IPs, you can skip
# this script and run subctl directly (see runbook section 5, "Linux note").
#
# Requires (host): kubectl, docker, curl, python3, tar. Run from submarine/.
set -euo pipefail

: "${APPS_PROFILE:=apps}"
: "${DB_PROFILE:=db}"
: "${DOCKER_NET:=submariner-poc}"
: "${APPS_STATIC_IP:=192.168.100.10}"
: "${DB_STATIC_IP:=192.168.100.20}"
: "${SUBMARINER_VERSION:=0.17.0}"
WORK="$(mktemp -d)"
echo "workdir: $WORK"

echo "==> [1/4] Build self-contained kubeconfigs pointing at node IPs"
kubectl config view --raw --minify --context="$DB_PROFILE"   > "$WORK/db.raw.yaml"
kubectl config view --raw --minify --context="$APPS_PROFILE" > "$WORK/apps.raw.yaml"
DB_IP="$DB_STATIC_IP" APPS_IP="$APPS_STATIC_IP" \
DB_PROFILE="$DB_PROFILE" APPS_PROFILE="$APPS_PROFILE" WORK="$WORK" python3 - <<'PY'
import os, yaml, base64
work=os.environ["WORK"]; home=os.path.expanduser("~")
for ctx, ip in ((os.environ["DB_PROFILE"], os.environ["DB_IP"]),
                (os.environ["APPS_PROFILE"], os.environ["APPS_IP"])):
    cfg=yaml.safe_load(open(f"{work}/{ctx}.raw.yaml"))
    cl=cfg["clusters"][0]["cluster"]
    cl["server"]=f"https://{ip}:8443"
    cl.pop("certificate-authority-data", None); cl.pop("certificate-authority", None)
    cl["insecure-skip-tls-verify"]=True
    u=cfg["users"][0]["user"]
    for path_key, data_key, fname in (("client-certificate","client-certificate-data","client.crt"),
                                      ("client-key","client-key-data","client.key")):
        if path_key in u:
            u[data_key]=base64.b64encode(open(u.pop(path_key),"rb").read()).decode()
        elif data_key not in u:
            p=os.path.join(home,".minikube","profiles",ctx,fname)
            u[data_key]=base64.b64encode(open(p,"rb").read()).decode()
    yaml.safe_dump(cfg, open(f"{work}/{ctx}.kubeconfig","w"))
    print("  ", ctx, "->", cl["server"])
PY

echo "==> [2/4] Fetch linux subctl matching the container arch"
case "$(uname -m)" in aarch64|arm64) ARCH=arm64;; *) ARCH=amd64;; esac
curl -sL -o "$WORK/subctl.tar.xz" \
  "https://github.com/submariner-io/subctl/releases/download/subctl-release-${SUBMARINER_VERSION%.*}/subctl-release-${SUBMARINER_VERSION%.*}-linux-${ARCH}.tar.xz"
tar xf "$WORK/subctl.tar.xz" -C "$WORK"
cp "$WORK"/subctl-release-*/subctl "$WORK/subctl-linux"; chmod +x "$WORK/subctl-linux"

echo "==> [3/4] Stage subctl + kubeconfigs into the $DB_PROFILE node container"
# /tmp is tmpfs in the minikube node — use /root (persistent) and /usr/local/bin.
docker cp "$WORK/subctl-linux"     "$DB_PROFILE:/usr/local/bin/subctl"
docker cp "$WORK/$DB_PROFILE.kubeconfig"   "$DB_PROFILE:/root/db.kubeconfig"
docker cp "$WORK/$APPS_PROFILE.kubeconfig" "$DB_PROFILE:/root/apps.kubeconfig"

echo "==> [4/4] Deploy broker (advertise db node IP) + join both clusters"
docker exec "$DB_PROFILE" bash -c "
set -e
cd /root
subctl deploy-broker --kubeconfig /root/db.kubeconfig \
  --broker-url https://$DB_STATIC_IP:8443 --insecure-skip-tls-verify
# --force-udp-encaps: raw ESP (IP proto 50) is dropped by the docker bridge;
# UDP-encapsulate it so the IPsec tunnel actually passes traffic.
subctl join /root/broker-info.subm --kubeconfig /root/db.kubeconfig \
  --clusterid db   --clustercidr 10.20.0.0/16 --servicecidr 10.120.0.0/16 \
  --natt=false --force-udp-encaps --check-broker-certificate=false
subctl join /root/broker-info.subm --kubeconfig /root/apps.kubeconfig \
  --clusterid apps --clustercidr 10.10.0.0/16 --servicecidr 10.110.0.0/16 \
  --natt=false --force-udp-encaps --check-broker-certificate=false
"
echo "==> Mesh deployed. Check with: docker exec $DB_PROFILE subctl show connections --kubeconfig /root/db.kubeconfig"
