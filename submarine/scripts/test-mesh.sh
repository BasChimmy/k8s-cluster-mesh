#!/usr/bin/env bash
# Assert the Submariner mesh is connected and cross-cluster DB queries work.
# Exits non-zero on the first failure. Run from submarine/ (via `make test`).
set -euo pipefail

: "${APPS_PROFILE:=apps}"
: "${DB_PROFILE:=db}"

echo "==> [test] mesh connection"
if docker exec "$DB_PROFILE" subctl show connections --kubeconfig /root/db.kubeconfig 2>/dev/null | grep -q connected; then
  echo "    mesh: connected"
else
  echo "    FAIL: mesh not connected"; exit 1
fi

echo "==> [test] cross-cluster queries (tenant isolation)"
for t in 1 2; do
  out=$(kubectl --context="$APPS_PROFILE" -n "customer-apps-$t" exec deploy/mysql-client -- \
    mariadb -h "mariadb.database-customer-$t.svc.clusterset.local" \
    -uappuser -papppass appdb -N -e "SELECT name FROM tenant_info;" 2>/dev/null | tr -d '[:space:]')
  if [ "$out" = "customer-$t" ]; then
    echo "    customer-apps-$t -> $out  OK"
  else
    echo "    FAIL: customer-apps-$t returned '$out' (expected customer-$t)"; exit 1
  fi
done

echo "==> ALL TESTS PASSED"
