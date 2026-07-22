#!/usr/bin/env bash
# Assert the Cilium mesh is connected and the cross-cluster query works.
set -euo pipefail
: "${APPS_PROFILE:=cil-apps}"; : "${DB_PROFILE:=cil-db}"

echo "==> [test] cluster mesh status"
if cilium clustermesh status --context "$APPS_PROFILE" 2>/dev/null | grep -qE '[1-9][0-9]*/[0-9]+ connected'; then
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
