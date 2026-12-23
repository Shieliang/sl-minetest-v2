#!/usr/bin/env bash
set -euo pipefail

WORLD="${1:-world1}"
BACKUP_URI="${2:-}"
NAMESPACE="${NAMESPACE:-luanti}"
BUCKET="${BUCKET:-sl-minetest-v2-backups}"
IMAGE="${IMAGE:-gcr.io/google.com/cloudsdktool/google-cloud-cli:alpine}"
POD_NAME="${WORLD}-restore"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-300}"

kubectl get statefulset "$WORLD" -n "$NAMESPACE" >/dev/null
kubectl get pvc "data-${WORLD}-0" -n "$NAMESPACE" >/dev/null

if [[ -z "$BACKUP_URI" ]]; then
  echo "Finding latest backup under gs://${BUCKET}/worlds/${WORLD}/..."
  BACKUP_URI="$(gcloud storage ls "gs://${BUCKET}/worlds/${WORLD}/${WORLD}-*.tar.gz" 2>/dev/null \
    | grep '\.tar\.gz$' | sort | tail -n 1 || true)"
  if [[ -z "$BACKUP_URI" ]]; then
    echo "ERROR: No backup archive found for ${WORLD} in gs://${BUCKET}/worlds/${WORLD}/" >&2
    exit 1
  fi
fi

echo "Target world : ${WORLD} (namespace: ${NAMESPACE})"
echo "Backup source: ${BACKUP_URI}"
read -r -p "This will STOP ${WORLD} and OVERWRITE its current world data. Continue? [y/N]: " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
  echo "Aborted."
  exit 0
fi

echo "Scaling statefulset/${WORLD} to 0..."
kubectl scale statefulset "$WORLD" -n "$NAMESPACE" --replicas=0
kubectl wait --for=delete "pod/${WORLD}-0" -n "$NAMESPACE" --timeout=90s 2>/dev/null || true

kubectl delete pod "$POD_NAME" -n "$NAMESPACE" --ignore-not-found --wait=true

echo "Creating restore pod/${POD_NAME}..."
kubectl apply -n "$NAMESPACE" -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${POD_NAME}
  namespace: ${NAMESPACE}
spec:
  serviceAccountName: ${WORLD}-backup
  restartPolicy: Never
  containers:
    - name: restore
      image: ${IMAGE}
      securityContext:
        runAsUser: 0
      env:
        - name: BACKUP_URI
          value: "${BACKUP_URI}"
        - name: WORLD_NAME
          value: "${WORLD}"
      command:
        - sh
        - -c
        - |
          set -eu
          WORLD_DIR="/var/lib/minetest/.minetest/worlds/\${WORLD_NAME}"

          echo "Downloading \${BACKUP_URI}..."
          gcloud storage cp "\${BACKUP_URI}" /tmp/restore.tar.gz

          echo "Clearing target directory: \${WORLD_DIR}"
          rm -rf "\${WORLD_DIR}"
          mkdir -p "\${WORLD_DIR}"

          echo "Extracting archive..."
          tar -xzf /tmp/restore.tar.gz -C "\${WORLD_DIR}"
          rm -f /tmp/restore.tar.gz

          echo "Fixing ownership to 30000:30000..."
          chown -R 30000:30000 "\${WORLD_DIR}"

          echo "=== Restored world directory ==="
          ls -ln "\${WORLD_DIR}"
          echo "Restore complete."
      volumeMounts:
        - name: data
          mountPath: /var/lib/minetest
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: data-${WORLD}-0
EOF

echo "Waiting for pod/${POD_NAME} to finish..."
DEADLINE=$((SECONDS + TIMEOUT_SECONDS))
while true; do
  PHASE="$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
  if [[ "$PHASE" == "Succeeded" ]]; then
    break
  fi
  if [[ "$PHASE" == "Failed" ]]; then
    echo "ERROR: Restore pod failed. Logs:" >&2
    kubectl logs "$POD_NAME" -n "$NAMESPACE" >&2 || true
    echo "StatefulSet ${WORLD} is left at replicas=0 to prevent booting on partial data." >&2
    echo "Delete after inspecting: kubectl delete pod ${POD_NAME} -n ${NAMESPACE}" >&2
    exit 1
  fi
  if (( SECONDS >= DEADLINE )); then
    echo "ERROR: Timed out waiting for pod/${POD_NAME}. StatefulSet ${WORLD} remains at replicas=0." >&2
    exit 1
  fi
  sleep 3
done

echo "--- restore logs ---"
kubectl logs "$POD_NAME" -n "$NAMESPACE"

echo "Deleting restore pod/${POD_NAME} to release PVC lock..."
kubectl delete pod "$POD_NAME" -n "$NAMESPACE" --wait=true

echo "Scaling statefulset/${WORLD} back to 1..."
kubectl scale statefulset "$WORLD" -n "$NAMESPACE" --replicas=1
kubectl rollout status "statefulset/${WORLD}" -n "$NAMESPACE" --timeout=120s

echo "Restore finished. Current service info:"
kubectl get svc "$WORLD" -n "$NAMESPACE"