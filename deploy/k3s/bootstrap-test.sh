#!/usr/bin/env bash
set -euo pipefail
umask 077

ns=trpg-chat-test
kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

storage=$(kubectl -n "$ns" get secret trpg-chat-test-storage --ignore-not-found -o name)
if [[ -z "$storage" ]]; then
  pvc=$(kubectl -n "$ns" get pvc postgres-data --ignore-not-found -o name)
  if [[ -n "$pvc" ]]; then
    echo 'Restore the existing test database password before deploying to this volume.' >&2
    exit 1
  fi
  for key in DATABASE_PASSWORD REDIS_PASSWORD; do
    openssl rand -hex 32 | tr -d '\n' > "$work/$key"
  done
  kubectl -n "$ns" create secret generic trpg-chat-test-storage \
    --from-file="$work/DATABASE_PASSWORD" --from-file="$work/REDIS_PASSWORD"
fi

config=$(kubectl -n "$ns" get secret trpg-chat-config --ignore-not-found -o name)
if [[ -z "$config" ]]; then
  openssl rand -hex 24 | tr -d '\n' > "$work/ADMIN_PASSWORD"
  kubectl -n "$ns" create secret generic trpg-chat-config \
    --from-literal=ADMIN_EMAIL=admin@trpg-test.invalid --from-file="$work/ADMIN_PASSWORD"
fi

pull=$(kubectl -n "$ns" get secret ghcr-pull --ignore-not-found -o name)
if [[ -z "$pull" ]]; then
  kubectl -n trpg-chat get secret ghcr-pull -o jsonpath='{.data.\.dockerconfigjson}' \
    | base64 -d > "$work/dockerconfig.json"
  kubectl -n "$ns" create secret generic ghcr-pull --type=kubernetes.io/dockerconfigjson \
    --from-file=".dockerconfigjson=$work/dockerconfig.json"
fi
