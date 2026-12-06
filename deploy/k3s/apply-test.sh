#!/usr/bin/env bash
set -euo pipefail
manifest=${1:?Usage: bash apply-test.sh trpg-chat-test.yaml}
ns=trpg-chat-test
k() {
  kubectl -n "$ns" "$@"
}

k apply --dry-run=server -f "$manifest" > /dev/null
k apply -f "$manifest" -l '!trpg-chat/rollout'
for service in postgres redis mailpit backend; do
  k rollout status "deployment/$service" --timeout=5m
done
k apply -f "$manifest" -l 'trpg-chat/rollout=realtime'
k rollout status deployment -l 'trpg-chat/rollout=realtime' --timeout=5m
k apply -f "$manifest" -l 'trpg-chat/rollout=notifications'
k rollout status deployment/notifications --timeout=5m
k apply -f "$manifest" -l 'trpg-chat/rollout=frontend'
for service in chat admin; do
  k rollout status "deployment/$service" --timeout=5m
done
