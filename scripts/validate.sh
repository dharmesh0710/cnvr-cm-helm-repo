#!/usr/bin/env bash
set -euo pipefail

CHART_DIR="charts/cm"
RELEASE_NAME="cm"
NAMESPACE="cnvr"
VALUES_FILE="${1:-charts/cm/values-prod.yaml}"

echo "=== 1. helm lint ==="
helm lint "${CHART_DIR}" -f "${VALUES_FILE}" --strict

echo ""
echo "=== 2. helm template | kubeconform ==="
helm template "${RELEASE_NAME}" "${CHART_DIR}" -n "${NAMESPACE}" -f "${VALUES_FILE}"   | kubeconform -strict -summary -kubernetes-version 1.31.0

echo ""
echo "=== 3. kube-linter ==="
TMP_MANIFEST=$(mktemp /tmp/cm-rendered-XXXXXX.yaml)
trap 'rm -f "${TMP_MANIFEST}"' EXIT
helm template "${RELEASE_NAME}" "${CHART_DIR}" -n "${NAMESPACE}" -f "${VALUES_FILE}" > "${TMP_MANIFEST}"
kube-linter lint --config .kube-linter.yaml "${TMP_MANIFEST}"

echo ""
echo "All checks passed."
