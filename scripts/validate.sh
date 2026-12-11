#!/usr/bin/env bash
# Static checks for the manifests and scripts. Run before every push.
# Uses kubeconform and shellcheck when they are installed:
#   brew install kubeconform shellcheck
set -euo pipefail
cd "$(dirname "$0")/.."

MANIFESTS=(namespace.yaml deployment.yaml service.yaml ingress.yaml hpa.yaml load-generator.yaml)
status=0

if command -v kubeconform >/dev/null 2>&1; then
  echo ">> kubeconform"
  kubeconform -strict -summary "${MANIFESTS[@]}" || status=1
else
  echo ">> kubeconform not installed; skipping schema validation (brew install kubeconform)"
fi

if command -v shellcheck >/dev/null 2>&1; then
  echo ">> shellcheck"
  shellcheck setup.sh scripts/*.sh || status=1
else
  echo ">> shellcheck not installed; skipping (brew install shellcheck)"
fi

exit "$status"
