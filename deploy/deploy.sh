#!/usr/bin/env bash
set -euo pipefail

: "${K3S_HOST:?Set K3S_HOST}"
: "${K3S_USER:?Set K3S_USER}"
: "${K3S_SSH_KEY:?Set K3S_SSH_KEY}"
: "${K3S_KNOWN_HOSTS:?Set K3S_KNOWN_HOSTS}"
: "${IMAGE_NAMESPACE:?Set IMAGE_NAMESPACE}"
: "${RUNNER_TEMP:?Set RUNNER_TEMP}"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
umask 077
printf '%s\n' "$K3S_SSH_KEY" > "$work/key"
printf '%s\n' "$K3S_KNOWN_HOSTS" > "$work/known_hosts"
cp -R deploy/k3s "$work/manifests"

printf 'images:\n' >> "$work/manifests/kustomization.yaml"
for service in backend realtime notifications chat admin; do
  digest=$(jq -er '."containerimage.digest" | select(test("^sha256:[a-f0-9]{64}$"))' "$RUNNER_TEMP/trpg-$service.json")
  printf '  - name: %s\n    newName: %s-%s\n    digest: %s\n' \
    "trpg-$service" "$IMAGE_NAMESPACE" "$service" "$digest" >> "$work/manifests/kustomization.yaml"
done
kubectl kustomize "$work/manifests" > "$work/deployment.yaml"

remote() {
  local input=$1 command=$2 attempt status
  for attempt in 1 2 3; do
    if ssh -T -F /dev/null -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
      -o ConnectTimeout=15 -o ServerAliveInterval=30 -o UserKnownHostsFile="$work/known_hosts" \
      -i "$work/key" -p "${K3S_PORT:-22}" -l "$K3S_USER" -- "$K3S_HOST" \
      'export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}";' "$command" < "$input"; then
      return 0
    else
      status=$?
    fi
    if [[ "$status" != 255 || "$attempt" == 3 ]]; then return "$status"; fi
    echo "SSH connection failed, retrying ($attempt/2)." >&2
    sleep "$((attempt * 2))"
  done
}

if [[ -n "${GHCR_READ_TOKEN:-}" ]]; then
  : "${GHCR_READ_USER:?Set GHCR_READ_USER to the GitHub username for GHCR_READ_TOKEN}"
  kubectl --namespace=trpg-chat create secret docker-registry ghcr-pull --dry-run=client -o yaml \
    --docker-server=ghcr.io --docker-username="$GHCR_READ_USER" --docker-password="$GHCR_READ_TOKEN" > "$work/registry.yaml"
  remote "$work/registry.yaml" 'kubectl --namespace=trpg-chat apply --server-side --force-conflicts --field-manager=github-deploy -f -'
fi

if ! remote "$work/deployment.yaml" 'set -eu
  kubectl --namespace=trpg-chat get secret trpg-chat-storage -o name
  manifest=$(mktemp)
  trap "rm -f -- \"\$manifest\"" EXIT
  cat > "$manifest"
  kubectl --namespace=trpg-chat apply --dry-run=server -f "$manifest" >/dev/null
  kubectl --namespace=trpg-chat apply -f "$manifest" --selector="!trpg-chat/rollout"
  kubectl --namespace=trpg-chat rollout status deployment/backend --timeout=5m
  kubectl --namespace=trpg-chat apply -f "$manifest" --selector="trpg-chat/rollout=realtime"
  kubectl --namespace=trpg-chat rollout status deployment --selector="trpg-chat/rollout=realtime" --timeout=5m
  kubectl --namespace=trpg-chat apply -f "$manifest" --selector="trpg-chat/rollout=notifications"
  kubectl --namespace=trpg-chat rollout status deployment/notifications --timeout=5m
  kubectl --namespace=trpg-chat apply -f "$manifest" --selector="trpg-chat/rollout=frontend"
  for service in chat admin; do
    kubectl --namespace=trpg-chat rollout status "deployment/$service" --timeout=5m || exit
  done'; then
  remote /dev/null 'kubectl --namespace=trpg-chat get pods; kubectl --namespace=trpg-chat get events --sort-by=.lastTimestamp' || true
  exit 1
fi
