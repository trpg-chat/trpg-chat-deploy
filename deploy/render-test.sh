#!/usr/bin/env bash
set -euo pipefail
{
  echo 'images:'
  for service in backend realtime notifications chat admin; do
    digest=$(jq -er '."containerimage.digest" | select(test("^sha256:[a-f0-9]{64}$"))' "$RUNNER_TEMP/trpg-$service.json")
    printf '  - name: trpg-%s\n    newName: %s-%s\n    digest: %s\n' "$service" "$IMAGE_NAMESPACE" "$service" "$digest"
  done
} >> deploy/k3s/test/kustomization.yaml
kubectl kustomize deploy/k3s/test > "$1"
if grep -Eq '^[[:space:]]*value: (backend|realtime|notifications)\.trpg-chat\.svc\.cluster\.local[[:space:]]*$' "$1"; then
  echo 'Test manifest points to a production application service.' >&2
  exit 1
fi
