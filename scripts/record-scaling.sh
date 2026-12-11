#!/usr/bin/env bash
# Starts the load generator, records the HPA and pod count every 15 seconds,
# then stops the load and records the scale-down. Output: docs/scaling-log.txt
# Use the log (and a screenshot of it) as proof that autoscaling works.
set -euo pipefail

NS=autoscale-demo
OUT="${1:-docs/scaling-log.txt}"
UP_SECONDS="${UP_SECONDS:-240}"
DOWN_SECONDS="${DOWN_SECONDS:-180}"
mkdir -p "$(dirname "$OUT")"

record() {
  local phase="$1" end=$((SECONDS + $2))
  while [ "$SECONDS" -lt "$end" ]; do
    {
      printf '%s  %-10s ' "$(date -u +%H:%M:%S)" "$phase"
      kubectl -n "$NS" get hpa php-apache --no-headers \
        -o custom-columns='TARGETS:.status.currentMetrics[0].resource.current.averageUtilization,REPLICAS:.status.currentReplicas,DESIRED:.status.desiredReplicas' \
        | awk '{printf "cpu=%s%%  replicas=%s  desired=%s\n", $1, $2, $3}'
    } | tee -a "$OUT"
    sleep 15
  done
}

echo "# HPA scaling log, $(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$OUT"
echo "# target: 50% CPU of a 100m request, min 1, max 6 replicas" >> "$OUT"

kubectl -n "$NS" delete pod load-generator --ignore-not-found >/dev/null
kubectl apply -f load-generator.yaml >/dev/null
echo ">> Load on. Recording for ${UP_SECONDS}s..."
record "load-on" "$UP_SECONDS"

kubectl -n "$NS" delete pod load-generator --wait=false >/dev/null
echo ">> Load off. Recording for ${DOWN_SECONDS}s..."
record "load-off" "$DOWN_SECONDS"

echo ">> Saved $OUT"
