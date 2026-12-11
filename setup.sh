#!/usr/bin/env bash
# Creates a kind cluster, then installs ingress-nginx and metrics-server.
# Versions are pinned so the lab gives the same result every time.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-autoscale}"
INGRESS_NGINX_VERSION="${INGRESS_NGINX_VERSION:-controller-v1.15.1}"
METRICS_SERVER_VERSION="${METRICS_SERVER_VERSION:-v0.8.1}"

for tool in kind kubectl docker; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool is not installed." >&2; exit 1; }
done

if kind get clusters | grep -qx "$CLUSTER_NAME"; then
  echo ">> kind cluster '$CLUSTER_NAME' already exists; reusing it"
else
  echo ">> Creating kind cluster '$CLUSTER_NAME'"
  kind create cluster --name "$CLUSTER_NAME" --config kind-config.yaml
fi

echo ">> Installing ingress-nginx ($INGRESS_NGINX_VERSION, kind provider)"
kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/${INGRESS_NGINX_VERSION}/deploy/static/provider/kind/deploy.yaml"
# Wait for the Deployment first: right after apply, the controller pod may not exist yet.
kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=180s
kubectl -n ingress-nginx wait --for=condition=complete job/ingress-nginx-admission-create --timeout=120s

echo ">> Installing metrics-server ($METRICS_SERVER_VERSION)"
kubectl apply -f "https://github.com/kubernetes-sigs/metrics-server/releases/download/${METRICS_SERVER_VERSION}/components.yaml"
# kind uses self-signed kubelet certificates, so metrics-server must skip TLS verification.
# Lab only: never use --kubelet-insecure-tls on a real cluster.
kubectl patch -n kube-system deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s

echo ">> Cluster ready. Next: kubectl apply -f namespace.yaml && kubectl apply -f deployment.yaml -f service.yaml -f ingress.yaml -f hpa.yaml"
