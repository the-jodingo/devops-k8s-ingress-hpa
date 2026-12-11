#!/usr/bin/env bash
# End-to-end test: build the cluster, deploy the app, and check that the
# Ingress routes traffic and the HPA reads CPU metrics.
# Pass --cleanup to delete the cluster at the end.
set -euo pipefail
cd "$(dirname "$0")/.."

NS=autoscale-demo
CLUSTER_NAME="${CLUSTER_NAME:-autoscale}"

./setup.sh

echo ">> Deploying the app"
kubectl apply -f namespace.yaml
# The ingress-nginx admission webhook can need a few seconds after the controller is ready.
for i in $(seq 1 10); do
  kubectl apply -f deployment.yaml -f service.yaml -f ingress.yaml -f hpa.yaml && break
  echo "   apply failed (attempt $i); retrying in 6s"; sleep 6
done
kubectl -n "$NS" rollout status deployment/php-apache --timeout=180s

echo ">> Checking the Ingress"
ok=0
for _ in $(seq 1 30); do
  if curl -fsS http://demo.localtest.me | grep -q "OK!"; then ok=1; break; fi
  sleep 5
done
[ "$ok" -eq 1 ] || { echo "FAIL: the Ingress did not return OK!" >&2; exit 1; }
echo "   PASS: http://demo.localtest.me returned OK!"

echo ">> Checking that the HPA reads CPU metrics"
cpu=""
for _ in $(seq 1 36); do
  cpu=$(kubectl -n "$NS" get hpa php-apache -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}')
  [ -n "$cpu" ] && break
  sleep 5
done
[ -n "$cpu" ] || { echo "FAIL: the HPA never received a CPU metric" >&2; kubectl -n "$NS" describe hpa php-apache; exit 1; }
echo "   PASS: the HPA sees CPU at ${cpu}%"

kubectl -n "$NS" get deploy,svc,ingress,hpa,pods

if [ "${1:-}" = "--cleanup" ]; then
  kind delete cluster --name "$CLUSTER_NAME"
fi
echo ">> All checks passed"
