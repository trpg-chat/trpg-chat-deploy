#!/usr/bin/env bash
set -euo pipefail
if [[ ! -f realtime/pom.xml ]]; then
  echo 'The realtime submodule must reference a released service revision.' >&2
  exit 1
fi
source_label="org.opencontainers.image.source=https://github.com/trpg-chat/trpg-chat-deploy"
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$IMAGE_NAMESPACE-backend:$IMAGE_TAG" --metadata-file "$RUNNER_TEMP/trpg-backend.json" backend
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$IMAGE_NAMESPACE-realtime:$IMAGE_TAG" --metadata-file "$RUNNER_TEMP/trpg-realtime.json" realtime
if [[ ${BUILD_NOTIFICATIONS:-false} == true ]]; then
  docker buildx build --push --platform linux/amd64 --label "$source_label" \
    --tag "$IMAGE_NAMESPACE-notifications:$IMAGE_TAG" --metadata-file "$RUNNER_TEMP/trpg-notifications.json" notifications
fi
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$IMAGE_NAMESPACE-chat:$IMAGE_TAG" --metadata-file "$RUNNER_TEMP/trpg-chat.json" \
  --file deploy/frontend.Dockerfile --target chat --build-arg APP=chat \
  --build-arg "VITE_ADMIN_URL=$ADMIN_URL" --build-arg "VITE_NOTIFICATIONS=${BUILD_NOTIFICATIONS:-false}" \
  --build-arg DESKTOP_DOWNLOAD_URL --build-arg DESKTOP_RELEASE_BASE_URL .
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$IMAGE_NAMESPACE-admin:$IMAGE_TAG" --metadata-file "$RUNNER_TEMP/trpg-admin.json" \
  --file deploy/frontend.Dockerfile --target admin --build-arg APP=admin \
  --build-arg "VITE_CHAT_URL=$CHAT_URL" .
