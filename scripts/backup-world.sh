#!/usr/bin/env bash
set -euo pipefail

WORLD="${1:-world1}"
NAMESPACE="${2:-luanti}"
BUCKET="${3:-sl-minetest-v2-backups}"
JOB_NAME="${WORLD}-backup-manual-$(date -u +%Y%m%d%H%M%S)"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-300}"

echo "Creating manual backup job: ${JOB_NAME} (namespace: ${NAMESPACE})"
kubectl create job --from="cronjob/${WORLD}-backup" "$JOB_NAME" -n "$NAMESPACE"

echo "Waiting for job/${JOB_NAME} to finish (timeout: ${TIMEOUT_SECONDS}s)..."
DEADLINE=$((SECONDS + TIMEOUT_SECONDS))
while true; do
  CONDITIONS="$(kubectl get job "$JOB_NAME" -n "$NAMESPACE" \
    -o jsonpath='{range .status.conditions[?(@.status=="True")]}{.type}{"\n"}{end}' 2>/dev/null || true)"

  if echo "$CONDITIONS" | grep -q '^Complete$'; then
    echo "Job ${JOB_NAME} completed."
    break
  fi

  if echo "$CONDITIONS" | grep -q '^Failed$'; then
    echo "ERROR: Job ${JOB_NAME} failed. Recent logs:" >&2
    echo "--- snapshot ---" >&2
    kubectl logs -n "$NAMESPACE" -l "job-name=${JOB_NAME}" -c snapshot --prefix --tail=50 >&2 || true
    echo "--- upload ---" >&2
    kubectl logs -n "$NAMESPACE" -l "job-name=${JOB_NAME}" -c upload --prefix --tail=50 >&2 || true
    echo "Inspect/delete with: kubectl delete job ${JOB_NAME} -n ${NAMESPACE}" >&2
    exit 1
  fi

  if (( SECONDS >= DEADLINE )); then
    echo "ERROR: Timed out waiting for job/${JOB_NAME}." >&2
    exit 1
  fi

  sleep 3
done

echo "--- upload logs ---"
kubectl logs -n "$NAMESPACE" -l "job-name=${JOB_NAME}" -c upload --prefix --tail=20 || true

echo "--- latest backups in GCS ---"
gcloud storage ls -l "gs://${BUCKET}/worlds/${WORLD}/" | tail -n 5

echo "Cleaning up job/${JOB_NAME} to release PVC lock immediately..."
kubectl delete job "$JOB_NAME" -n "$NAMESPACE" --wait=true
echo "Done."