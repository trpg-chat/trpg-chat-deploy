#!/usr/bin/env bash
set -euo pipefail

IFS= read -r digest
if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
  echo 'Expected an immutable chat image digest.' >&2
  exit 1
fi

export KUBECONFIG="$HOME/.kube/config"
exec 9> "$HOME/.rollout.lock"
flock 9

image="ghcr.io/trpg-chat/trpg-chat-web-test@$digest"
kubectl -n trpg-chat-test set image deployment/chat "chat=$image"
kubectl -n trpg-chat-test rollout status deployment/chat --timeout=5m
