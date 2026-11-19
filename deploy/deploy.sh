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
for service in backend chat admin; do
  digest=$(jq -er '."containerimage.digest" | select(test("^sha256:[a-f0-9]{64}$"))' "$RUNNER_TEMP/trpg-$service.json")
  printf '  - name: %s\n    newName: %s-%s\n    digest: %s\n' \
    "trpg-$service" "$IMAGE_NAMESPACE" "$service" "$digest" >> "$work/manifests/kustomization.yaml"
done
kubectl kustomize "$work/manifests" > "$work/deployment.yaml"

remote() {
  ssh -T -F /dev/null -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
    -o ConnectTimeout=15 -o ServerAliveInterval=30 -o UserKnownHostsFile="$work/known_hosts" \
    -i "$work/key" -p "${K3S_PORT:-22}" -l "$K3S_USER" -- "$K3S_HOST" \
    'export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}";' "$@"
}

if [[ -n "${GHCR_READ_TOKEN:-}" ]]; then
  : "${GHCR_READ_USER:?Set GHCR_READ_USER to the GitHub username for GHCR_READ_TOKEN}"
  kubectl --namespace=trpg-chat create secret docker-registry ghcr-pull --dry-run=client -o yaml \
    --docker-server=ghcr.io --docker-username="$GHCR_READ_USER" --docker-password="$GHCR_READ_TOKEN" |
    remote 'kubectl --namespace=trpg-chat apply --server-side --force-conflicts --field-manager=github-deploy -f -'
fi

remote 'kubectl --namespace=trpg-chat apply -f -' < "$work/deployment.yaml"
for service in postgres redis backend chat admin; do
  if ! remote "kubectl --namespace=trpg-chat rollout status deployment/$service --timeout=5m"; then
    remote 'kubectl --namespace=trpg-chat get pods,pvc; kubectl --namespace=trpg-chat get events --sort-by=.lastTimestamp' || true
    exit 1
  fi
done
