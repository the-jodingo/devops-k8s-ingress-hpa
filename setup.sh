#!/usr/bin/env bash
# Creates a kind cluster, installs ingress-nginx and metrics-server.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-autoscale}"

kind create cluster --name "$CLUSTER_NAME" --config kind-config.yaml

echo ">> Installing ingress-nginx (kind provider)"
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.12.0/deploy/static/provider/kind/deploy.yaml
kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=180s

echo ">> Installing metrics-server"
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
# kind uses self-signed kubelet certs
kubectl patch -n kube-system deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl -n kube-system rollout status deployment/metrics-server --timeout=120s

echo ">> Cluster ready. Next: kubectl apply -f namespace.yaml && kubectl apply -f ."
